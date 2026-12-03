package app.shuin.core

import org.json.JSONObject

/** Thrown by sync calls; [code] is unauthorized, network, server, invalid, account_changed or other. */
class SyncException(message: String) : Exception(message) {
    val code: String = message.substringBefore(':')
    /** For [code] "server": the server's error code, e.g. "username_taken" or "rate_limited". */
    val serverCode: String? = if (code == "server") message.removePrefix("server:").substringBefore(':') else null
    val detail: String = message.substringAfter(": ", message)
}

data class Session(val token: String, val userId: String, val deviceId: String)

data class SyncSummary(
    val pushed: Int,
    val inserted: Int,
    val replaced: Int,
    val merged: Int,
    val removed: Int,
    val conflictsResolved: Int,
    /** Notes created to keep text that could not be merged. */
    val conflictedCopies: List<String>,
    /** The notes whose text from this device moved to those copies. */
    val conflictedNotes: List<String>,
    /** Notes the server refused (e.g. too large); they stay queued. */
    val rejected: List<Rejection>,
    /** Push rounds ran out with notes still queued; the next cycle carries on. */
    val incomplete: Boolean = false,
) {
    data class Rejection(val noteId: String, val code: String, val message: String)
    val needsAttention get() = incomplete || conflictedCopies.isNotEmpty() || rejected.isNotEmpty()
}

data class SyncIdentity(val server: String?, val account: String?, val accountName: String?)

// Sync with a Shuin server. Every call blocks while the request runs: call from a background thread.
object ShuinSync {
    fun signIn(server: String, username: String, password: String, device: String, register: Boolean = false): Session {
        val o = JSONObject(ShuinCore.syncSignIn(server, username, password, device, register))
        return Session(o.getString("token"), o.getString("userId"), o.getString("deviceId"))
    }

    fun signOut(server: String, token: String) = ShuinCore.syncSignOut(server, token)

    /** One pull-then-push cycle; throws [SyncException] "account_changed" for a library bound elsewhere. */
    fun sync(store: ShuinStore, server: String, token: String, account: String): SyncSummary {
        val o = JSONObject(ShuinCore.syncRun(store.handleForBridge(), server, token, account))
        val copies = o.getJSONArray("conflictedCopies")
        val lost = o.getJSONArray("conflictedNotes")
        val rejected = o.getJSONArray("rejected")
        return SyncSummary(
            o.getInt("pushed"), o.getInt("inserted"), o.getInt("replaced"), o.getInt("merged"), o.getInt("removed"),
            o.getInt("conflictsResolved"), List(copies.length()) { copies.getString(it) },
            List(lost.length()) { lost.getString(it) },
            List(rejected.length()) {
                val r = rejected.getJSONObject(it)
                SyncSummary.Rejection(r.getString("noteId"), r.getString("code"), r.getString("message"))
            },
            o.optBoolean("incomplete"),
        )
    }
}
