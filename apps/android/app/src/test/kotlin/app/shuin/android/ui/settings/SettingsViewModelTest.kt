package app.shuin.android.ui.settings

import app.shuin.android.data.FakeNotesRepository
import app.shuin.android.data.NotesExport
import app.shuin.android.data.settings.NoteFont
import app.shuin.android.data.settings.Settings
import app.shuin.android.data.settings.SettingsStore
import app.shuin.android.data.settings.ThemeMode
import app.shuin.android.data.settings.TrashRetention
import app.shuin.android.data.sync.FakeSyncController
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.OutputStream
import java.util.zip.ZipInputStream

private class MemorySettingsStore : SettingsStore {
    private val mutable = MutableStateFlow(Settings())
    override val settings: StateFlow<Settings> = mutable
    override fun update(change: (Settings) -> Settings) = mutable.update(change)
}

@OptIn(ExperimentalCoroutinesApi::class)
class SettingsViewModelTest {
    private val dispatcher = StandardTestDispatcher()
    private val store = MemorySettingsStore()
    private val notes = FakeNotesRepository()

    @Before
    fun setUp() = Dispatchers.setMain(dispatcher)

    @After
    fun tearDown() = Dispatchers.resetMain()

    private fun viewModel() = SettingsViewModel(store, notes, FakeSyncController(), dispatcher)

    @Test
    fun choicesLandInTheStore() = runTest(dispatcher) {
        val vm = viewModel()
        vm.setTheme(ThemeMode.DARK)
        vm.setFont(NoteFont.SERIF)
        vm.setTextSize(99)
        vm.setSyncPaused(true)
        val s = store.settings.value
        assertEquals(ThemeMode.DARK, s.theme)
        assertEquals(NoteFont.SERIF, s.font)
        assertEquals(Settings.TEXT_SIZES.last, s.textSizeSp)
        assertTrue(s.syncPaused)
        vm.restoreEditorDefaults()
        assertEquals(Settings().copy(theme = ThemeMode.DARK, syncPaused = true), store.settings.value)
    }

    @Test
    fun choosingThirtyDaysEmptiesOldTrashNow() = runTest(dispatcher) {
        val vm = viewModel()
        vm.setTrashRetention(TrashRetention.NEVER)
        advanceUntilIdle()
        assertTrue(notes.purges.isEmpty())
        vm.setTrashRetention(TrashRetention.THIRTY_DAYS)
        advanceUntilIdle()
        val cutoff = notes.purges.single()
        val days = (System.currentTimeMillis() - cutoff) / 86_400_000.0
        assertTrue("cutoff is 30 days back: $days", days in 29.9..30.1)
    }

    @Test
    fun exportWritesAFolderOfMarkdown() = runTest(dispatcher) {
        notes.add("a", body = "# Groceries\nmilk", title = "Groceries")
        notes.add("b", body = "gone", title = "Old", trashed = true)
        val vm = viewModel()
        backgroundScope.launch { vm.state.collect {} }
        val out = ByteArrayOutputStream()
        vm.export { out }
        advanceUntilIdle()
        assertEquals(ExportStatus.Done(1), vm.state.value.export)
        ZipInputStream(ByteArrayInputStream(out.toByteArray())).use { zip ->
            val entry = zip.nextEntry!!
            assertEquals("${NotesExport.FOLDER}/Groceries.md", entry.name)
            assertEquals("# Groceries\nmilk", zip.readBytes().toString(Charsets.UTF_8))
            assertEquals(null, zip.nextEntry)
        }
    }

    @Test
    fun aFailedExportSaysSo() = runTest(dispatcher) {
        val vm = viewModel()
        backgroundScope.launch { vm.state.collect {} }
        vm.export { object : OutputStream() { override fun write(b: Int) = throw IOException("disk full") } }
        advanceUntilIdle()
        assertEquals(ExportStatus.Failed, vm.state.value.export)
    }
}
