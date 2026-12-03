package app.shuin.spike

import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Choreographer
import android.view.FrameMetrics
import android.view.Window
import app.shuin.editor.ShuinEditText
import java.util.Locale

// Types one character per frame at the typing target and logs keystroke and main-thread frame costs.
// It edits the Editable directly, so it measures styling and layout, not the keyboard path.
class Bench(private val activity: Activity, private val editor: ShuinEditText) {
    private val phrase = "the quick brown fox jumps over **lazy** dog #bench/tag "
    private val inserts = ArrayList<Long>()
    private val uiFrames = ArrayList<Long>()
    private var missed = 0
    private val listener = Window.OnFrameMetricsAvailableListener { _, m, _ ->
        // Main-thread share of the frame; the emulator's GPU and swap times say nothing about a phone.
        val ui = m.getMetric(FrameMetrics.INPUT_HANDLING_DURATION) + m.getMetric(FrameMetrics.ANIMATION_DURATION) +
            m.getMetric(FrameMetrics.LAYOUT_MEASURE_DURATION) + m.getMetric(FrameMetrics.DRAW_DURATION)
        uiFrames.add(ui)
        if (ui > m.getMetric(FrameMetrics.DEADLINE)) missed++
    }

    fun run(chars: Int = 400) {
        val text = editor.text.toString()
        val lineEnd = text.indexOf('\n', text.indexOf(SampleNote.TYPING_TARGET))
        editor.requestFocus()
        editor.setSelection(lineEnd)
        editor.stats.reset()
        activity.window.addOnFrameMetricsAvailableListener(listener, Handler(Looper.getMainLooper()))
        var i = 0
        val choreographer = Choreographer.getInstance()
        choreographer.postFrameCallback(object : Choreographer.FrameCallback {
            override fun doFrame(frameTimeNanos: Long) {
                if (i < chars) {
                    val t0 = System.nanoTime()
                    editor.editableText.insert(editor.selectionStart, phrase[i % phrase.length].toString())
                    inserts.add(System.nanoTime() - t0)
                    i++
                    choreographer.postFrameCallback(this)
                } else {
                    activity.window.removeOnFrameMetricsAvailableListener(listener)
                    report(chars)
                    fenceToggle()
                }
            }
        })
    }

    private fun pct(xs: List<Long>, p: Double): Double {
        if (xs.isEmpty()) return 0.0
        val s = xs.sorted()
        return s[((s.size - 1) * p).toInt()] / 1e6
    }

    private fun report(chars: Int) {
        val s = editor.stats
        Log.i(
            TAG,
            String.format(
                Locale.US,
                "BENCH typed=%d | keystroke p50=%.2f p95=%.2f max=%.2f ms (restyle p50=%.2f p95=%.2f) | " +
                    "ui-thread frame p50=%.2f p95=%.2f max=%.2f ms, over deadline %d/%d | load=%.0f ms",
                chars, pct(inserts, 0.5), pct(inserts, 0.95), pct(inserts, 1.0), s.percentile(0.5), s.percentile(0.95),
                pct(uiFrames, 0.5), pct(uiFrames, 0.95), pct(uiFrames, 1.0), missed, uiFrames.size, s.loadMs,
            ),
        )
    }

    // Worst case: an opening fence near the top restyles every line below it.
    private fun fenceToggle() {
        val e = editor.editableText
        val at = e.indexOf("## Comments")
        fun timed(edit: () -> Unit): Double {
            val t0 = System.nanoTime()
            edit()
            return (System.nanoTime() - t0) / 1e6
        }
        val open = timed { e.insert(at, "```\n") }
        val lines = editor.stats.lastLines
        val close = timed { e.delete(at, at + 4) }
        Log.i(TAG, String.format(Locale.US, "BENCH fence open=%.1f ms (%d lines restyled) close=%.1f ms", open, lines, close))
    }

    companion object {
        const val TAG = "ShuinSpike"
    }
}
