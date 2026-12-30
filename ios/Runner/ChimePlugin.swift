import Flutter
import UIKit

final class ChimePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private static let methodChannelName = "com.nnannnann.checktimer/methods"
  private static let eventChannelName = "com.nnannnann.checktimer/events"

  private var eventSink: FlutterEventSink?

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = ChimePlugin()

    let methodChannel = FlutterMethodChannel(
      name: methodChannelName,
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: methodChannel)

    let eventChannel = FlutterEventChannel(
      name: eventChannelName,
      binaryMessenger: registrar.messenger()
    )
    eventChannel.setStreamHandler(instance)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let engine = ChimeEngine.shared
    let args = call.arguments as? [String: Any]

    switch call.method {
    case "getState":
      result(engine.currentStateMap())
    case "start":
      result(engine.start(with: args))
    case "stop":
      result(engine.stop())
    case "updateSettings":
      result(engine.updateSettings(with: args))
    case "playTestChime":
      engine.playTestChime(with: args)
      result(true)
    case "requestNotificationPermission":
      result(true)
    case "openExactAlarmSettings":
      result(false)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    ChimeEngine.shared.onStateChanged = { [weak self] state in
      self?.eventSink?(state)
    }
    events(ChimeEngine.shared.currentStateMap())
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    ChimeEngine.shared.onStateChanged = nil
    eventSink = nil
    return nil
  }
}
