import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/chime_config.dart';
import 'chime_schedule_calculator.dart';

abstract class ChimePlatformGateway {
  Stream<ChimeEngineState> get stateStream;
  Future<ChimeEngineState> getState();
  Future<ChimeEngineState> start(ChimeConfig config);
  Future<ChimeEngineState> stop();
  Future<ChimeEngineState> updateSettings(ChimeConfig config);
  Future<bool> playTestChime(ChimeConfig config);
  Future<bool> requestNotificationPermission();
  Future<bool> openExactAlarmSettings();
}

class MethodChannelChimePlatformGateway implements ChimePlatformGateway {
  MethodChannelChimePlatformGateway({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName),
        _eventChannel = eventChannel ?? const EventChannel(eventChannelName);

  static const String methodChannelName = 'com.nnannnann.checktimer/methods';
  static const String eventChannelName = 'com.nnannnann.checktimer/events';
  static const String _fallbackPrefsKey = 'checktimer_fallback_config_json';

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  ChimeConfig _fallbackConfig = const ChimeConfig();
  bool _fallbackRunning = false;

  @override
  Stream<ChimeEngineState> get stateStream {
    try {
      return _eventChannel.receiveBroadcastStream().map((event) {
        if (event is Map) {
          return ChimeEngineState.fromMap(event);
        }
        return ChimeEngineState(
          isRunning: _fallbackRunning,
          settings: _fallbackConfig,
        );
      }).handleError((Object _) {
        // Ignore platform stream errors (e.g. web/desktop preview without native code).
      });
    } on MissingPluginException {
      return const Stream.empty();
    }
  }

  @override
  Future<ChimeEngineState> getState() async {
    try {
      final result = await _methodChannel.invokeMethod<Object?>('getState');
      if (result is Map) {
        final state = ChimeEngineState.fromMap(result);
        _fallbackConfig = state.settings;
        _fallbackRunning = state.isRunning;
        return state;
      }
    } on MissingPluginException {
      await _loadFallbackConfig();
    }
    return _buildFallbackState();
  }

  @override
  Future<ChimeEngineState> start(ChimeConfig config) async {
    final safe = config.normalized();
    _fallbackConfig = safe;
    try {
      final result = await _methodChannel.invokeMethod<Object?>('start', safe.toMap());
      if (result is Map) {
        final state = ChimeEngineState.fromMap(result);
        _fallbackRunning = state.isRunning;
        return state;
      }
    } on MissingPluginException {
      _fallbackRunning = true;
      await _saveFallbackConfig(safe);
    }
    return _buildFallbackState();
  }

  @override
  Future<ChimeEngineState> stop() async {
    try {
      final result = await _methodChannel.invokeMethod<Object?>('stop');
      if (result is Map) {
        final state = ChimeEngineState.fromMap(result);
        _fallbackRunning = state.isRunning;
        return state;
      }
    } on MissingPluginException {
      _fallbackRunning = false;
    }
    return _buildFallbackState();
  }

  @override
  Future<ChimeEngineState> updateSettings(ChimeConfig config) async {
    final safe = config.normalized();
    _fallbackConfig = safe;
    try {
      final result = await _methodChannel.invokeMethod<Object?>('updateSettings', safe.toMap());
      if (result is Map) {
        return ChimeEngineState.fromMap(result);
      }
    } on MissingPluginException {
      await _saveFallbackConfig(safe);
    }
    return _buildFallbackState();
  }

  @override
  Future<bool> playTestChime(ChimeConfig config) async {
    try {
      final result = await _methodChannel.invokeMethod<bool>(
        'playTestChime',
        config.normalized().toMap(),
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> requestNotificationPermission() async {
    try {
      final result = await _methodChannel.invokeMethod<bool>('requestNotificationPermission');
      return result ?? true;
    } on MissingPluginException {
      return true;
    }
  }

  @override
  Future<bool> openExactAlarmSettings() async {
    try {
      final result = await _methodChannel.invokeMethod<bool>('openExactAlarmSettings');
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  ChimeEngineState _buildFallbackState() {
    final nextFire = _fallbackRunning
        ? ChimeScheduleCalculator.nextFireTime(DateTime.now(), _fallbackConfig.intervalMinutes)
            .millisecondsSinceEpoch
        : null;
    return ChimeEngineState(
      isRunning: _fallbackRunning,
      nextFireEpochMs: nextFire,
      settings: _fallbackConfig,
      permissions: const ChimePermissions(),
    );
  }

  Future<void> _loadFallbackConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_fallbackPrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _fallbackConfig = ChimeConfig.fromMap(decoded);
        }
      }
    } catch (_) {
      // Keep default config when fallback prefs are unavailable.
    }
  }

  Future<void> _saveFallbackConfig(ChimeConfig config) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_fallbackPrefsKey, jsonEncode(config.toMap()));
    } catch (_) {
      // Ignore fallback persistence errors.
    }
  }
}
