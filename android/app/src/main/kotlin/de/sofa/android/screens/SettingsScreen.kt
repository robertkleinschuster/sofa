package de.sofa.android.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import de.sofa.android.LocalSofa
import de.sofa.android.R
import de.sofa.android.ui.IconKey
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.Type
import de.sofa.android.ui.color
import de.sofa.android.ui.ground
import de.sofa.core.Question
import kotlinx.coroutines.launch

@Composable
fun SettingsScreen(onBack: (() -> Unit)?, modifier: Modifier) {
    val sofa = LocalSofa.current
    val tokens = LocalTokens.current
    val context = LocalContext.current
    val state by sofa.connection.state.collectAsStateWithLifecycle()
    Column(modifier.fillMaxSize().ground(tokens).statusBarsPadding()) {
        Row(Modifier.padding(4.dp), verticalAlignment = Alignment.CenterVertically) {
            if (onBack != null) IconKey(R.drawable.ic_back, "Zurück", onClick = onBack)
            Text("Einstellungen", Modifier.semantics { heading() }, color = tokens.text.color, style = Type.headline)
        }
        Column(Modifier.padding(20.dp), Arrangement.spacedBy(6.dp)) {
            Text("Verbunden mit", color = tokens.textDim.color, style = Type.tile)
            Text(state.host?.name.orEmpty(), color = tokens.text.color, style = Type.body)
            OutlinedButton({
                sofa.scope.launch {
                    val ask = Question("Anderes Sofa wählen?", "Die App vergisst die Adresse von „${state.host?.shortName}“. Videos auf dem Handy bleiben.", "Anderes Sofa wählen")
                    if (sofa.notices.ask(ask)) sofa.connection.forget()
                }
            }, Modifier.padding(top = 6.dp)) { Text("Anderes Sofa wählen", color = tokens.text.color) }
            Text("Version", Modifier.padding(top = 20.dp), color = tokens.textDim.color, style = Type.tile)
            Text(context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty(), color = tokens.text.color, style = Type.body)
        }
    }
}
