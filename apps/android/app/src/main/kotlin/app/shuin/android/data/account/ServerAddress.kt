package app.shuin.android.data.account

import java.net.URI

/** What the user typed as their server, checked before anything is sent to it. */
sealed interface ServerAddress {
    /** `https://`; [url] has no trailing slash. */
    data class Secure(val url: String) : ServerAddress

    /** `http://` to this device or a private network: allowed only after the user confirms. */
    data class Unencrypted(val url: String) : ServerAddress

    /** `http://` to a public host: the password and token would cross the internet in the clear. */
    data object PublicUnencrypted : ServerAddress

    data object Invalid : ServerAddress

    companion object {
        /**
         * A bare host gets `https://`, as on the Mac. Our networking bypasses Android's network security
         * config, so this check is what keeps cleartext off the internet.
         */
        fun parse(raw: String): ServerAddress {
            var text = raw.trim()
            if (text.isEmpty()) return Invalid
            if ("://" !in text) text = "https://$text"
            text = text.trimEnd('/')
            val uri = runCatching { URI(text) }.getOrNull() ?: return Invalid
            val host = uri.host?.takeIf { it.isNotEmpty() } ?: return Invalid
            return when (uri.scheme?.lowercase()) {
                "https" -> Secure(text)
                "http" -> if (isPrivate(host.lowercase().removeSurrounding("[", "]"))) Unencrypted(text) else PublicUnencrypted
                else -> Invalid
            }
        }

        /** Only literal addresses and local names: resolving a name here would leak it and block. */
        private fun isPrivate(host: String): Boolean {
            if (host == "localhost" || host.endsWith(".local") || host.endsWith(".home.arpa")) return true
            if (':' in host) return host == "::1" || host.startsWith("fe80:") || host.startsWith("fc") || host.startsWith("fd")
            val parts = host.split('.').map { it.toIntOrNull() ?: return false }
            if (parts.size != 4 || parts.any { it !in 0..255 }) return false
            val (a, b) = parts
            return a == 10 || a == 127 || (a == 192 && b == 168) || (a == 172 && b in 16..31) || (a == 169 && b == 254)
        }
    }
}
