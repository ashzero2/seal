package app.shuin.spike

import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import app.shuin.core.ShuinCore
import app.shuin.editor.ShuinEditText
import kotlinx.coroutines.delay

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        val bench = intent.getBooleanExtra("bench", false)
        setContent { SpikeScreen(this, bench) }
        val server = intent.getStringExtra("server")
        Thread {
            coreCheck()
            if (server != null) Log.i(Bench.TAG, SyncCheck.run(filesDir, server))
        }.start()
    }

    // Spike 1: the Swift core loads in-process, agrees on text rules, and runs a file-backed store.
    private fun coreCheck() {
        val note = SampleNote.make()
        val loadMs = ShuinCore.loadMs
        val title = ShuinCore.title(note)
        val tags = ShuinCore.tags(note).split("\n")
        val t0 = System.nanoTime()
        repeat(100) { ShuinCore.tags(note) }
        val tagsMs = (System.nanoTime() - t0) / 1e6 / 100
        val emoji = ShuinCore.title("# Shuin 🦭 notes\nbody")
        Log.i(Bench.TAG, "CORE load=%.1f ms title=%s tags=%d (%s…) tags(37k chars)=%.2f ms emoji=%s".format(
            loadMs, title, tags.size, tags.take(3).joinToString(), tagsMs, emoji))
        val db = java.io.File(filesDir, "spike.db")
        listOf("", "-wal", "-shm").forEach { java.io.File(db.path + it).delete() }
        Log.i(Bench.TAG, "CORE " + ShuinCore.storeCheck(db.path))
        Log.i(Bench.TAG, FacadeCheck.run(filesDir))
    }
}

@Composable
private fun SpikeScreen(activity: ComponentActivity, bench: Boolean) {
    val dark = isSystemInDarkTheme()
    val background = if (dark) Color(0xFF1E1E1E) else Color.White
    val faint = if (dark) Color(0x80FFFFFF) else Color(0x80000000)
    val chipFill = if (dark) Color(0x2BFFFFFF) else Color(0x1A000000)
    val chipText = if (dark) Color(0xFFE6E6E6) else Color(0xFF1D1D1F)

    var editor by remember { mutableStateOf<ShuinEditText?>(null) }
    var hud by remember { mutableStateOf("") }
    var suggestions by remember { mutableStateOf(emptyList<String>()) }

    LaunchedEffect(editor) {
        while (true) {
            delay(500)
            editor?.let { hud = it.stats.summary() }
        }
    }

    Column(Modifier.fillMaxSize().background(background).systemBarsPadding().imePadding()) {
        BasicText(hud, Modifier.padding(horizontal = 20.dp, vertical = 4.dp), style = TextStyle(faint, 11.sp))
        AndroidView(
            factory = { ctx ->
                ShuinEditText(ctx).also { e ->
                    e.setMarkdown(SampleNote.make())
                    Log.i(Bench.TAG, "LOAD ${e.text.length} chars in ${"%.1f".format(e.stats.loadMs)} ms")
                    e.onTagQuery = { q -> suggestions = if (q == null) emptyList() else e.suggestTags(q) }
                    editor = e
                    if (bench) e.postDelayed({ Bench(activity, e).run() }, 1500)
                }
            },
            modifier = Modifier.weight(1f).fillMaxWidth(),
        )
        if (suggestions.isNotEmpty()) {
            Row(
                Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                for (tag in suggestions) {
                    BasicText(
                        "#$tag",
                        Modifier.clip(RoundedCornerShape(8.dp)).background(chipFill)
                            .clickable { editor?.completeTag(tag) }
                            .padding(horizontal = 12.dp, vertical = 8.dp),
                        style = TextStyle(chipText, 15.sp),
                    )
                }
            }
        }
    }
}
