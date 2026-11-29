package app.seal.android.ui.notes

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.seal.android.ui.theme.SealTheme
import app.seal.android.ui.theme.Space

@Composable
fun EmptyState(icon: Int, title: String, detail: String?, modifier: Modifier = Modifier) {
    Column(
        modifier.fillMaxSize().padding(horizontal = Space.xxl),
        verticalArrangement = Arrangement.spacedBy(Space.s, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(painterResource(icon), contentDescription = null, tint = SealTheme.colors.tertiaryText, modifier = Modifier.size(40.dp))
        Text(title, style = SealTheme.type.emptyTitle, color = SealTheme.colors.secondaryText, textAlign = TextAlign.Center)
        if (detail != null) {
            Text(detail, style = SealTheme.type.emptyDetail, color = SealTheme.colors.tertiaryText, textAlign = TextAlign.Center)
        }
    }
}
