package app.shuin.android.ui.notes

import app.shuin.android.ui.common.RowDate
import app.shuin.core.NoteRow
import app.shuin.core.NoteSort
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.YearMonth
import java.time.ZoneId

class NoteGroupsTest {
    private val zone = ZoneId.of("Asia/Kolkata")
    private val now = millis(2026, 11, 29, 9, 30)

    private fun millis(y: Int, m: Int, d: Int, h: Int = 12, min: Int = 0) =
        LocalDateTime.of(y, m, d, h, min).atZone(zone).toInstant().toEpochMilli()

    private fun row(id: String, updated: Long, pinned: Boolean = false, created: Long = updated) =
        NoteRow(id, id, "", pinned, false, false, false, created, updated)

    private fun sections(notes: List<NoteRow>, sort: NoteSort = NoteSort.UPDATED, inTrash: Boolean = false) =
        sectionNotes(notes, sort, inTrash, now, zone).map { s -> s.group to s.notes.map { it.id } }

    @Test
    fun pinnedFirstThenByHowRecent() {
        val notes = listOf(
            row("pin", millis(2026, 1, 3), pinned = true),
            row("today", millis(2026, 11, 29, 8)),
            row("yesterday", millis(2026, 11, 28, 23)),
            row("week", millis(2026, 11, 24)),
            row("month", millis(2026, 11, 5)),
            row("october", millis(2026, 10, 2)),
            row("lastYear", millis(2025, 12, 31)),
        )
        assertEquals(
            listOf(
                NoteGroup.Pinned to listOf("pin"),
                NoteGroup.Today to listOf("today"),
                NoteGroup.Yesterday to listOf("yesterday"),
                NoteGroup.PreviousWeek to listOf("week"),
                NoteGroup.PreviousMonth to listOf("month"),
                NoteGroup.Month(YearMonth.of(2026, 10), showYear = false) to listOf("october"),
                NoteGroup.Month(YearMonth.of(2025, 12), showYear = true) to listOf("lastYear"),
            ),
            sections(notes),
        )
    }

    @Test
    fun creationSortGroupsByCreationDate() {
        val notes = listOf(row("old", updated = millis(2026, 11, 29), created = millis(2026, 9, 1)))
        assertEquals(listOf(NoteGroup.Month(YearMonth.of(2026, 9), false) to listOf("old")), sections(notes, NoteSort.CREATED))
    }

    @Test
    fun titleSortOnlySeparatesPinned() {
        val a = row("a", millis(2026, 11, 29))
        assertEquals(listOf(null to listOf("a")), sections(listOf(a), NoteSort.TITLE))
        assertEquals(
            listOf(NoteGroup.Pinned to listOf("p"), NoteGroup.Notes to listOf("a")),
            sections(listOf(row("p", millis(2020, 1, 1), pinned = true), a), NoteSort.TITLE),
        )
    }

    @Test
    fun trashIsOneUnlabelledRun() {
        val notes = listOf(row("a", millis(2026, 11, 29)), row("b", millis(2025, 1, 1)))
        assertEquals(listOf(null to listOf("a", "b")), sections(notes, inTrash = true))
    }

    @Test
    fun rowDatesNarrowWithAge() {
        fun of(t: Long) = RowDate.of(t, now, zone)
        assertEquals(RowDate.Time(LocalTime.of(8, 5)), of(millis(2026, 11, 29, 8, 5)))
        assertEquals(RowDate.Yesterday, of(millis(2026, 11, 28, 22)))
        assertEquals(RowDate.Weekday(DayOfWeek.TUESDAY), of(millis(2026, 11, 24)))
        assertEquals(RowDate.OnDate(LocalDate.of(2026, 11, 22), showYear = false), of(millis(2026, 11, 22)))
        assertEquals(RowDate.OnDate(LocalDate.of(2025, 3, 1), showYear = true), of(millis(2025, 3, 1)))
    }
}
