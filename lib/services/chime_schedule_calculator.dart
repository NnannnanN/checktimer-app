class ChimeScheduleCalculator {
  static const int minIntervalMinutes = 1;
  static const int maxIntervalMinutes = 180;
  static const int _minutesPerDay = 24 * 60;

  static DateTime nextFireTime(DateTime now, int intervalMinutes) {
    final safeInterval = intervalMinutes.clamp(minIntervalMinutes, maxIntervalMinutes);
    final minutesSinceMidnight = now.hour * 60 + now.minute;
    final nextSlotMinutes = ((minutesSinceMidnight ~/ safeInterval) + 1) * safeInterval;

    if (nextSlotMinutes >= _minutesPerDay) {
      return DateTime(now.year, now.month, now.day + 1);
    }
    return DateTime(
      now.year,
      now.month,
      now.day,
      nextSlotMinutes ~/ 60,
      nextSlotMinutes % 60,
    );
  }

  static List<DateTime> upcomingFireTimes(
    DateTime now,
    int intervalMinutes, {
    int count = 3,
  }) {
    if (count <= 0) return const [];
    final results = <DateTime>[];
    var cursor = now;
    for (var i = 0; i < count; i++) {
      final next = nextFireTime(cursor, intervalMinutes);
      results.add(next);
      cursor = next;
    }
    return results;
  }

  static bool isInQuietHours(
    DateTime targetTime, {
    required bool enabled,
    required int startMinute,
    required int endMinute,
  }) {
    if (!enabled || startMinute == endMinute) return false;
    final currentMinute = targetTime.hour * 60 + targetTime.minute;
    if (startMinute < endMinute) {
      return currentMinute >= startMinute && currentMinute < endMinute;
    }
    return currentMinute >= startMinute || currentMinute < endMinute;
  }

  static String formatAnnouncementJa(DateTime targetTime) {
    if (targetTime.minute == 0) {
      return '${targetTime.hour}時ちょうどです';
    }
    return '${targetTime.hour}時${targetTime.minute}分です';
  }

  static String formatClockTime(DateTime time, {bool includeSeconds = false}) {
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    if (!includeSeconds) {
      return '$hh:$mm';
    }
    final ss = time.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  static String formatMinutesOfDay(int minuteOfDay) {
    final clamped = minuteOfDay.clamp(0, 1439);
    final hh = (clamped ~/ 60).toString().padLeft(2, '0');
    final mm = (clamped % 60).toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  static String formatCountdown(Duration remaining) {
    if (remaining.isNegative || remaining.inSeconds <= 0) {
      return 'まもなく';
    }
    final totalSeconds = remaining.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;

    if (hours > 0) {
      return 'あと $hours時間$minutes分';
    }
    if (minutes > 0) {
      return 'あと $minutes分${seconds.toString().padLeft(2, '0')}秒';
    }
    return 'あと $seconds秒';
  }
}
