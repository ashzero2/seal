package app.shuin.android.ui.common

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId

/** The quiet date forms a note list shows; exact times belong elsewhere. Matches the Mac app. */
sealed interface RelativeDate {
    data object JustNow : RelativeDate
    data class MinutesAgo(val minutes: Int) : RelativeDate
    data class HoursAgo(val hours: Int) : RelativeDate
    data object Yesterday : RelativeDate
    data class OnDate(val date: LocalDate, val showYear: Boolean) : RelativeDate

    companion object {
        fun of(epochMillis: Long, nowMillis: Long, zone: ZoneId): RelativeDate {
            val seconds = (nowMillis - epochMillis) / 1000
            // Also covers small clock skew: dates slightly in the future read as now.
            if (seconds < 60) return JustNow
            if (seconds < 3600) return MinutesAgo((seconds / 60).toInt())
            if (seconds < 86_400) return HoursAgo((seconds / 3600).toInt())
            val date = Instant.ofEpochMilli(epochMillis).atZone(zone).toLocalDate()
            val today = Instant.ofEpochMilli(nowMillis).atZone(zone).toLocalDate()
            if (date == today.minusDays(1)) return Yesterday
            return OnDate(date, showYear = date.year != today.year)
        }
    }
}

/** A list row's date: the time today, then Yesterday, the weekday this week, else the date. */
sealed interface RowDate {
    data class Time(val time: LocalTime) : RowDate
    data object Yesterday : RowDate
    data class Weekday(val day: DayOfWeek) : RowDate
    data class OnDate(val date: LocalDate, val showYear: Boolean) : RowDate

    companion object {
        fun of(epochMillis: Long, nowMillis: Long, zone: ZoneId): RowDate {
            val at = Instant.ofEpochMilli(epochMillis).atZone(zone)
            val today = Instant.ofEpochMilli(nowMillis).atZone(zone).toLocalDate()
            val date = at.toLocalDate()
            return when {
                !date.isBefore(today) -> Time(at.toLocalTime())
                date == today.minusDays(1) -> Yesterday
                date.isAfter(today.minusDays(7)) -> Weekday(date.dayOfWeek)
                else -> OnDate(date, showYear = date.year != today.year)
            }
        }
    }
}
