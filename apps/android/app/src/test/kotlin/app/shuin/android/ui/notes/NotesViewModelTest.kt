package app.shuin.android.ui.notes

import app.shuin.android.data.FakeNotesRepository
import app.shuin.android.data.sync.FakeSyncController
import app.shuin.android.data.sync.SyncNotice
import app.shuin.core.NoteFilter
import app.shuin.core.NoteSort
import app.shuin.core.TagNode
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class NotesViewModelTest {
    private val dispatcher = StandardTestDispatcher()
    private val repository = FakeNotesRepository()
    private val sync = FakeSyncController()

    @Before
    fun setUp() = Dispatchers.setMain(dispatcher)

    @After
    fun tearDown() = Dispatchers.resetMain()

    private fun TestScope.subscribed(vm: NotesViewModel) {
        backgroundScope.launch { vm.state.collect {} }
        advanceUntilIdle()
    }

    @Test
    fun listsNotesForTheSelectedPlace() = runTest(dispatcher) {
        repository.add("a")
        repository.add("b", pinned = true)
        repository.add("c", trashed = true)
        val vm = NotesViewModel(repository, sync)
        subscribed(vm)
        assertEquals(setOf("a", "b"), vm.state.value.notes?.map { it.id }?.toSet())

        vm.select(SidebarItem.Trash)
        advanceUntilIdle()
        assertEquals(listOf("c"), vm.state.value.notes?.map { it.id })
        assertEquals(NoteFilter.Trash, repository.queries.last().filter)
    }

    @Test
    fun theListUpdatesWhenTheLibraryChanges() = runTest(dispatcher) {
        val vm = NotesViewModel(repository, sync)
        subscribed(vm)
        assertEquals(emptyList<String>(), vm.state.value.notes?.map { it.id })
        repository.add("later")
        advanceUntilIdle()
        assertEquals(listOf("later"), vm.state.value.notes?.map { it.id })
    }

    @Test
    fun searchIsDebouncedAndTrimmed() = runTest(dispatcher) {
        val vm = NotesViewModel(repository, sync)
        subscribed(vm)
        val before = repository.queries.size
        vm.openSearch()
        vm.setSearch(" gro")
        vm.setSearch(" groc ")
        advanceTimeBy(100)
        assertEquals(before, repository.queries.size)
        advanceUntilIdle()
        assertEquals("groc", repository.queries.last().search)

        vm.closeSearch()
        advanceUntilIdle()
        assertEquals("", repository.queries.last().search)
    }

    @Test
    fun sortReachesTheQuery() = runTest(dispatcher) {
        val vm = NotesViewModel(repository, sync)
        subscribed(vm)
        vm.setSort(NoteSort.TITLE)
        advanceUntilIdle()
        assertEquals(NoteSort.TITLE, repository.queries.last().sort)
    }

    @Test
    fun aNewNoteInsideATagStartsTagged() = runTest(dispatcher) {
        val vm = NotesViewModel(repository, sync)
        subscribed(vm)
        var created: String? = null
        vm.select(SidebarItem.Tag("work/shuin", "shuin"))
        vm.newNote { created = it }
        advanceUntilIdle()
        assertEquals("\n#work/shuin", repository.notes.getValue(created!!).body)

        vm.select(SidebarItem.Tag("big idea", "big idea"))
        vm.newNote { created = it }
        advanceUntilIdle()
        assertEquals("\n#big idea#", repository.notes.getValue(created!!).body)
    }

    @Test
    fun aNewNoteFromTrashShowsAllNotes() = runTest(dispatcher) {
        val vm = NotesViewModel(repository, sync)
        subscribed(vm)
        vm.select(SidebarItem.Trash)
        vm.newNote {}
        advanceUntilIdle()
        assertEquals(SidebarItem.All, vm.state.value.selection)
    }

    @Test
    fun tagTreeRowsExpandAndCollapse() = runTest(dispatcher) {
        repository.tags = listOf(
            TagNode("work", "work", 2, listOf(TagNode("shuin", "work/shuin", 1, emptyList()))),
            TagNode("home", "home", 1, emptyList()),
        )
        val vm = NotesViewModel(repository, sync)
        subscribed(vm)
        assertEquals(listOf("work", "home"), vm.state.value.tags.map { it.path })

        vm.toggleTag("work")
        advanceUntilIdle()
        val rows = vm.state.value.tags
        assertEquals(listOf("work", "work/shuin", "home"), rows.map { it.path })
        assertEquals(listOf(0, 1, 0), rows.map { it.depth })

        vm.toggleTag("work")
        advanceUntilIdle()
        assertEquals(listOf("work", "home"), vm.state.value.tags.map { it.path })
    }

    @Test
    fun trashAndRestore() = runTest(dispatcher) {
        repository.add("a")
        val vm = NotesViewModel(repository, sync)
        subscribed(vm)
        vm.trash("a")
        advanceUntilIdle()
        assertEquals(emptyList<String>(), vm.state.value.notes?.map { it.id })
        vm.restore("a")
        advanceUntilIdle()
        assertEquals(listOf("a"), vm.state.value.notes?.map { it.id })
        assertNull(vm.state.value.notes?.firstOrNull { it.trashed })
    }

    @Test
    fun syncNoticesShowOneAtATimeAndShowFindsTheCopies() = runTest(dispatcher) {
        val first = SyncNotice.ConflictedCopies(1, 2)
        val second = SyncNotice.Refused(2, 1, "note too large")
        sync.mutableNotices.value = listOf(first, second)
        val vm = NotesViewModel(repository, sync)
        subscribed(vm)
        vm.select(SidebarItem.Trash)
        advanceUntilIdle()
        assertEquals(first, vm.state.value.notice)

        vm.showConflictedCopies()
        vm.dismiss(first)
        advanceUntilIdle()
        assertEquals(second, vm.state.value.notice)
        assertEquals(SidebarItem.All, vm.state.value.selection)
        assertEquals(true, vm.state.value.searching)
        assertEquals("Conflicted copy", vm.state.value.search)
    }

    @Test
    fun pullToRefreshAsksForASync() = runTest(dispatcher) {
        val vm = NotesViewModel(repository, sync)
        vm.refresh()
        assertEquals(1, sync.syncRequests)
    }
}
