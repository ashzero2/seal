package app.shuin.android.ui.common

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId

class RelativeDateTest {
    private val zone = ZoneId.of("Asia/Kolkata")
    private val now = millis(2026, 11, 29, 9, 30)

    private fun millis(y: Int, m: Int, d: Int, h: Int, min: Int) =
        LocalDateTime.of(y, m, d, h, min).atZone(zone).toInstant().toEpochMilli()

    private fun of(epochMillis: Long) = RelativeDate.of(epochMillis, now, zone)

    @Test
    fun recentEditsAndSmallClockSkewReadAsJustNow() {
        assertEquals(RelativeDate.JustNow, of(now - 59_000))
        assertEquals(RelativeDate.JustNow, of(now + 30_000))
    }

    @Test
    fun minutesThenHours() {
        assertEquals(RelativeDate.MinutesAgo(1), of(now - 60_000))
        assertEquals(RelativeDate.MinutesAgo(59), of(now - 59 * 60_000))
        assertEquals(RelativeDate.HoursAgo(1), of(now - 60 * 60_000))
        assertEquals(RelativeDate.HoursAgo(23), of(now - 23 * 3_600_000))
    }

    @Test
    fun yesterdayIsTheCalendarDayBefore() {
        assertEquals(RelativeDate.Yesterday, of(millis(2026, 11, 28, 8, 0)))
    }

    @Test
    fun olderDatesShowTheYearOnlyWhenItDiffers() {
        assertEquals(RelativeDate.OnDate(LocalDate.of(2026, 11, 20), showYear = false), of(millis(2026, 11, 20, 12, 0)))
        assertEquals(RelativeDate.OnDate(LocalDate.of(2025, 12, 31), showYear = true), of(millis(2025, 12, 31, 12, 0)))
    }
}
