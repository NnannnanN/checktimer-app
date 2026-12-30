import 'package:checktimer_app/main.dart';
import 'package:checktimer_app/models/chime_config.dart';
import 'package:checktimer_app/state/chime_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chime_controller_test.dart';

void main() {
  testWidgets('toggles power button, selects interval and custom sheet, toggles sound/ducking/quiet hours',
      (tester) async {
    final gateway = FakeChimePlatformGateway(
      now: DateTime(2026, 12, 30, 14, 7),
    );
    addTearDown(gateway.dispose);

    final controller = ChimeController(
      gateway: gateway,
      clock: () => DateTime(2026, 12, 30, 14, 7),
      isAndroid: false,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(CheckTimerApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('停止中'), findsOneWidget);
    expect(find.text('タップして時報をオン'), findsOneWidget);
    expect(find.byKey(const Key('permission_banner')), findsNothing);

    await tester.tap(find.byKey(const Key('power_toggle_button')));
    await tester.pumpAndSettle();

    expect(find.text('稼働中'), findsOneWidget);
    expect(find.textContaining('次の時報 14:15'), findsOneWidget);

    await tester.tap(find.byKey(const Key('interval_chip_30')));
    await tester.pumpAndSettle();
    expect(controller.config.intervalMinutes, 30);
    expect(find.textContaining('予定: 14:30 → 15:00 → 15:30'), findsOneWidget);

    await tester.tap(find.byKey(const Key('interval_chip_custom')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('custom_interval_plus')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('custom_interval_apply')));
    await tester.pumpAndSettle();
    expect(controller.config.intervalMinutes, 31);

    await tester.scrollUntilVisible(
      find.byKey(const Key('sound_mode_selector')),
      200,
    );
    await tester.ensureVisible(find.text('音声'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('音声'));
    await tester.pumpAndSettle();
    expect(controller.config.soundMode, SoundMode.speechOnly);
    expect(find.byKey(const Key('preset_chip_timeSignal')), findsNothing);

    await tester.tap(find.text('両方'));
    await tester.pumpAndSettle();
    expect(controller.config.soundMode, SoundMode.chimeAndSpeech);
    expect(find.byKey(const Key('preset_chip_softBell')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const Key('duck_audio_switch')),
      200,
    );
    await tester.ensureVisible(find.byKey(const Key('duck_audio_switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('duck_audio_switch')));
    await tester.pumpAndSettle();
    expect(controller.config.duckAudio, isFalse);

    await tester.scrollUntilVisible(
      find.byKey(const Key('test_chime_button')),
      200,
    );
    await tester.ensureVisible(find.byKey(const Key('test_chime_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('test_chime_button')));
    await tester.pumpAndSettle();
    expect(gateway.testChimeCalls, 1);

    await tester.scrollUntilVisible(
      find.byKey(const Key('quiet_hours_switch')),
      200,
    );
    await tester.ensureVisible(find.byKey(const Key('quiet_hours_switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quiet_hours_switch')));
    await tester.pumpAndSettle();
    expect(controller.config.quietHoursEnabled, isTrue);
    expect(find.byKey(const Key('quiet_start_button')), findsOneWidget);
    expect(find.byKey(const Key('quiet_end_button')), findsOneWidget);
  });

  testWidgets('shows permission banner on Android when permissions are missing and hides when granted',
      (tester) async {
    final gateway = FakeChimePlatformGateway(
      initialState: const ChimeEngineState(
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

    await tester.pumpWidget(CheckTimerApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('permission_banner')), findsOneWidget);
    expect(find.byKey(const Key('grant_notification_button')), findsOneWidget);
    expect(find.byKey(const Key('grant_exact_alarm_button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('grant_exact_alarm_button')));
    await tester.pumpAndSettle();
    expect(gateway.openExactAlarmCalls, 1);

    gateway.emitExternalState(
      const ChimeEngineState(
        permissions: ChimePermissions(notificationsGranted: true, exactAlarmGranted: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('permission_banner')), findsNothing);
  });
}
