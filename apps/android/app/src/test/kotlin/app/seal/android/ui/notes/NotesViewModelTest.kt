package app.seal.android.ui.notes

import app.seal.android.data.FakeNotesRepository
import app.seal.core.NoteFilter
import app.seal.core.NoteSort
import app.seal.core.TagNode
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
        val vm = NotesViewModel(repository)
        subscribed(vm)
        assertEquals(setOf("a", "b"), vm.state.value.notes?.map { it.id }?.toSet())

        vm.select(SidebarItem.Trash)
        advanceUntilIdle()
        assertEquals(listOf("c"), vm.state.value.notes?.map { it.id })
        assertEquals(NoteFilter.Trash, repository.queries.last().filter)
    }

    @Test
    fun theListUpdatesWhenTheLibraryChanges() = runTest(dispatcher) {
        val vm = NotesViewModel(repository)
        subscribed(vm)
        assertEquals(emptyList<String>(), vm.state.value.notes?.map { it.id })
        repository.add("later")
        advanceUntilIdle()
        assertEquals(listOf("later"), vm.state.value.notes?.map { it.id })
    }

    @Test
    fun searchIsDebouncedAndTrimmed() = runTest(dispatcher) {
        val vm = NotesViewModel(repository)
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
        val vm = NotesViewModel(repository)
        subscribed(vm)
        vm.setSort(NoteSort.TITLE)
        advanceUntilIdle()
        assertEquals(NoteSort.TITLE, repository.queries.last().sort)
    }

    @Test
    fun aNewNoteInsideATagStartsTagged() = runTest(dispatcher) {
        val vm = NotesViewModel(repository)
        subscribed(vm)
        var created: String? = null
        vm.select(SidebarItem.Tag("work/seal", "seal"))
        vm.newNote { created = it }
        advanceUntilIdle()
        assertEquals("\n#work/seal", repository.notes.getValue(created!!).body)

        vm.select(SidebarItem.Tag("big idea", "big idea"))
        vm.newNote { created = it }
        advanceUntilIdle()
        assertEquals("\n#big idea#", repository.notes.getValue(created!!).body)
    }

    @Test
    fun aNewNoteFromTrashShowsAllNotes() = runTest(dispatcher) {
        val vm = NotesViewModel(repository)
        subscribed(vm)
        vm.select(SidebarItem.Trash)
        vm.newNote {}
        advanceUntilIdle()
        assertEquals(SidebarItem.All, vm.state.value.selection)
    }

    @Test
    fun tagTreeRowsExpandAndCollapse() = runTest(dispatcher) {
        repository.tags = listOf(
            TagNode("work", "work", 2, listOf(TagNode("seal", "work/seal", 1, emptyList()))),
            TagNode("home", "home", 1, emptyList()),
        )
        val vm = NotesViewModel(repository)
        subscribed(vm)
        assertEquals(listOf("work", "home"), vm.state.value.tags.map { it.path })

        vm.toggleTag("work")
        advanceUntilIdle()
        val rows = vm.state.value.tags
        assertEquals(listOf("work", "work/seal", "home"), rows.map { it.path })
        assertEquals(listOf(0, 1, 0), rows.map { it.depth })

        vm.toggleTag("work")
        advanceUntilIdle()
        assertEquals(listOf("work", "home"), vm.state.value.tags.map { it.path })
    }

    @Test
    fun trashAndRestore() = runTest(dispatcher) {
        repository.add("a")
        val vm = NotesViewModel(repository)
        subscribed(vm)
        vm.trash("a")
        advanceUntilIdle()
        assertEquals(emptyList<String>(), vm.state.value.notes?.map { it.id })
        vm.restore("a")
        advanceUntilIdle()
        assertEquals(listOf("a"), vm.state.value.notes?.map { it.id })
        assertNull(vm.state.value.notes?.firstOrNull { it.trashed })
    }
}
