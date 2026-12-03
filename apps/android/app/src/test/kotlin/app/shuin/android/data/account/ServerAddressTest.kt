package app.shuin.android.data.account

import org.junit.Assert.assertEquals
import org.junit.Test

class ServerAddressTest {
    @Test
    fun aBareHostUsesHttps() {
        assertEquals(ServerAddress.Secure("https://notes.example.com"), ServerAddress.parse("  notes.example.com/ "))
        assertEquals(ServerAddress.Secure("https://notes.example.com:8443/shuin"), ServerAddress.parse("https://notes.example.com:8443/shuin/"))
    }

    @Test
    fun cleartextIsOnlyForThisDeviceAndPrivateNetworks() {
        for (host in listOf("localhost:8080", "127.0.0.1", "10.0.2.2:8080", "192.168.1.20", "172.20.0.5", "nas.local", "box.home.arpa", "[::1]:80", "[fd00::1]")) {
            assertEquals(host, ServerAddress.Unencrypted("http://$host"), ServerAddress.parse("http://$host"))
        }
        for (host in listOf("notes.example.com", "8.8.8.8", "172.32.0.1", "192.169.0.1", "localhost.example.com", "[2001:db8::1]")) {
            assertEquals(host, ServerAddress.PublicUnencrypted, ServerAddress.parse("http://$host"))
        }
    }

    @Test
    fun anythingElseIsInvalid() {
        for (text in listOf("", "   ", "ftp://notes.example.com", "https://", "http:// spaced .com")) {
            assertEquals(text, ServerAddress.Invalid, ServerAddress.parse(text))
        }
    }
}
