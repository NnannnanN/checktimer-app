import AVFoundation
import Foundation
import UIKit

final class ChimeEngine: NSObject {
  static let shared = ChimeEngine()

  private let prefs = ChimePreferences()
  private let synthesizer = AVSpeechSynthesizer()

  private var silentPlayer: AVAudioPlayer?
  private var chimePlayer: AVAudioPlayer?
  private var timer: DispatchSourceTimer?
  private var scheduledTargetDate: Date?
  private var observersInstalled = false

  private var activeSessionId = 0
  private var activeDucking = false
  private var backgroundTaskId: UIBackgroundTaskIdentifier = .invalid
  private var safetyTimeoutWorkItem: DispatchWorkItem?
  private var speechCompletion: (() -> Void)?
  private var chimeCompletion: (() -> Void)?

  var onStateChanged: (([String: Any]) -> Void)?

  private override init() {
    super.init()
    synthesizer.usesApplicationAudioSession = true
    synthesizer.delegate = self
    installNotificationsIfNeeded()
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  func currentStateMap() -> [String: Any] {
    let config = prefs.loadConfig()
    let isRunning = prefs.isRunning
    let nextMs: Any = (isRunning ? prefs.nextFireEpochMs : nil).map { NSNumber(value: $0) } ?? NSNull()
    let lastMs: Any = prefs.lastFiredEpochMs.map { NSNumber(value: $0) } ?? NSNull()
    return [
      "isRunning": isRunning,
      "nextFireEpochMs": nextMs,
      "lastFiredEpochMs": lastMs,
      "settings": config.toMap(),
      "permissions": [
        "notificationsGranted": true,
        "exactAlarmGranted": true,
      ],
    ]
  }

  func start(with map: [String: Any]?) -> [String: Any] {
    onMain {
      let config = ChimeConfig.from(map: map, fallback: self.prefs.loadConfig())
      self.prefs.saveConfig(config)
      self.prefs.isRunning = true
      self.activateIdleMixingSession()
      self.startSilentLoop()
      self.scheduleNextSlot(from: Date())
      self.emitState()
    }
    return currentStateMap()
  }

  func stop() -> [String: Any] {
    onMain {
      self.prefs.isRunning = false
      self.prefs.nextFireEpochMs = nil
      self.cancelTimer()
      self.cancelActivePlayback(deactivateSession: false)
      self.stopSilentLoop()
      self.deactivateAudioSession()
      self.emitState()
    }
    return currentStateMap()
  }

  func updateSettings(with map: [String: Any]?) -> [String: Any] {
    onMain {
      let config = ChimeConfig.from(map: map, fallback: self.prefs.loadConfig())
      self.prefs.saveConfig(config)
      if self.prefs.isRunning {
        self.activateIdleMixingSession()
        self.startSilentLoop()
        self.scheduleNextSlot(from: Date())
      }
      self.emitState()
    }
    return currentStateMap()
  }

  func playTestChime(with map: [String: Any]?) {
    onMain {
      let config = ChimeConfig.from(map: map, fallback: self.prefs.loadConfig())
      self.playChime(for: Date(), config: config, isTest: true)
    }
  }

  // MARK: - Scheduling

  private func scheduleNextSlot(from baseDate: Date) {
    let config = prefs.loadConfig()
    let nextDate = ChimeScheduleCalculator.nextFireDate(
      from: baseDate,
      intervalMinutes: config.intervalMinutes
    )
    scheduleTimer(for: nextDate)
  }

  private func scheduleTimer(for targetDate: Date) {
    cancelTimer()
    scheduledTargetDate = targetDate
    prefs.nextFireEpochMs = ChimeScheduleCalculator.epochMs(targetDate)

    let delay = max(0.0, targetDate.timeIntervalSinceNow)
    let source = DispatchSource.makeTimerSource(queue: .main)
    source.schedule(
      wallDeadline: .now() + delay,
      repeating: .never,
      leeway: .milliseconds(50)
    )
    source.setEventHandler { [weak self] in
      self?.handleTimerFired(targetDate: targetDate)
    }
    timer = source
    source.resume()
  }

  private func cancelTimer() {
    timer?.cancel()
    timer = nil
    scheduledTargetDate = nil
  }

  private func handleTimerFired(targetDate: Date) {
    guard prefs.isRunning else {
      cancelTimer()
      return
    }

    let now = Date()
    let diff = now.timeIntervalSince(targetDate)

    // Guard against early wake-up before the scheduled slot.
    if diff < -1.5 {
      scheduleTimer(for: targetDate)
      emitState()
      return
    }

    // Guard against stale triggers after prolonged suspension.
    if diff > 60.0 {
      scheduleNextSlot(from: now)
      emitState()
      return
    }

    let targetMs = ChimeScheduleCalculator.epochMs(targetDate)
    if prefs.lastProcessedTargetMs == targetMs {
      return
    }
    prefs.lastProcessedTargetMs = targetMs

    let config = prefs.loadConfig()
    let inQuietHours = ChimeScheduleCalculator.isInQuietHours(
      target: targetDate,
      enabled: config.quietHoursEnabled,
      startMinute: config.quietStartMinute,
      endMinute: config.quietEndMinute
    )

    let nextBase = max(now, targetDate).addingTimeInterval(1.0)
    scheduleNextSlot(from: nextBase)

    if !inQuietHours {
      prefs.lastFiredEpochMs = targetMs
      playChime(for: targetDate, config: config, isTest: false)
    }
    emitState()
  }

  // MARK: - Audio Session & Playback

  private func activateIdleMixingSession() {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
      try session.setActive(true)
    } catch {
      NSLog("[CheckTimer] Failed to activate idle mixing session: %@", error.localizedDescription)
    }
  }

