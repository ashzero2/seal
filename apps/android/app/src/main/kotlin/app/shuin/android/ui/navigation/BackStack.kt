package app.shuin.android.ui.navigation

/** Pops the top screen. At the root it does nothing and returns false: back then belongs to the system. */
fun <T> MutableList<T>.pop(): Boolean {
    if (size <= 1) return false
    removeAt(lastIndex)
    return true
}
