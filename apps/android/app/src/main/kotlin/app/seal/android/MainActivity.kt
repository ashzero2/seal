package app.seal.android

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import app.seal.android.ui.SealApp
import app.seal.android.ui.theme.SealTheme

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        val container = (application as SealApplication).container
        setContent {
            SealTheme { SealApp(container) }
        }
    }
}
