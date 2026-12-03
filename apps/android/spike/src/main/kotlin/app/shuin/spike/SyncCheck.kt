package app.shuin.spike

import android.util.Log
import app.shuin.core.EditOutcome
import app.shuin.core.ShuinStore
import app.shuin.core.ShuinSync
import app.shuin.core.SyncException
import java.io.File
import java.util.UUID

// Sync through the facade against a real shuind (adb reverse). Run with: --es server http://127.0.0.1:<port>
object SyncCheck {
    private var total = 0
    private var failures = 0

    private fun expect(ok: Boolean, what: String) {
        total++
        if (!ok) {
            failures++
            Log.e(Bench.TAG, "SYNC FAIL: $what")
        }
    }

    private fun fresh(dir: File, name: String): ShuinStore {
        val db = File(dir, "$name.db")
        listOf("", "-wal", "-shm").forEach { File(db.path + it).delete() }
        return ShuinStore(db.path)
    }

    private fun code(block: () -> Unit): String? =
        (runCatching(block).exceptionOrNull() as? SyncException)?.code

    fun run(dir: File, server: String): String {
        total = 0
        failures = 0
        val t0 = System.nanoTime()
        val alice = "alice-" + UUID.randomUUID().toString().take(8)
        val pass = "correct horse battery"
        try {
            val first = ShuinSync.signIn(server, alice, pass, "phone", register = true)
            val second = ShuinSync.signIn(server, alice, pass, "tablet")
            fresh(dir, "sync-a").use { a ->
                fresh(dir, "sync-b").use { b ->
                    fun syncA() = ShuinSync.sync(a, server, first.token, first.userId)
                    fun syncB() = ShuinSync.sync(b, server, second.token, second.userId)

                    val note = a.create("# Trip 🦭\n#travel/japan pack light, then rest")
                    expect(syncA().pushed == 1, "A pushes its note")
                    expect(syncB().inserted == 1, "B pulls it")
                    expect(b.note(note.id)?.title == "Trip 🦭", "B derived the title")
                    expect(b.tagTree().map { it.path } == listOf("travel"), "B derived the tags")

                    val base = a.note(note.id)!!.body!!
                    a.commitEdit(note.id, base, base.replace("pack light", "pack heavy"))
                    b.commitEdit(note.id, base, base.replace("then rest", "then relax"))
                    syncA(); syncB(); syncA()
                    val merged = "# Trip 🦭\n#travel/japan pack heavy, then relax"
                    expect(a.note(note.id)?.body == merged && b.note(note.id)?.body == merged, "edits merge on both")

                    b.trash(note.id)
                    syncB()
                    val now = a.note(note.id)!!.body!!
                    expect(a.commitEdit(note.id, now, "$now\nmore") == EditOutcome.Saved, "edit on A")
                    syncA(); syncB()
                    expect(a.note(note.id)?.trashed == true && b.note(note.id)?.trashed == true, "trash survives the edit")
                    expect(b.note(note.id)?.body == "$now\nmore", "and the edit arrives")

                    val bob = ShuinSync.signIn(server, "bob-" + UUID.randomUUID().toString().take(8), pass, "phone", register = true)
                    expect(a.needsAccountChoice(server, bob.userId), "another account asks first")
                    expect(!a.needsAccountChoice(server, first.userId), "the same account does not")
                    expect(code { ShuinSync.sync(a, server, bob.token, bob.userId) } == "account_changed", "engine refuses a mixed library")
                    a.switchAccount(server, bob.userId, "bob", keepNotes = true)
                    expect(ShuinSync.sync(a, server, bob.token, bob.userId).pushed == 1, "upload after the user's choice")
                    expect(a.identity().accountName == "bob", "bound to bob")
                }
            }
            val wrong = code { ShuinSync.signIn(server, alice, "wrong password!!", "phone") }
            expect(wrong == "unauthorized" || wrong == "server", "wrong password is reported ($wrong)")
            expect(code { ShuinSync.signIn("http://127.0.0.1:9", alice, pass, "phone") } == "network", "unreachable server")
            // Native libcurl does its own TLS: a public HTTPS host must verify, answering with an HTTP error.
            val tls = runCatching { ShuinSync.signIn("https://example.com", alice, pass, "phone") }.exceptionOrNull()
            expect(tls is SyncException && tls.code != "network", "HTTPS certificates verify: $tls")
            val untrusted = runCatching { ShuinSync.signIn("https://self-signed.badssl.com", alice, pass, "phone") }
                .exceptionOrNull()
            expect(untrusted is SyncException && untrusted.code == "network", "a self-signed certificate is refused: $untrusted")
        } catch (e: Exception) {
            expect(false, "threw $e")
        }
        val ms = (System.nanoTime() - t0) / 1e6
        return "SYNC ${total - failures}/$total passed in %.0f ms".format(ms)
    }
}