  private func activateDuckingSession() {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.playback, mode: .default, options: [.mixWithOthers, .duckOthers])
      try session.setActive(true)
    } catch {
      NSLog("[CheckTimer] Failed to activate ducking session: %@", error.localizedDescription)
    }
  }

  private func deactivateAudioSession() {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setActive(false, options: .notifyOthersOnDeactivation)
    } catch {
      NSLog("[CheckTimer] Failed to deactivate audio session: %@", error.localizedDescription)
    }
  }

  private func startSilentLoop() {
    if let player = silentPlayer, player.isPlaying {
      return
    }
    guard let url = soundURL(named: "silence_1s") else {
      NSLog("[CheckTimer] silence_1s.wav not found in app bundle.")
      return
    }
    do {
      let player = try AVAudioPlayer(contentsOf: url)
      player.numberOfLoops = -1
      player.volume = 0.01
      player.prepareToPlay()
      player.play()
      silentPlayer = player
    } catch {
      NSLog("[CheckTimer] Failed to start silent loop: %@", error.localizedDescription)
    }
  }

  private func stopSilentLoop() {
    silentPlayer?.stop()
    silentPlayer = nil
  }

  private func playChime(for targetDate: Date, config: ChimeConfig, isTest: Bool) {
    cancelActivePlayback(deactivateSession: false)
    activeSessionId += 1
    let sessionId = activeSessionId
    let safeConfig = config.normalized()
    activeDucking = safeConfig.duckAudio

    beginBackgroundTaskIfNeeded()

    let timeoutItem = DispatchWorkItem { [weak self] in
      guard let self, self.activeSessionId == sessionId else { return }
      NSLog("[CheckTimer] Playback safety timeout reached; restoring audio session.")
      self.finishPlayback(sessionId: sessionId, duckAudio: safeConfig.duckAudio, delayRestore: 0.0)
    }
    safetyTimeoutWorkItem = timeoutItem
    DispatchQueue.main.asyncAfter(deadline: .now() + 12.0, execute: timeoutItem)

    if safeConfig.duckAudio {
      activateDuckingSession()
    } else if !prefs.isRunning || isTest {
      activateIdleMixingSession()
    }

    let startDelay: TimeInterval = safeConfig.duckAudio ? 0.09 : 0.0
    let announcement = ChimeScheduleCalculator.formatAnnouncementJa(for: targetDate)

    DispatchQueue.main.asyncAfter(deadline: .now() + startDelay) { [weak self] in
      guard let self, self.activeSessionId == sessionId else { return }
      switch safeConfig.soundMode {
      case .chimeOnly:
        self.startChimePlayer(sessionId: sessionId, config: safeConfig) {
          self.finishPlayback(sessionId: sessionId, duckAudio: safeConfig.duckAudio)
        }
      case .speechOnly:
        self.startSpeech(sessionId: sessionId, config: safeConfig, text: announcement) {
          self.finishPlayback(sessionId: sessionId, duckAudio: safeConfig.duckAudio)
        }
      case .chimeAndSpeech:
        self.startChimePlayer(sessionId: sessionId, config: safeConfig) {
          guard self.activeSessionId == sessionId else { return }
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self, self.activeSessionId == sessionId else { return }
            self.startSpeech(sessionId: sessionId, config: safeConfig, text: announcement) {
              self.finishPlayback(sessionId: sessionId, duckAudio: safeConfig.duckAudio)
            }
          }
        }
      }
    }
  }

  private func startChimePlayer(
    sessionId: Int,
    config: ChimeConfig,
    completion: @escaping () -> Void
  ) {
    guard let url = soundURL(named: config.chimePreset.resourceName) else {
      NSLog("[CheckTimer] Chime WAV not found: %@", config.chimePreset.resourceName)
      completion()
      return
    }
    do {
      let player = try AVAudioPlayer(contentsOf: url)
      player.delegate = self
      player.volume = Float(config.volume)
      player.prepareToPlay()
      chimePlayer = player
      chimeCompletion = completion
      if !player.play() {
        chimeCompletion = nil
        chimePlayer = nil
        completion()
      }
    } catch {
      NSLog("[CheckTimer] Failed to play chime: %@", error.localizedDescription)
      chimeCompletion = nil
      chimePlayer = nil
      completion()
    }
  }

  private func startSpeech(
    sessionId: Int,
    config: ChimeConfig,
    text: String,
    completion: @escaping () -> Void
  ) {
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = AVSpeechSynthesisVoice(language: "ja-JP")
    utterance.volume = Float(config.volume)
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate
    speechCompletion = completion
    synthesizer.usesApplicationAudioSession = true
    synthesizer.speak(utterance)
  }

  private func finishPlayback(
    sessionId: Int,
    duckAudio: Bool,
    delayRestore: TimeInterval = 0.12
  ) {
    guard activeSessionId == sessionId else { return }
    safetyTimeoutWorkItem?.cancel()
    safetyTimeoutWorkItem = nil
    chimeCompletion = nil
    speechCompletion = nil
    chimePlayer?.stop()
    chimePlayer = nil

    let restoreBlock = { [weak self] in
      guard let self, self.activeSessionId == sessionId else { return }
      if duckAudio {
        // Pausing the silent loop and deactivating with .notifyOthersOnDeactivation
        // is required on iOS to reliably lift .duckOthers volume reduction.
        self.silentPlayer?.pause()
        self.deactivateAudioSession()
      }
      if self.prefs.isRunning {
        self.activateIdleMixingSession()
        self.startSilentLoop()
      } else if !duckAudio {
        self.deactivateAudioSession()
      }
      self.activeDucking = false
      self.endBackgroundTaskIfNeeded()
    }

    if delayRestore > 0 {
      DispatchQueue.main.asyncAfter(deadline: .now() + delayRestore, execute: restoreBlock)
    } else {
      restoreBlock()
    }
  }

  private func cancelActivePlayback(deactivateSession: Bool) {
    activeSessionId += 1
    safetyTimeoutWorkItem?.cancel()
    safetyTimeoutWorkItem = nil
    chimeCompletion = nil
    speechCompletion = nil
    chimePlayer?.stop()
    chimePlayer = nil
    if synthesizer.isSpeaking {
      synthesizer.stopSpeaking(at: .immediate)
    }
    if activeDucking || deactivateSession {
      silentPlayer?.pause()
      deactivateAudioSession()
      activeDucking = false
      if prefs.isRunning && !deactivateSession {
        activateIdleMixingSession()
        startSilentLoop()
      }
    }
    endBackgroundTaskIfNeeded()
  }

  private func soundURL(named name: String) -> URL? {
    if let direct = Bundle.main.url(forResource: name, withExtension: "wav") {
      return direct
    }
    return Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Sounds")
  }

  private func beginBackgroundTaskIfNeeded() {
    if backgroundTaskId != .invalid {
      return
    }
    backgroundTaskId = UIApplication.shared.beginBackgroundTask(withName: "CheckTimerPlayback") { [weak self] in
      self?.endBackgroundTaskIfNeeded()
    }
  }

  private func endBackgroundTaskIfNeeded() {
    guard backgroundTaskId != .invalid else { return }
    let taskId = backgroundTaskId
    backgroundTaskId = .invalid
    UIApplication.shared.endBackgroundTask(taskId)
  }

  // MARK: - System Notifications

  private func installNotificationsIfNeeded() {
    guard !observersInstalled else { return }
    observersInstalled = true
    let center = NotificationCenter.default
    center.addObserver(
      self,
      selector: #selector(handleInterruption(_:)),
      name: AVAudioSession.interruptionNotification,
      object: AVAudioSession.sharedInstance()
    )
    center.addObserver(
      self,
      selector: #selector(handleRouteChange(_:)),
      name: AVAudioSession.routeChangeNotification,
      object: AVAudioSession.sharedInstance()
    )
    center.addObserver(
      self,
      selector: #selector(handleSignificantTimeChange(_:)),
      name: UIApplication.significantTimeChangeNotification,
      object: nil
    )
  }

  @objc private func handleInterruption(_ notification: Notification) {
    guard let userInfo = notification.userInfo,
      let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
      let type = AVAudioSession.InterruptionType(rawValue: typeValue)
    else { return }

    onMain {
      guard self.prefs.isRunning else { return }
      if type == .ended {
        self.activateIdleMixingSession()
        self.startSilentLoop()
        self.scheduleNextSlot(from: Date())
        self.emitState()
      }
    }
  }

  @objc private func handleRouteChange(_ notification: Notification) {
    onMain {
      guard self.prefs.isRunning else { return }
      if !self.activeDucking {
        self.activateIdleMixingSession()
        self.startSilentLoop()
      }
    }
  }

  @objc private func handleSignificantTimeChange(_ notification: Notification) {
    onMain {
      guard self.prefs.isRunning else { return }
      self.scheduleNextSlot(from: Date())
      self.emitState()
    }
  }

  private func emitState() {
    let snapshot = currentStateMap()
    onMain {
      self.onStateChanged?(snapshot)
    }
  }

  private func onMain(_ block: @escaping () -> Void) {
    if Thread.isMainThread {
      block()
    } else {
      DispatchQueue.main.async(execute: block)
    }
  }
}

extension ChimeEngine: AVAudioPlayerDelegate {
  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    guard player === chimePlayer else { return }
    onMain {
      let callback = self.chimeCompletion
      self.chimeCompletion = nil
      self.chimePlayer = nil
      callback?()
    }
  }

  func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
    guard player === chimePlayer else { return }
    onMain {
      let callback = self.chimeCompletion
      self.chimeCompletion = nil
      self.chimePlayer = nil
      callback?()
    }
  }
}

extension ChimeEngine: AVSpeechSynthesizerDelegate {
  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    onMain {
      let callback = self.speechCompletion
      self.speechCompletion = nil
      callback?()
    }
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    onMain {
      let callback = self.speechCompletion
      self.speechCompletion = nil
      callback?()
    }
  }
}
