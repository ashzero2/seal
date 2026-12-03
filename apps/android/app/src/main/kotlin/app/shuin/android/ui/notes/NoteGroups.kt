package app.shuin.android.ui.notes

import app.shuin.core.NoteRow
import app.shuin.core.NoteSort
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId

/** List sections, as in Apple Notes: pinned first, then by how recent the sort's date is. */
sealed interface NoteGroup {
    data object Pinned : NoteGroup
    /** The unpinned rest when there are no date sections (title sort). */
    data object Notes : NoteGroup
    data object Today : NoteGroup
    data object Yesterday : NoteGroup
    data object PreviousWeek : NoteGroup
    data object PreviousMonth : NoteGroup
    data class Month(val month: YearMonth, val showYear: Boolean) : NoteGroup
}

data class NoteSection(val group: NoteGroup?, val notes: List<NoteRow>)

/**
 * The store already orders pinned notes first, then by [sort], so sections are contiguous runs.
 * Trash is ordered by when notes were trashed, which rows don't carry, so it stays one unlabelled run.
 */
fun sectionNotes(notes: List<NoteRow>, sort: NoteSort, inTrash: Boolean, now: Long, zone: ZoneId): List<NoteSection> {
    if (inTrash || notes.isEmpty()) return listOf(NoteSection(null, notes))
    val today = Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
    val anyPinned = notes.any { it.pinned }
    val sections = ArrayList<NoteSection>()
    for (note in notes) {
        val group = when {
            note.pinned -> NoteGroup.Pinned
            sort == NoteSort.TITLE -> if (anyPinned) NoteGroup.Notes else null
            else -> dateGroup(if (sort == NoteSort.CREATED) note.createdAt else note.updatedAt, today, zone)
        }
        val last = sections.lastOrNull()
        if (last != null && last.group == group) {
            sections[sections.lastIndex] = last.copy(notes = last.notes + note)
        } else {
            sections += NoteSection(group, listOf(note))
        }
    }
    return sections
}

private fun dateGroup(epochMillis: Long, today: LocalDate, zone: ZoneId): NoteGroup {
    val date = Instant.ofEpochMilli(epochMillis).atZone(zone).toLocalDate()
    return when {
        !date.isBefore(today) -> NoteGroup.Today
        date == today.minusDays(1) -> NoteGroup.Yesterday
        date.isAfter(today.minusDays(7)) -> NoteGroup.PreviousWeek
        date.isAfter(today.minusDays(30)) -> NoteGroup.PreviousMonth
        else -> NoteGroup.Month(YearMonth.from(date), showYear = date.year != today.year)
    }
}
