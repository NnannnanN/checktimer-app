import 'package:checktimer_app/models/chime_config.dart';
import 'package:checktimer_app/services/chime_schedule_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChimeScheduleCalculator.nextFireTime', () {
    test('aligns common intervals to clock boundaries', () {
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 12, 30, 14, 7, 32), 15),
        DateTime(2026, 12, 30, 14, 15),
      );
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 12, 30, 14, 15, 0), 15),
        DateTime(2026, 12, 30, 14, 30),
      );
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 12, 30, 14, 59, 59), 1),
        DateTime(2026, 12, 30, 15, 0),
      );
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 12, 30, 14, 2, 10), 5),
        DateTime(2026, 12, 30, 14, 5),
      );
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 12, 30, 14, 29, 0), 30),
        DateTime(2026, 12, 30, 14, 30),
      );
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 12, 30, 14, 0, 0), 60),
        DateTime(2026, 12, 30, 15, 0),
      );
    });

    test('handles custom intervals and midnight/month/year rollovers', () {
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 12, 30, 0, 45), 45),
        DateTime(2026, 12, 30, 1, 30),
      );
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 12, 30, 0, 10), 90),
        DateTime(2026, 12, 30, 1, 30),
      );
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 12, 30, 23, 55), 15),
        DateTime(2026, 12, 31, 0, 0),
      );
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 1, 31, 23, 40), 30),
        DateTime(2026, 2, 1, 0, 0),
      );
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 12, 31, 23, 1), 60),
        DateTime(2027, 1, 1, 0, 0),
      );
    });

    test('clamps out-of-range intervals', () {
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 12, 30, 14, 7, 12), 0),
        DateTime(2026, 12, 30, 14, 8),
      );
      expect(
        ChimeScheduleCalculator.nextFireTime(DateTime(2026, 12, 30, 0, 5), 500),
        DateTime(2026, 12, 30, 3, 0),
      );
    });
  });

  group('ChimeScheduleCalculator.upcomingFireTimes', () {
    test('returns sequential clock-aligned slots', () {
      final list = ChimeScheduleCalculator.upcomingFireTimes(
        DateTime(2026, 12, 30, 14, 7),
        15,
        count: 3,
      );
      expect(list, [
        DateTime(2026, 12, 30, 14, 15),
        DateTime(2026, 12, 30, 14, 30),
        DateTime(2026, 12, 30, 14, 45),
      ]);
    });
  });

  group('ChimeScheduleCalculator.isInQuietHours', () {
    test('handles disabled, overnight, and same-day ranges', () {
      expect(
        ChimeScheduleCalculator.isInQuietHours(
          DateTime(2026, 12, 30, 23, 30),
          enabled: false,
          startMinute: 23 * 60,
          endMinute: 7 * 60,
        ),
        isFalse,
      );
      expect(
        ChimeScheduleCalculator.isInQuietHours(
          DateTime(2026, 12, 30, 23, 0),
          enabled: true,
          startMinute: 23 * 60,
          endMinute: 7 * 60,
        ),
        isTrue,
      );
      expect(
        ChimeScheduleCalculator.isInQuietHours(
          DateTime(2026, 12, 30, 6, 59),
          enabled: true,
          startMinute: 23 * 60,
          endMinute: 7 * 60,
        ),
        isTrue,
      );
      expect(
        ChimeScheduleCalculator.isInQuietHours(
          DateTime(2026, 12, 30, 7, 0),
          enabled: true,
          startMinute: 23 * 60,
          endMinute: 7 * 60,
        ),
        isFalse,
      );
      expect(
        ChimeScheduleCalculator.isInQuietHours(
          DateTime(2026, 12, 30, 10, 30),
          enabled: true,
          startMinute: 9 * 60,
          endMinute: 12 * 60,
        ),
        isTrue,
      );
      expect(
        ChimeScheduleCalculator.isInQuietHours(
          DateTime(2026, 12, 30, 12, 0),
          enabled: true,
          startMinute: 9 * 60,
          endMinute: 12 * 60,
        ),
        isFalse,
      );
    });
  });

  group('Formatting & ChimeConfig serialization', () {
    test('formats Japanese announcements and countdowns', () {
      expect(
        ChimeScheduleCalculator.formatAnnouncementJa(DateTime(2026, 12, 30, 14, 0)),
        '14時ちょうどです',
      );
      expect(
        ChimeScheduleCalculator.formatAnnouncementJa(DateTime(2026, 12, 30, 14, 15)),
        '14時15分です',
      );
      expect(
        ChimeScheduleCalculator.formatCountdown(const Duration(minutes: 12, seconds: 5)),
        'あと 12分05秒',
      );
      expect(
        ChimeScheduleCalculator.formatCountdown(const Duration(hours: 1, minutes: 20)),
        'あと 1時間20分',
      );
      expect(
        ChimeScheduleCalculator.formatCountdown(const Duration(seconds: 45)),
        'あと 45秒',
      );
    });

    test('round-trips ChimeConfig through map with normalization', () {
      const original = ChimeConfig(
        intervalMinutes: 30,
        soundMode: SoundMode.chimeOnly,
        chimePreset: ChimePreset.twoTone,
        volume: 0.65,
        duckAudio: false,
        quietHoursEnabled: true,
        quietStartMinute: 22 * 60 + 30,
        quietEndMinute: 6 * 60 + 45,
      );
      final restored = ChimeConfig.fromMap(original.toMap());
      expect(restored, original);

      final clamped = ChimeConfig.fromMap({
        'intervalMinutes': 999,
        'volume': 5.0,
        'soundMode': 'unknown',
        'chimePreset': 'unknown',
      });
      expect(clamped.intervalMinutes, 180);
      expect(clamped.volume, 1.0);
      expect(clamped.soundMode, SoundMode.chimeAndSpeech);
      expect(clamped.chimePreset, ChimePreset.timeSignal);
    });
  });
}
