package app.shuin.android.ui.navigation

import androidx.navigation3.runtime.NavKey
import kotlinx.serialization.Serializable

@Serializable
data object NotesDestination : NavKey

@Serializable
data object AccountDestination : NavKey

@Serializable
data object SettingsDestination : NavKey

/** [isNew]: just created here, so leaving it empty discards it. */
@Serializable
data class EditorDestination(val noteId: String, val isNew: Boolean = false) : NavKey
