package app.shuin.android.ui.notes

import app.shuin.core.NoteFilter

/** A place in the sidebar; each shows one filtered list of notes. */
sealed interface SidebarItem {
    val filter: NoteFilter

    data object All : SidebarItem { override val filter = NoteFilter.All }
    data object Untagged : SidebarItem { override val filter = NoteFilter.Untagged }
    data object Todo : SidebarItem { override val filter = NoteFilter.Todo }
    data object Today : SidebarItem { override val filter = NoteFilter.Today }
    data object Pinned : SidebarItem { override val filter = NoteFilter.Pinned }
    data object Trash : SidebarItem { override val filter = NoteFilter.Trash }

    data class Tag(val path: String, val name: String) : SidebarItem {
        override val filter = NoteFilter.Tag(path)
    }

    companion object {
        val smart = listOf(All, Untagged, Todo, Today, Pinned, Trash)
    }
}

/** One visible row of the tag tree, flattened for a lazy list. */
data class TagRow(
    val path: String,
    val name: String,
    val depth: Int,
    val count: Int,
    val hasChildren: Boolean,
    val expanded: Boolean,
)
