import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/chime_config.dart';
import '../services/chime_platform_service.dart';

class ChimeController extends ChangeNotifier {
  ChimeController({
    required this._gateway,
    DateTime Function()? clock,
    this._isAndroid = false,
  }) : _clock = clock ?? DateTime.now;

  final ChimePlatformGateway _gateway;
  final DateTime Function() _clock;
  final bool _isAndroid;

  ChimeEngineState _state = const ChimeEngineState();
  StreamSubscription<ChimeEngineState>? _stateSubscription;
  Timer? _updateDebounceTimer;
  bool _isBusy = false;
  bool _isTesting = false;
  bool _initialized = false;
  bool _disposed = false;

  ChimeEngineState get state => _state;
  ChimeConfig get config => _state.settings;
  bool get isRunning => _state.isRunning;
  ChimePermissions get permissions => _state.permissions;
  bool get isBusy => _isBusy;
  bool get isTesting => _isTesting;
  bool get isInitialized => _initialized;
  bool get isAndroidPlatform => _isAndroid;

  DateTime? get nextFireDateTime {
    final epochMs = _state.nextFireEpochMs;
    if (!_state.isRunning || epochMs == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(epochMs);
  }

  DateTime? get lastFiredDateTime {
    final epochMs = _state.lastFiredEpochMs;
    if (epochMs == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(epochMs);
  }

  DateTime get now => _clock();

  Future<void> initialize() async {
    if (_initialized) return;
    _stateSubscription = _gateway.stateStream.listen(_applyIncomingState);
    await syncState();
    _initialized = true;
    _safeNotify();
  }

  Future<void> syncState() async {
    final latest = await _gateway.getState();
    _applyIncomingState(latest);
  }

  Future<void> toggleEnabled() async {
    if (_isBusy) return;
    _isBusy = true;
    _safeNotify();
    try {
      if (_state.isRunning) {
        final updated = await _gateway.stop();
        _state = updated;
      } else {
        if (_isAndroid && !_state.permissions.notificationsGranted) {
          final granted = await _gateway.requestNotificationPermission();
          _state = _state.copyWith(
            permissions: _state.permissions.copyWith(notificationsGranted: granted),
          );
        }
        final updated = await _gateway.start(_state.settings);
        _state = updated;
      }
    } finally {
      _isBusy = false;
      _safeNotify();
    }
  }

  Future<void> setIntervalMinutes(int minutes) async {
    await _updateConfig(_state.settings.copyWith(intervalMinutes: minutes));
  }

  Future<void> setSoundMode(SoundMode mode) async {
    await _updateConfig(_state.settings.copyWith(soundMode: mode));
  }

  Future<void> setChimePreset(ChimePreset preset) async {
    await _updateConfig(_state.settings.copyWith(chimePreset: preset));
  }

  void previewVolume(double volume) {
    final nextConfig = _state.settings.copyWith(volume: volume);
    _state = _state.copyWith(settings: nextConfig);
    _safeNotify();
    _updateDebounceTimer?.cancel();
    _updateDebounceTimer = Timer(const Duration(milliseconds: 150), () {
      _pushConfigUpdate(nextConfig);
    });
  }

  Future<void> commitVolume(double volume) async {
    _updateDebounceTimer?.cancel();
    await _updateConfig(_state.settings.copyWith(volume: volume));
  }

  Future<void> setDuckAudio(bool enabled) async {
    await _updateConfig(_state.settings.copyWith(duckAudio: enabled));
  }

  Future<void> setQuietHours({
    bool? enabled,
    int? startMinute,
    int? endMinute,
  }) async {
    await _updateConfig(
      _state.settings.copyWith(
        quietHoursEnabled: enabled,
        quietStartMinute: startMinute,
        quietEndMinute: endMinute,
      ),
    );
  }

  Future<bool> playTestChime() async {
    if (_isTesting) return false;
    _isTesting = true;
    _safeNotify();
    try {
      return await _gateway.playTestChime(_state.settings);
    } finally {
      _isTesting = false;
      _safeNotify();
    }
  }

  Future<bool> requestNotificationPermission() async {
    final granted = await _gateway.requestNotificationPermission();
    _state = _state.copyWith(
      permissions: _state.permissions.copyWith(notificationsGranted: granted),
    );
    _safeNotify();
    return granted;
  }

  Future<bool> openExactAlarmSettings() async {
    final opened = await _gateway.openExactAlarmSettings();
    return opened;
  }

  Future<void> _updateConfig(ChimeConfig nextConfig) async {
    _updateDebounceTimer?.cancel();
    _state = _state.copyWith(settings: nextConfig);
    _safeNotify();
    await _pushConfigUpdate(nextConfig);
  }

  Future<void> _pushConfigUpdate(ChimeConfig nextConfig) async {
    final updated = await _gateway.updateSettings(nextConfig);
    _applyIncomingState(updated);
  }

  void _applyIncomingState(ChimeEngineState incoming) {
    _state = incoming;
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _updateDebounceTimer?.cancel();
    _stateSubscription?.cancel();
    super.dispose();
  }
}
