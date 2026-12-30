package com.nnannnann.checktimer_app

import java.util.Calendar
import java.util.TimeZone

object ChimeScheduleCalculator {
    const val MIN_INTERVAL_MINUTES = 1
    const val MAX_INTERVAL_MINUTES = 180
    private const val MINUTES_PER_DAY = 24 * 60

    fun nextFireTimeMillis(
        nowEpochMs: Long,
        intervalMinutes: Int,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): Long {
        val safeInterval = intervalMinutes.coerceIn(MIN_INTERVAL_MINUTES, MAX_INTERVAL_MINUTES)
        val cal = Calendar.getInstance(timeZone).apply {
            timeInMillis = nowEpochMs
        }
        val minutesSinceMidnight = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        val nextSlotMinutes = ((minutesSinceMidnight / safeInterval) + 1) * safeInterval

        cal.set(Calendar.SECOND, 0)
        cal.set(Calendar.MILLISECOND, 0)

        if (nextSlotMinutes >= MINUTES_PER_DAY) {
            cal.set(Calendar.HOUR_OF_DAY, 0)
            cal.set(Calendar.MINUTE, 0)
            cal.add(Calendar.DAY_OF_MONTH, 1)
        } else {
            cal.set(Calendar.HOUR_OF_DAY, nextSlotMinutes / 60)
            cal.set(Calendar.MINUTE, nextSlotMinutes % 60)
        }
        return cal.timeInMillis
    }

    fun isInQuietHours(
        targetEpochMs: Long,
        enabled: Boolean,
        startMinute: Int,
        endMinute: Int,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): Boolean {
        if (!enabled || startMinute == endMinute) return false
        val cal = Calendar.getInstance(timeZone).apply {
            timeInMillis = targetEpochMs
        }
        val currentMinute = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        return if (startMinute < endMinute) {
            currentMinute >= startMinute && currentMinute < endMinute
        } else {
            currentMinute >= startMinute || currentMinute < endMinute
        }
    }

    fun formatAnnouncementJa(
        targetEpochMs: Long,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): String {
        val cal = Calendar.getInstance(timeZone).apply {
            timeInMillis = targetEpochMs
        }
        val hour = cal.get(Calendar.HOUR_OF_DAY)
        val minute = cal.get(Calendar.MINUTE)
        return if (minute == 0) {
            "${hour}時ちょうどです"
        } else {
            "${hour}時${minute}分です"
        }
    }

    fun formatClockTime(
        epochMs: Long,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): String {
        val cal = Calendar.getInstance(timeZone).apply {
            timeInMillis = epochMs
        }
        val hour = cal.get(Calendar.HOUR_OF_DAY)
        val minute = cal.get(Calendar.MINUTE)
        return String.format(java.util.Locale.US, "%02d:%02d", hour, minute)
    }
}
