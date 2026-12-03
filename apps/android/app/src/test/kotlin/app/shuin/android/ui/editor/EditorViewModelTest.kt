package app.shuin.android.ui.editor

import app.shuin.android.data.FakeNotesRepository
import app.shuin.core.EditOutcome
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class EditorViewModelTest {
    private val dispatcher = StandardTestDispatcher()
    private val repository = FakeNotesRepository()

    @Before
    fun setUp() = Dispatchers.setMain(dispatcher)

    @After
    fun tearDown() = Dispatchers.resetMain()

    // The test scope stands in for the app scope: advanceUntilIdle() skips work in backgroundScope.
    private fun TestScope.editor(id: String, isNew: Boolean = false) =
        EditorViewModel(id, isNew, repository, this).also { advanceUntilIdle() }

    @Test
    fun loadsTheNote() = runTest(dispatcher) {
        repository.add("n", body = "# Plan", pinned = true)
        val vm = editor("n")
        assertEquals("# Plan", vm.state.value.initialText)
        assertTrue(vm.state.value.pinned)
    }

    @Test
    fun aMissingNoteIsReported() = runTest(dispatcher) {
        val vm = editor("gone")
        assertTrue(vm.state.value.missing)
    }

    @Test
    fun typingSavesOnceItPausesAgainstTheStoredText() = runTest(dispatcher) {
        repository.add("n", body = "a")
        val vm = editor("n")
        vm.textChanged("ab")
        vm.textChanged("abc")
        advanceTimeBy(300)
        assertTrue(repository.commits.isEmpty())
        advanceUntilIdle()
        assertEquals(listOf(Triple("n", "a", "abc")), repository.commits)

        vm.textChanged("abcd")
        advanceUntilIdle()
        assertEquals(Triple("n", "abc", "abcd"), repository.commits.last())
    }

    @Test
    fun aMergeIsAdoptedAndBecomesTheNextBase() = runTest(dispatcher) {
        repository.add("n", body = "one two")
        val vm = editor("n")
        repository.nextOutcome = EditOutcome.Merged("ONE two three")
        vm.textChanged("one two three")
        advanceUntilIdle()
        assertEquals("ONE two three", vm.state.value.adopt)
        vm.adopted()
        assertNull(vm.state.value.adopt)

        vm.textChanged("ONE two three!")
        advanceUntilIdle()
        assertEquals("ONE two three", repository.commits.last().second)
    }

    @Test
    fun aConflictKeepsTheStoredTextAndSaysSo() = runTest(dispatcher) {
        repository.add("n", body = "ship friday")
        val vm = editor("n")
        repository.nextOutcome = EditOutcome.Conflicted("ship tuesday", "copy")
        vm.textChanged("ship monday")
        advanceUntilIdle()
        assertEquals("ship tuesday", vm.state.value.adopt)
        assertTrue(vm.state.value.conflictSaved)
        vm.conflictNoticeShown()
        assertFalse(vm.state.value.conflictSaved)
    }

    @Test
    fun typingDuringASaveNeverMakesAFalseConflict() = runTest(dispatcher) {
        repository.add("n", body = "a")
        val vm = editor("n")
        repository.commitReturnDelayMs = 100
        vm.textChanged("ab")
        advanceTimeBy(450)
        vm.textChanged("abc")
        advanceUntilIdle()
        assertEquals(listOf(Triple("n", "a", "ab"), Triple("n", "ab", "abc")), repository.commits)
        assertFalse(vm.state.value.conflictSaved)
    }

    @Test
    fun typingDuringAMergeKeepsTheNewerKeystrokes() = runTest(dispatcher) {
        repository.add("n", body = "a")
        val vm = editor("n")
        val gate = CompletableDeferred<Unit>()
        repository.commitGate = gate
        repository.nextOutcome = EditOutcome.Merged("a remote")
        vm.textChanged("a local")
        advanceTimeBy(450)
        vm.textChanged("a local more")
        gate.complete(Unit)
        advanceUntilIdle()

        assertNull(vm.state.value.adopt)  // the newer text stays on screen
        assertEquals(Triple("n", "a remote", "a local more"), repository.commits.last())
    }

    @Test
    fun aSyncConflictOnTheOpenNoteSaysWhereTheTextWent() = runTest(dispatcher) {
        repository.add("n", body = "ship friday")
        val vm = editor("n")
        repository.conflictedNotes.emit("other")
        advanceUntilIdle()
        assertFalse(vm.state.value.conflictSaved)

        repository.add("n", body = "ship tuesday")
        repository.conflictedNotes.emit("n")
        advanceUntilIdle()
        assertEquals("ship tuesday", vm.state.value.adopt)
        assertTrue(vm.state.value.conflictSaved)
    }

    @Test
    fun anUntouchedNewNoteIsDiscardedButAWrittenOneStays() = runTest(dispatcher) {
        repository.add("blank", body = "\n#work")
        editor("blank", isNew = true).finish()
        advanceUntilIdle()
        assertNull(repository.notes["blank"])

        repository.add("written", body = "")
        val vm = editor("written", isNew = true)
        vm.textChanged("Hello")
        vm.finish()
        advanceUntilIdle()
        assertEquals("Hello", repository.notes["written"]?.body)
    }

    @Test
    fun anExistingNoteIsNeverDiscarded() = runTest(dispatcher) {
        repository.add("old", body = "")
        editor("old").finish()
        advanceUntilIdle()
        assertEquals("", repository.notes["old"]?.body)
    }

    @Test
    fun trashingSavesFirstThenCloses() = runTest(dispatcher) {
        repository.add("n", body = "a")
        val vm = editor("n")
        vm.textChanged("a and more")
        vm.trash()
        advanceUntilIdle()
        assertEquals("a and more", repository.notes.getValue("n").body)
        assertTrue(repository.notes.getValue("n").trashed)
        assertTrue(vm.state.value.closed)
    }
}
