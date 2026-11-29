package app.seal.spike

import android.os.SystemClock

// The shared Swift core (apps/android/swift, SealJNI). Spike 1: hand-written JNI, generated later.
object SealCore {
    val loadMs: Double

    init {
        val t0 = SystemClock.elapsedRealtimeNanos()
        System.loadLibrary("SealJNI")
        loadMs = (SystemClock.elapsedRealtimeNanos() - t0) / 1e6
    }

    external fun title(body: String): String
    external fun preview(body: String): String
    external fun tags(body: String): String
    external fun storeCheck(path: String): String
}
