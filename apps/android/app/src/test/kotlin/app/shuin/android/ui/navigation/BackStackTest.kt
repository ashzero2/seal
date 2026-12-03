package app.shuin.android.ui.navigation

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BackStackTest {
    @Test
    fun popsAScreenAboveTheRoot() {
        val stack = mutableListOf("notes", "editor")
        assertTrue(stack.pop())
        assertEquals(listOf("notes"), stack)
    }

    @Test
    fun neverEmptiesTheStackAtTheRoot() {
        val stack = mutableListOf("notes")
        assertFalse(stack.pop())
        assertEquals(listOf("notes"), stack)
    }
}
