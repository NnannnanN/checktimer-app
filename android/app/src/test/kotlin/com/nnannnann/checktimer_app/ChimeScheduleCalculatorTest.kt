package com.nnannnann.checktimer_app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.TimeZone

class ChimeScheduleCalculatorTest {
    private val jst: TimeZone = TimeZone.getTimeZone("Asia/Tokyo")

    private fun epoch(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int = 0,
        millisecond: Int = 0,
    ): Long {
        return Calendar.getInstance(jst).apply {
            set(Calendar.YEAR, year)
            set(Calendar.MONTH, month - 1)
            set(Calendar.DAY_OF_MONTH, day)
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, minute)
            set(Calendar.SECOND, second)
            set(Calendar.MILLISECOND, millisecond)
        }.timeInMillis
    }

    @Test
    fun nextFireTime_fifteenMinuteInterval_alignsToQuarterHours() {
        assertEquals(
            epoch(2026, 12, 30, 14, 15),
            ChimeScheduleCalculator.nextFireTimeMillis(epoch(2026, 12, 30, 14, 7, 32), 15, jst),
        )
        assertEquals(
            epoch(2026, 12, 30, 14, 30),
            ChimeScheduleCalculator.nextFireTimeMillis(epoch(2026, 12, 30, 14, 15, 0), 15, jst),
        )
        assertEquals(
            epoch(2026, 12, 30, 15, 0),
            ChimeScheduleCalculator.nextFireTimeMillis(epoch(2026, 12, 30, 14, 59, 59), 15, jst),
        )
    }

    @Test
    fun nextFireTime_sixtyAndCustomIntervals_rollAcrossMidnight() {
        assertEquals(
            epoch(2026, 12, 31, 0, 0),
            ChimeScheduleCalculator.nextFireTimeMillis(epoch(2026, 12, 30, 23, 55, 0), 15, jst),
        )
        assertEquals(
            epoch(2027, 1, 1, 0, 0),
            ChimeScheduleCalculator.nextFireTimeMillis(epoch(2026, 12, 31, 23, 0, 10), 60, jst),
        )
        assertEquals(
            epoch(2026, 12, 30, 1, 30),
            ChimeScheduleCalculator.nextFireTimeMillis(epoch(2026, 12, 30, 0, 45, 0), 45, jst),
        )
        assertEquals(
            epoch(2026, 12, 30, 1, 30),
            ChimeScheduleCalculator.nextFireTimeMillis(epoch(2026, 12, 30, 0, 10, 0), 90, jst),
        )
    }

    @Test
    fun nextFireTime_clampsInvalidIntervals() {
        assertEquals(
            epoch(2026, 12, 30, 14, 8),
            ChimeScheduleCalculator.nextFireTimeMillis(epoch(2026, 12, 30, 14, 7, 12), 0, jst),
        )
        assertEquals(
            epoch(2026, 12, 30, 3, 0),
            ChimeScheduleCalculator.nextFireTimeMillis(epoch(2026, 12, 30, 0, 1, 0), 999, jst),
        )
    }

    @Test
    fun isInQuietHours_handlesDisabledSameDayAndOvernight() {
        assertFalse(
            ChimeScheduleCalculator.isInQuietHours(
                epoch(2026, 12, 30, 23, 30),
                enabled = false,
                startMinute = 23 * 60,
                endMinute = 7 * 60,
                timeZone = jst,
            ),
        )
        // Overnight 23:00 - 07:00
        assertTrue(ChimeScheduleCalculator.isInQuietHours(epoch(2026, 12, 30, 23, 0), true, 1380, 420, jst))
        assertTrue(ChimeScheduleCalculator.isInQuietHours(epoch(2026, 12, 30, 6, 59), true, 1380, 420, jst))
        assertFalse(ChimeScheduleCalculator.isInQuietHours(epoch(2026, 12, 30, 7, 0), true, 1380, 420, jst))
        assertFalse(ChimeScheduleCalculator.isInQuietHours(epoch(2026, 12, 30, 22, 59), true, 1380, 420, jst))
        // Same-day 09:00 - 12:00
        assertTrue(ChimeScheduleCalculator.isInQuietHours(epoch(2026, 12, 30, 10, 0), true, 540, 720, jst))
        assertFalse(ChimeScheduleCalculator.isInQuietHours(epoch(2026, 12, 30, 12, 0), true, 540, 720, jst))
    }

    @Test
    fun formatAnnouncementJa_handlesTopOfHourAndMinutes() {
        assertEquals("14時ちょうどです", ChimeScheduleCalculator.formatAnnouncementJa(epoch(2026, 12, 30, 14, 0), jst))
        assertEquals("14時15分です", ChimeScheduleCalculator.formatAnnouncementJa(epoch(2026, 12, 30, 14, 15), jst))
        assertEquals("0時5分です", ChimeScheduleCalculator.formatAnnouncementJa(epoch(2026, 12, 30, 0, 5), jst))
    }
}
