import 'dart:async';

import 'package:checktimer_app/models/chime_config.dart';
import 'package:checktimer_app/services/chime_platform_service.dart';
import 'package:checktimer_app/services/chime_schedule_calculator.dart';
import 'package:checktimer_app/state/chime_controller.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeChimePlatformGateway implements ChimePlatformGateway {
  FakeChimePlatformGateway({
    ChimeEngineState? initialState,
    DateTime? now,
    this.notificationPermissionResult = true,
  })  : _state = initialState ?? const ChimeEngineState(),
        _now = now ?? DateTime(2026, 12, 30, 14, 7);

  final StreamController<ChimeEngineState> _streamController =
      StreamController<ChimeEngineState>.broadcast();
  final DateTime _now;
  ChimeEngineState _state;
  bool notificationPermissionResult;

  int startCalls = 0;
  int stopCalls = 0;
  int updateCalls = 0;
  int testChimeCalls = 0;
  int requestPermissionCalls = 0;
  int openExactAlarmCalls = 0;
  ChimeConfig? lastTestConfig;

  void emitExternalState(ChimeEngineState state) {
    _state = state;
    _streamController.add(state);
  }

  @override
  Stream<ChimeEngineState> get stateStream => _streamController.stream;

  @override
  Future<ChimeEngineState> getState() async => _state;

  @override
  Future<ChimeEngineState> start(ChimeConfig config) async {
    startCalls++;
    final nextFire = ChimeScheduleCalculator.nextFireTime(_now, config.intervalMinutes);
    _state = _state.copyWith(
      isRunning: true,
      nextFireEpochMs: nextFire.millisecondsSinceEpoch,
      settings: config,
    );
    return _state;
  }

  @override
  Future<ChimeEngineState> stop() async {
    stopCalls++;
    _state = _state.copyWith(isRunning: false, clearNextFire: true);
    return _state;
  }

  @override
  Future<ChimeEngineState> updateSettings(ChimeConfig config) async {
    updateCalls++;
    final nextFire = _state.isRunning
        ? ChimeScheduleCalculator.nextFireTime(_now, config.intervalMinutes).millisecondsSinceEpoch
        : null;
    _state = _state.copyWith(
      nextFireEpochMs: nextFire,
      clearNextFire: !_state.isRunning,
      settings: config,
    );
    return _state;
  }

  @override
  Future<bool> playTestChime(ChimeConfig config) async {
    testChimeCalls++;
    lastTestConfig = config;
    return true;
  }

  @override
  Future<bool> requestNotificationPermission() async {
    requestPermissionCalls++;
    _state = _state.copyWith(
      permissions: _state.permissions.copyWith(notificationsGranted: notificationPermissionResult),
    );
    return notificationPermissionResult;
  }

  @override
  Future<bool> openExactAlarmSettings() async {
    openExactAlarmCalls++;
    return true;
  }

  Future<void> dispose() async {
    await _streamController.close();
  }
}

void main() {
  test('toggles running state and requests Android notification permission on first start', () async {
    final gateway = FakeChimePlatformGateway(
      initialState: const ChimeEngineState(
        isRunning: false,
        permissions: ChimePermissions(notificationsGranted: false, exactAlarmGranted: false),
      ),
    );
    addTearDown(gateway.dispose);

    final controller = ChimeController(
      gateway: gateway,
      clock: () => DateTime(2026, 12, 30, 14, 7),
      isAndroid: true,
    );
    addTearDown(controller.dispose);

    await controller.initialize();
    expect(controller.isRunning, isFalse);

    await controller.toggleEnabled();
    expect(gateway.requestPermissionCalls, 1);
    expect(gateway.startCalls, 1);
    expect(controller.isRunning, isTrue);
    expect(controller.nextFireDateTime, DateTime(2026, 12, 30, 14, 15));

    await controller.toggleEnabled();
    expect(gateway.stopCalls, 1);
    expect(controller.isRunning, isFalse);
    expect(controller.nextFireDateTime, isNull);
  });

  test('updates settings, triggers test chime, and syncs external event stream', () async {
    final gateway = FakeChimePlatformGateway();
    addTearDown(gateway.dispose);

    final controller = ChimeController(
      gateway: gateway,
      clock: () => DateTime(2026, 12, 30, 14, 7),
    );
    addTearDown(controller.dispose);

    await controller.initialize();
    await controller.setIntervalMinutes(30);
    await controller.setSoundMode(SoundMode.speechOnly);
    await controller.setDuckAudio(false);
    await controller.setQuietHours(enabled: true, startMinute: 22 * 60, endMinute: 6 * 60);

    expect(controller.config.intervalMinutes, 30);
    expect(controller.config.soundMode, SoundMode.speechOnly);
    expect(controller.config.duckAudio, isFalse);
    expect(controller.config.quietHoursEnabled, isTrue);
    expect(gateway.updateCalls, 4);

    final tested = await controller.playTestChime();
    expect(tested, isTrue);
    expect(gateway.testChimeCalls, 1);
    expect(gateway.lastTestConfig?.soundMode, SoundMode.speechOnly);

    gateway.emitExternalState(
      ChimeEngineState(
        isRunning: true,
        nextFireEpochMs: DateTime(2026, 12, 30, 14, 30).millisecondsSinceEpoch,
        settings: controller.config,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(controller.isRunning, isTrue);
    expect(controller.nextFireDateTime, DateTime(2026, 12, 30, 14, 30));
  });
}
