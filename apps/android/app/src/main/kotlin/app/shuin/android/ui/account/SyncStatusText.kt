package app.shuin.android.ui.account

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.res.stringResource
import app.shuin.android.R
import app.shuin.android.data.sync.SyncProblem
import app.shuin.android.data.sync.SyncState
import app.shuin.android.ui.common.RelativeDate
import app.shuin.android.ui.common.label
import app.shuin.android.ui.common.rememberNow
import java.time.ZoneId

@Composable
fun SyncState.statusText(): String {
    val now by rememberNow()
    return when {
        problem == SyncProblem.SignedOutByServer -> stringResource(R.string.status_signed_out_by_server)
        account == null -> stringResource(R.string.status_signed_out)
        paused -> stringResource(R.string.status_paused)
        syncing -> stringResource(R.string.status_syncing)
        problem == SyncProblem.Offline -> stringResource(R.string.status_offline)
        problem == SyncProblem.AccountChanged -> stringResource(R.string.status_account_changed)
        problem is SyncProblem.Server -> stringResource(R.string.status_server_error, problem.detail)
        lastSyncAt == null -> stringResource(R.string.status_never_synced)
        else -> stringResource(R.string.status_last_synced, RelativeDate.of(lastSyncAt, now, ZoneId.systemDefault()).label())
    }
}

fun SyncState.statusIcon(): Int = when {
    account == null -> R.drawable.ic_cloud_off
    syncing -> R.drawable.ic_cloud_sync
    problem != null -> R.drawable.ic_error
    else -> R.drawable.ic_cloud_done
}
