package app.shuin.editor

import java.util.Locale
import kotlin.math.min
import kotlin.math.roundToInt

class RestyleStats {
    private val samples = LongArray(1024)
    private var count = 0
    var lastLines = 0
        private set
    var lastChanged = 0
        private set
    var loadMs = 0.0
    var maxMs = 0.0
        private set

    fun record(nanos: Long, lines: Int, changed: Int) {
        samples[count % samples.size] = nanos
        count++
        lastLines = lines
        lastChanged = changed
        maxMs = maxOf(maxMs, nanos / 1e6)
    }

    fun reset() {
        count = 0
        maxMs = 0.0
    }

    fun percentile(p: Double): Double {
        val n = min(count, samples.size)
        if (n == 0) return 0.0
        val sorted = samples.copyOf(n).sorted()
        return sorted[((n - 1) * p).roundToInt()] / 1e6
    }

    val samplesCount get() = count

    fun summary(): String = String.format(
        Locale.US, "restyle p50 %.2f · p95 %.2f · max %.2f ms · lines %d · Δspans %d · load %.0f ms",
        percentile(0.5), percentile(0.95), maxMs, lastLines, lastChanged, loadMs,
    )
}
