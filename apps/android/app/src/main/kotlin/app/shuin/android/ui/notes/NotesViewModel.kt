package app.shuin.android.ui.notes

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import app.shuin.android.data.NoteQuery
import app.shuin.android.data.NotesRepository
import app.shuin.android.data.SidebarData
import app.shuin.android.data.sync.SyncController
import app.shuin.android.data.sync.SyncNotice
import app.shuin.android.data.sync.SyncState
import app.shuin.core.NoteRow
import app.shuin.core.NoteSort
import app.shuin.core.SidebarCounts
import app.shuin.core.TagNode
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class NotesUiState(
    val selection: SidebarItem = SidebarItem.All,
    val searching: Boolean = false,
    val search: String = "",
    /** Bumped when the view model sets the search text itself, so the field reloads it. */
    val searchRevision: Int = 0,
    val sort: NoteSort = NoteSort.UPDATED,
    /** Null until the first query returns, so the list doesn't flash its empty state. */
    val notes: List<NoteRow>? = null,
    val counts: SidebarCounts? = null,
    val tags: List<TagRow> = emptyList(),
    val sync: SyncState = SyncState(),
    val notice: SyncNotice? = null,
)

@OptIn(ExperimentalCoroutinesApi::class, FlowPreview::class)
class NotesViewModel(private val repository: NotesRepository, private val sync: SyncController) : ViewModel() {
    private val selection = MutableStateFlow<SidebarItem>(SidebarItem.All)
    private val searching = MutableStateFlow(false)
    private val search = MutableStateFlow("")
    private val searchRevision = MutableStateFlow(0)
    private val sort = MutableStateFlow(NoteSort.UPDATED)
    private val expanded = MutableStateFlow(emptySet<String>())

    private val query = combine(selection, search.debounce { if (it.isEmpty()) 0 else SEARCH_DEBOUNCE_MS }, sort) {
            item, text, order ->
        NoteQuery(item.filter, text.trim(), order)
    }

    private val notes = combine(query, repository.changes) { q, _ -> q }.mapLatest { repository.notes(it) }

    private val sidebar = repository.changes.mapLatest { repository.sidebar() }

    private val filters = combine(selection, searching, search, sort, searchRevision) { item, isSearching, text, order, revision ->
        NotesUiState(selection = item, searching = isSearching, search = text, searchRevision = revision, sort = order)
    }

    val state: StateFlow<NotesUiState> =
        combine(filters, notes, sidebar, expanded, combine(sync.state, sync.notices, ::Pair)) { base, list, data, open, status ->
            base.copy(
                notes = list, counts = data.counts, tags = flatten(data, open),
                sync = status.first, notice = status.second.firstOrNull(),
            )
        }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(STOP_TIMEOUT_MS), NotesUiState(sync = sync.state.value))

    fun refresh() = sync.syncNow()

    fun dismiss(notice: SyncNotice) = sync.dismiss(notice)

    fun showConflictedCopies() {
        select(SidebarItem.All)
        searching.value = true
        search.value = CONFLICTED_COPY_TITLE
        searchRevision.update { it + 1 }
    }

    fun select(item: SidebarItem) {
        selection.value = item
        closeSearch()
    }

    fun openSearch() {
        searching.value = true
    }

    fun setSearch(text: String) {
        search.value = text
    }

    fun closeSearch() {
        searching.value = false
        search.value = ""
    }

    fun setSort(order: NoteSort) {
        sort.value = order
    }

    fun toggleTag(path: String) = expanded.update { if (path in it) it - path else it + path }

    /** Inside a tag a new note starts tagged; views that can't show an empty note fall back to all notes. */
    fun newNote(onCreated: (String) -> Unit) {
        val current = selection.value
        val body = if (current is SidebarItem.Tag) "\n#${tagLiteral(current.path)}" else ""
        if (current !is SidebarItem.Tag && current != SidebarItem.All && current != SidebarItem.Today) {
            select(SidebarItem.All)
        }
        closeSearch()
        viewModelScope.launch { onCreated(repository.create(body).id) }
    }

    fun setPinned(id: String, pinned: Boolean) = launch { repository.setPinned(id, pinned) }
    fun trash(id: String) = launch { repository.trash(id) }
    fun restore(id: String) = launch { repository.restore(id) }
    fun deleteForever(id: String) = launch { repository.deleteForever(id) }
    fun emptyTrash() = launch { repository.emptyTrash() }

    private fun launch(block: suspend () -> Unit) {
        viewModelScope.launch { block() }
    }

    private fun flatten(data: SidebarData, open: Set<String>): List<TagRow> {
        val rows = ArrayList<TagRow>()
        fun walk(nodes: List<TagNode>, depth: Int) {
            for (node in nodes) {
                val isOpen = node.path in open
                rows += TagRow(node.path, node.name, depth, node.count, node.children.isNotEmpty(), isOpen)
                if (isOpen) walk(node.children, depth + 1)
            }
        }
        walk(data.tags, 0)
        return rows
    }

    companion object {
        private const val SEARCH_DEBOUNCE_MS = 150L
        // The shared store writes this title in English (ShuinStore conflictedCopy), so it isn't localized.
        private const val CONFLICTED_COPY_TITLE = "Conflicted copy"
        private const val STOP_TIMEOUT_MS = 5_000L

        /** A path with spaces needs Bear's closing `#` to stay one tag. */
        fun tagLiteral(path: String) = if (' ' in path) "$path#" else path
    }
}
