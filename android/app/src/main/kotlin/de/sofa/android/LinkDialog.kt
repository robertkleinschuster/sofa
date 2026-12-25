package de.sofa.android

import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import de.sofa.core.ConnectLink
import de.sofa.core.Connection
import de.sofa.core.SofaHost
import kotlinx.coroutines.launch

/** Any app or web page can open a connect link: it is followed only after the viewer agrees. */
@Composable
fun LinkDialog(connection: Connection, link: ConnectLink, onDone: () -> Unit) {
    val scope = rememberCoroutineScope()
    var problem by remember(link) { mutableStateOf((link as? ConnectLink.Bad)?.message) }
    var busy by remember(link) { mutableStateOf(false) }
    val host: SofaHost? = (link as? ConnectLink.To)?.host
    if (host != null && connection.state.value.let { it.usable && it.host == host }) { LaunchedEffect(link) { onDone() }; return }
    AlertDialog(
        onDismissRequest = onDone,
        title = { Text(if (host == null || problem != null) "Verbinden nicht möglich" else "Mit „${host.shortName}“ verbinden?") },
        text = { Text(problem ?: if (busy) "Sofa prüft den Zugang …" else host.toString()) },
        confirmButton = {
            if (host == null || problem != null) TextButton(onDone) { Text("OK") }
            else TextButton({ busy = true; scope.launch { problem = connection.connect(host); if (problem == null) onDone() } }, enabled = !busy) { Text("Verbinden") }
        },
        dismissButton = { if (host != null && problem == null) TextButton(onDone) { Text("Abbrechen") } },
    )
}
