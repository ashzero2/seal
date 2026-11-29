package app.seal.android.ui.navigation

import androidx.navigation3.runtime.NavKey
import kotlinx.serialization.Serializable

@Serializable
data object NotesDestination : NavKey

/** [isNew]: just created here, so leaving it empty discards it. */
@Serializable
data class EditorDestination(val noteId: String, val isNew: Boolean = false) : NavKey
