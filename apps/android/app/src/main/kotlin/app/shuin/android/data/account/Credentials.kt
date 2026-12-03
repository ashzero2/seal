package app.shuin.android.data.account

import kotlinx.coroutines.flow.Flow

/** A signed-in account. The token is a secret: it lives only in [CredentialStore]. */
data class Credentials(val server: String, val username: String, val token: String, val userId: String)

interface CredentialStore {
    /** Null when signed out, or when the stored copy can no longer be decrypted. */
    val credentials: Flow<Credentials?>
    suspend fun save(credentials: Credentials)
    suspend fun clear()
}
