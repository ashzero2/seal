package app.shuin.android.ui.common

import android.text.format.DateFormat
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.produceState
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import app.shuin.android.R
import kotlinx.coroutines.delay
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle

@Composable
fun RelativeDate.label(): String = when (this) {
    RelativeDate.JustNow -> stringResource(R.string.date_just_now)
    is RelativeDate.MinutesAgo -> pluralStringResource(R.plurals.date_minutes_ago, minutes, minutes)
    is RelativeDate.HoursAgo -> pluralStringResource(R.plurals.date_hours_ago, hours, hours)
    RelativeDate.Yesterday -> stringResource(R.string.date_yesterday)
    is RelativeDate.OnDate -> {
        val locale = LocalConfiguration.current.locales[0]
        val pattern = DateFormat.getBestDateTimePattern(locale, if (showYear) "dMMMy" else "dMMM")
        date.format(DateTimeFormatter.ofPattern(pattern, locale))
    }
}

@Composable
fun RowDate.label(): String {
    val context = LocalContext.current
    val locale = LocalConfiguration.current.locales[0]
    fun pattern(skeleton: String) = DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(locale, skeleton), locale)
    return when (this) {
        is RowDate.Time -> time.format(pattern(if (DateFormat.is24HourFormat(context)) "Hm" else "hm"))
        RowDate.Yesterday -> stringResource(R.string.date_yesterday)
        is RowDate.Weekday -> day.getDisplayName(TextStyle.SHORT, locale)
        is RowDate.OnDate -> date.format(pattern(if (showYear) "dMMMy" else "dMMM"))
    }
}

/** The current time, refreshed each minute so "5 minutes ago" keeps up while a list is open. */
@Composable
fun rememberNow(): State<Long> = produceState(System.currentTimeMillis()) {
    while (true) {
        delay(60_000)
        value = System.currentTimeMillis()
    }
}
