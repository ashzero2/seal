package app.shuin.core

import android.os.SystemClock

// The shared Swift core (core/, built by apps/android/swift/jni.sh) through its hand-written JNI
// facade (ADR-004). Prefer the typed wrappers, e.g. ShuinStore, over these raw calls.
object ShuinCore {
    val loadMs: Double

    init {
        val t0 = SystemClock.elapsedRealtimeNanos()
        System.loadLibrary("ShuinJNI")
        loadMs = (SystemClock.elapsedRealtimeNanos() - t0) / 1e6
    }

    external fun title(body: String): String
    external fun preview(body: String): String

    /** Newline-separated tag paths, in order of first appearance. */
    external fun tags(body: String): String

    /** One FenceLine raw value per line (0 none, 1 open, 2 code, 3 close). */
    external fun fenceRoles(text: String): IntArray

    /** LineSyntax, encoded as documented in apps/android/swift/Sources/ShuinJNI/LineSyntaxCode.swift. */
    external fun lineSyntax(line: String, fence: Int, isTitle: Boolean, revealStart: Int, revealEnd: Int): IntArray

    /** A formatting command's edit, encoded as documented in FormatBridge.swift; null when it does nothing. */
    external fun format(text: String, command: Int, level: Int, selectionStart: Int, selectionLength: Int): String?

    external fun storeCheck(path: String): String

    // Store facade (StoreBridge.swift); errors arrive as IllegalStateException. Public because Kotlin
    // mangles `internal` JVM names, which JNI could not find.
    external fun storeOpen(path: String): Long
    external fun storeClose(handle: Long)
    external fun storeNotes(handle: Long, filter: Int, tag: String, search: String, sort: Int, limit: Int): String
    external fun storeNote(handle: Long, id: String): String
    external fun storeCreate(handle: Long, body: String): String
    external fun storeCommitEdit(handle: Long, id: String, base: String, text: String): String
    external fun storeChange(handle: Long, id: String, change: Int)
    external fun storeEmptyTrash(handle: Long)
    external fun storePurgeTrash(handle: Long, beforeMillis: Long): Int
    external fun storeExport(handle: Long): String
    external fun storeTagTree(handle: Long): String
    external fun storeCounts(handle: Long): String
    external fun storePendingCount(handle: Long): Int
    external fun storeIdentity(handle: Long): String
    external fun storeNeedsAccountChoice(handle: Long, server: String, account: String): Boolean
    external fun storeBind(handle: Long, server: String, account: String, name: String)
    external fun storeSwitchAccount(handle: Long, server: String, account: String, name: String, keepNotes: Boolean)

    // Sync facade (SyncBridge.swift); blocks, errors arrive as SyncException.
    external fun syncSignIn(server: String, username: String, password: String, device: String, register: Boolean): String
    external fun syncSignOut(server: String, token: String)
    external fun syncRun(handle: Long, server: String, token: String, account: String): String
}
