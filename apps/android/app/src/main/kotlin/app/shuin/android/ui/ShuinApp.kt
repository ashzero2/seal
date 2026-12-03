package app.shuin.android.ui

import androidx.activity.compose.LocalActivity
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.navigation3.rememberViewModelStoreNavEntryDecorator
import androidx.navigation3.runtime.entryProvider
import androidx.navigation3.runtime.rememberNavBackStack
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigation3.ui.NavDisplay
import app.shuin.android.AppContainer
import app.shuin.android.ui.account.AccountRoute
import app.shuin.android.ui.account.AccountViewModel
import app.shuin.android.ui.editor.EditorRoute
import app.shuin.android.ui.editor.EditorViewModel
import app.shuin.android.ui.navigation.AccountDestination
import app.shuin.android.ui.navigation.EditorDestination
import app.shuin.android.ui.navigation.NotesDestination
import app.shuin.android.ui.navigation.SettingsDestination
import app.shuin.android.ui.settings.SettingsRoute
import app.shuin.android.ui.settings.SettingsViewModel
import app.shuin.android.ui.navigation.pop
import app.shuin.android.ui.notes.NotesRoute
import app.shuin.android.ui.notes.NotesViewModel

@Composable
fun ShuinApp(container: AppContainer) {
    val backStack = rememberNavBackStack(NotesDestination)
    val settings by container.settings.settings.collectAsStateWithLifecycle()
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
                    viewModel = viewModel { NotesViewModel(container.notes, container.sync) },
                    onOpenNote = { id, isNew -> backStack.add(EditorDestination(id, isNew)) },
                    onOpenAccount = { backStack.add(AccountDestination) },
                    onOpenSettings = { backStack.add(SettingsDestination) },
                )
            }
            entry<SettingsDestination> {
                SettingsRoute(
                    viewModel = viewModel { SettingsViewModel(container.settings, container.notes, container.sync) },
                    onClose = { backStack.pop() },
                    onOpenAccount = { backStack.add(AccountDestination) },
                )
            }
            entry<AccountDestination> {
                AccountRoute(
                    viewModel = viewModel { AccountViewModel(container.syncService, container.sync) },
                    onClose = { backStack.pop() },
                )
            }
            entry<EditorDestination> { key ->
                EditorRoute(
                    viewModel = viewModel { EditorViewModel(key.noteId, key.isNew, container.notes, container.appScope) },
                    settings = settings,
                    focusOnOpen = key.isNew,
                    onClose = { backStack.pop() },
                )
            }
        },
    )
}
