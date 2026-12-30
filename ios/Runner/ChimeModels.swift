import Foundation

enum SoundMode: String {
  case chimeOnly
  case speechOnly
  case chimeAndSpeech

  static func from(wire: String?) -> SoundMode {
    guard let wire, let mode = SoundMode(rawValue: wire) else {
      return .chimeAndSpeech
    }
    return mode
  }
}

enum ChimePreset: String {
  case timeSignal
  case softBell
  case twoTone

  var resourceName: String {
    switch self {
    case .timeSignal: return "chime_time_signal"
    case .softBell: return "chime_soft_bell"
    case .twoTone: return "chime_two_tone"
    }
  }

  static func from(wire: String?) -> ChimePreset {
    guard let wire, let preset = ChimePreset(rawValue: wire) else {
      return .timeSignal
    }
    return preset
  }
}

struct ChimeConfig {
  let intervalMinutes: Int
  let soundMode: SoundMode
  let chimePreset: ChimePreset
  let volume: Double
  let duckAudio: Bool
  let quietHoursEnabled: Bool
  let quietStartMinute: Int
  let quietEndMinute: Int

  static let defaultConfig = ChimeConfig(
    intervalMinutes: 15,
    soundMode: .chimeAndSpeech,
    chimePreset: .timeSignal,
    volume: 0.85,
    duckAudio: true,
    quietHoursEnabled: false,
    quietStartMinute: 23 * 60,
    quietEndMinute: 7 * 60
  )

  func normalized() -> ChimeConfig {
    ChimeConfig(
      intervalMinutes: max(1, min(180, intervalMinutes)),
      soundMode: soundMode,
      chimePreset: chimePreset,
      volume: max(0.1, min(1.0, volume)),
      duckAudio: duckAudio,
      quietHoursEnabled: quietHoursEnabled,
      quietStartMinute: max(0, min(1439, quietStartMinute)),
      quietEndMinute: max(0, min(1439, quietEndMinute))
    )
  }

  func toMap() -> [String: Any] {
    [
      "intervalMinutes": intervalMinutes,
      "soundMode": soundMode.rawValue,
      "chimePreset": chimePreset.rawValue,
      "volume": volume,
      "duckAudio": duckAudio,
      "quietHoursEnabled": quietHoursEnabled,
      "quietStartMinute": quietStartMinute,
      "quietEndMinute": quietEndMinute,
    ]
  }

  static func from(map: [String: Any]?, fallback: ChimeConfig = .defaultConfig) -> ChimeConfig {
    guard let map else { return fallback.normalized() }
    let interval = (map["intervalMinutes"] as? NSNumber)?.intValue ?? fallback.intervalMinutes
    let soundMode = SoundMode.from(wire: (map["soundMode"] as? String) ?? fallback.soundMode.rawValue)
    let chimePreset = ChimePreset.from(wire: (map["chimePreset"] as? String) ?? fallback.chimePreset.rawValue)
    let volume = (map["volume"] as? NSNumber)?.doubleValue ?? fallback.volume
    let duckAudio = (map["duckAudio"] as? Bool) ?? fallback.duckAudio
    let quietEnabled = (map["quietHoursEnabled"] as? Bool) ?? fallback.quietHoursEnabled
    let quietStart = (map["quietStartMinute"] as? NSNumber)?.intValue ?? fallback.quietStartMinute
    let quietEnd = (map["quietEndMinute"] as? NSNumber)?.intValue ?? fallback.quietEndMinute

    return ChimeConfig(
      intervalMinutes: interval,
      soundMode: soundMode,
      chimePreset: chimePreset,
      volume: volume,
      duckAudio: duckAudio,
      quietHoursEnabled: quietEnabled,
      quietStartMinute: quietStart,
      quietEndMinute: quietEnd
    ).normalized()
  }
}

final class ChimePreferences {
  private let defaults: UserDefaults

