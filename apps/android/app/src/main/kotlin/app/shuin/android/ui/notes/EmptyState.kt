package app.shuin.android.ui.notes

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shuin.android.ui.theme.ShuinTheme
import app.shuin.android.ui.theme.Space

/** Words, not an illustration: each empty place says what fills it. */
@Composable
fun EmptyState(title: String, detail: String?, modifier: Modifier = Modifier) {
    Column(
        modifier.fillMaxWidth().padding(horizontal = Space.xxl + Space.s).padding(bottom = 120.dp),
        verticalArrangement = Arrangement.spacedBy(Space.xs, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(title, style = ShuinTheme.type.emptyTitle, color = ShuinTheme.colors.text, textAlign = TextAlign.Center)
        if (detail != null) {
            Text(detail, style = ShuinTheme.type.emptyDetail, color = ShuinTheme.colors.secondaryText, textAlign = TextAlign.Center)
        }
    }
}
