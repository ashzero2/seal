package app.seal.android.ui

import androidx.activity.compose.LocalActivity
import androidx.compose.runtime.Composable
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.navigation3.rememberViewModelStoreNavEntryDecorator
import androidx.navigation3.runtime.entryProvider
import androidx.navigation3.runtime.rememberNavBackStack
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigation3.ui.NavDisplay
import app.seal.android.AppContainer
import app.seal.android.ui.editor.EditorRoute
import app.seal.android.ui.editor.EditorViewModel
import app.seal.android.ui.navigation.EditorDestination
import app.seal.android.ui.navigation.NotesDestination
import app.seal.android.ui.navigation.pop
import app.seal.android.ui.notes.NotesRoute
import app.seal.android.ui.notes.NotesViewModel

@Composable
fun SealApp(container: AppContainer) {
    val backStack = rememberNavBackStack(NotesDestination)
    val activity = LocalActivity.current
    NavDisplay(
        backStack = backStack,
        onBack = { if (!backStack.pop()) activity?.finish() },
        entryDecorators = listOf(
            rememberSaveableStateHolderNavEntryDecorator(),
            rememberViewModelStoreNavEntryDecorator(),
        ),
        entryProvider = entryProvider {
            entry<NotesDestination> {
                NotesRoute(
                    viewModel = viewModel { NotesViewModel(container.notes) },
                    onOpenNote = { id, isNew -> backStack.add(EditorDestination(id, isNew)) },
                )
            }
            entry<EditorDestination> { key ->
                EditorRoute(
                    viewModel = viewModel { EditorViewModel(key.noteId, key.isNew, container.notes, container.appScope) },
                    focusOnOpen = key.isNew,
                    onClose = { backStack.pop() },
                )
            }
        },
    )
}
