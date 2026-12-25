package de.sofa.android.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.color
import de.sofa.core.Connection
import de.sofa.core.Discovery
import de.sofa.core.SofaHost
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/** Finding Sofa by its name, or its refusal with "Erneut versuchen". */
@Composable
fun ConnectScreen(connection: Connection, discovery: Discovery) {
    val state by connection.state.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val tokens = LocalTokens.current
    var name by rememberSaveable { mutableStateOf("sofa") }
    var note by remember { mutableStateOf<String?>(null) }
    var job by remember { mutableStateOf<Job?>(null) }

    fun start(find: suspend () -> SofaHost?) {
        job?.cancel()
        job = scope.launch {
            val host = find()
            if (host != null) {
                note = "Verbinden …"
                note = connection.connect(host) { note = "Sofa prüft den Zugang …" }
            }
            job = null
        }
    }
    fun search() = start {
        note = "Sofa wird gesucht …"
        when (val r = discovery.find(name)) {
            is Discovery.Result.Found -> r.host
            is Discovery.Result.Failed -> { note = r.message; null }
        }
    }

    Box(Modifier.fillMaxSize().background(tokens.background.color).safeDrawingPadding(), Alignment.Center) {
        Column(Modifier.widthIn(max = 420.dp).verticalScroll(rememberScrollState()).padding(24.dp), Arrangement.spacedBy(16.dp)) {
            val refusal = state.refusal
            Text(if (refusal != null) "Kein Zugang" else "Mit Sofa verbinden", color = tokens.text.color,
                style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
            if (refusal != null) {
                Text(refusal, color = tokens.textDim.color)
                Button({ start { state.host } }, Modifier.fillMaxWidth(), enabled = job == null) { Text("Erneut versuchen") }
                TextButton({ job?.cancel(); job = null; note = null; connection.forget() }, Modifier.fillMaxWidth()) { Text("Anderes Sofa wählen") }
            } else {
                Text("Gib den Namen von Sofa in deinem Tailnet ein. Dieses Gerät braucht Tailscale – mit demselben Konto wie der Mac, auf dem Sofa läuft.",
                    color = tokens.textDim.color)
                OutlinedTextField(name, { name = it }, Modifier.fillMaxWidth(), label = { Text("Name (z. B. sofa)") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false, KeyboardType.Uri, ImeAction.Go),
                    keyboardActions = KeyboardActions(onGo = { if (job == null) search() }))
                Button(::search, Modifier.fillMaxWidth(), enabled = job == null) { Text("Verbinden") }
            }
            note?.takeIf { it != refusal }?.let { Text(it, color = tokens.text.color) }
        }
    }
}
