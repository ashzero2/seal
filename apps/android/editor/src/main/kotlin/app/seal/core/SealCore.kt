package app.seal.core

import android.os.SystemClock

// The shared Swift core (core/, built by apps/android/swift/jni.sh). Hand-written JNI for now.
object SealCore {
    val loadMs: Double

    init {
        val t0 = SystemClock.elapsedRealtimeNanos()
        System.loadLibrary("SealJNI")
        loadMs = (SystemClock.elapsedRealtimeNanos() - t0) / 1e6
    }

    external fun title(body: String): String
    external fun preview(body: String): String

    /** Newline-separated tag paths, in order of first appearance. */
    external fun tags(body: String): String

    /** One FenceLine raw value per line (0 none, 1 open, 2 code, 3 close). */
    external fun fenceRoles(text: String): IntArray

    /** LineSyntax, encoded as documented in apps/android/swift/Sources/SealJNI/LineSyntaxCode.swift. */
    external fun lineSyntax(line: String, fence: Int, isTitle: Boolean, revealStart: Int, revealEnd: Int): IntArray

    external fun storeCheck(path: String): String
}
