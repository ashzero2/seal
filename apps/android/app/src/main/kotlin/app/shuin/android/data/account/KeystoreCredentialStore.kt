package app.shuin.android.data.account

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

private val Context.accountData: DataStore<Preferences> by preferencesDataStore(name = "account")

/**
 * Credentials encrypted with an AES-GCM key that never leaves the Android Keystore, stored in DataStore.
 * If the key is gone (app data restored elsewhere, keystore reset) the account reads as signed out.
 */
class KeystoreCredentialStore(context: Context) : CredentialStore {
    private val data = context.applicationContext.accountData

    override val credentials: Flow<Credentials?> = data.data.map { prefs ->
        prefs[SEALED]?.let { runCatching { decode(decrypt(it)) }.getOrNull() }
    }

    override suspend fun save(credentials: Credentials) {
        val sealed = encrypt(encode(credentials))
        data.edit { it[SEALED] = sealed }
    }

    override suspend fun clear() {
        data.edit { it.remove(SEALED) }
    }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        (store.getEntry(KEY_ALIAS, null) as? KeyStore.SecretKeyEntry)?.let { return it.secretKey }
        val spec = KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE).apply { init(spec) }.generateKey()
    }

    private fun encrypt(plain: String): String {
        val cipher = Cipher.getInstance(TRANSFORMATION).apply { init(Cipher.ENCRYPT_MODE, key()) }
        val sealed = cipher.iv + cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(sealed, Base64.NO_WRAP)
    }

    private fun decrypt(stored: String): String {
        val bytes = Base64.decode(stored, Base64.NO_WRAP)
        val cipher = Cipher.getInstance(TRANSFORMATION).apply {
            init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(TAG_BITS, bytes, 0, IV_BYTES))
        }
        return String(cipher.doFinal(bytes, IV_BYTES, bytes.size - IV_BYTES), Charsets.UTF_8)
    }

    private fun encode(c: Credentials) = JSONObject()
        .put("server", c.server).put("username", c.username).put("token", c.token).put("userId", c.userId)
        .toString()

    private fun decode(json: String) = JSONObject(json).let {
        Credentials(it.getString("server"), it.getString("username"), it.getString("token"), it.getString("userId"))
    }

    private companion object {
        val SEALED = stringPreferencesKey("credentials")
        const val KEYSTORE = "AndroidKeyStore"
        const val KEY_ALIAS = "shuin.credentials"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val IV_BYTES = 12
        const val TAG_BITS = 128
    }
}