  private enum Keys {
    static let intervalMinutes = "checktimer.interval_minutes"
    static let soundMode = "checktimer.sound_mode"
    static let chimePreset = "checktimer.chime_preset"
    static let volume = "checktimer.volume"
    static let duckAudio = "checktimer.duck_audio"
    static let quietEnabled = "checktimer.quiet_enabled"
    static let quietStart = "checktimer.quiet_start_minute"
    static let quietEnd = "checktimer.quiet_end_minute"
    static let isRunning = "checktimer.is_running"
    static let nextFireMs = "checktimer.next_fire_epoch_ms"
    static let lastFiredMs = "checktimer.last_fired_epoch_ms"
    static let lastProcessedTargetMs = "checktimer.last_processed_target_ms"
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  func loadConfig() -> ChimeConfig {
    let interval = defaults.object(forKey: Keys.intervalMinutes) as? Int ?? 15
    let soundMode = SoundMode.from(wire: defaults.string(forKey: Keys.soundMode))
    let chimePreset = ChimePreset.from(wire: defaults.string(forKey: Keys.chimePreset))
    let volume = defaults.object(forKey: Keys.volume) as? Double ?? 0.85
    let duckAudio = defaults.object(forKey: Keys.duckAudio) as? Bool ?? true
    let quietEnabled = defaults.object(forKey: Keys.quietEnabled) as? Bool ?? false
    let quietStart = defaults.object(forKey: Keys.quietStart) as? Int ?? (23 * 60)
    let quietEnd = defaults.object(forKey: Keys.quietEnd) as? Int ?? (7 * 60)

    return ChimeConfig(
      intervalMinutes: interval,
      soundMode: soundMode,
      chimePreset: chimePreset,
      volume: volume,
      duckAudio: duckAudio,
      quietHoursEnabled: quietEnabled,
      quietStartMinute: quietStart,
      quietEndMinute: quietEnd
    ).normalized()
  }

  func saveConfig(_ config: ChimeConfig) {
    let safe = config.normalized()
    defaults.set(safe.intervalMinutes, forKey: Keys.intervalMinutes)
    defaults.set(safe.soundMode.rawValue, forKey: Keys.soundMode)
    defaults.set(safe.chimePreset.rawValue, forKey: Keys.chimePreset)
    defaults.set(safe.volume, forKey: Keys.volume)
    defaults.set(safe.duckAudio, forKey: Keys.duckAudio)
    defaults.set(safe.quietHoursEnabled, forKey: Keys.quietEnabled)
    defaults.set(safe.quietStartMinute, forKey: Keys.quietStart)
    defaults.set(safe.quietEndMinute, forKey: Keys.quietEnd)
  }

  var isRunning: Bool {
    get { defaults.bool(forKey: Keys.isRunning) }
    set { defaults.set(newValue, forKey: Keys.isRunning) }
  }

  var nextFireEpochMs: Int64? {
    get { (defaults.object(forKey: Keys.nextFireMs) as? NSNumber)?.int64Value }
    set {
      if let newValue {
        defaults.set(NSNumber(value: newValue), forKey: Keys.nextFireMs)
      } else {
        defaults.removeObject(forKey: Keys.nextFireMs)
      }
    }
  }

  var lastFiredEpochMs: Int64? {
    get { (defaults.object(forKey: Keys.lastFiredMs) as? NSNumber)?.int64Value }
    set {
      if let newValue {
        defaults.set(NSNumber(value: newValue), forKey: Keys.lastFiredMs)
      } else {
        defaults.removeObject(forKey: Keys.lastFiredMs)
      }
    }
  }

  var lastProcessedTargetMs: Int64 {
    get { (defaults.object(forKey: Keys.lastProcessedTargetMs) as? NSNumber)?.int64Value ?? -1 }
    set { defaults.set(NSNumber(value: newValue), forKey: Keys.lastProcessedTargetMs) }
  }
}
