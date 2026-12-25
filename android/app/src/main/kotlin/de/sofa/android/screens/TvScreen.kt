package de.sofa.android.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import de.sofa.android.LocalSofa
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.Metrics
import de.sofa.android.ui.ProgressLine
import de.sofa.android.ui.Type
import de.sofa.android.ui.color
import de.sofa.android.ui.ground
import de.sofa.android.ui.header
import de.sofa.core.DownloadState
import de.sofa.core.Item
import de.sofa.core.StatusNow
import de.sofa.core.percent
import kotlinx.coroutines.launch

/** What the TV plays, its remote and its downloads; side by side where there is room. */
@Composable
fun TvScreen(modifier: Modifier) {
    val sofa = LocalSofa.current
    val tokens = LocalTokens.current
    val scope = rememberCoroutineScope()
    val state by sofa.connection.state.collectAsStateWithLifecycle()
    val status by sofa.status.now.collectAsStateWithLifecycle()
    val clock by sofa.tv.clock.collectAsStateWithLifecycle(status.tv)
    val card = @Composable { TvCard(clock, status, "tv-seek" in state.features) }
    val remote = @Composable {
        if ("tv-remote" in state.features) Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
            Head("Fernbedienung")
            Remote { key -> scope.launch { sofa.tv.press(key) } }
            Text("Tippen oder wischen zum Bewegen\nOK halten: Optionen · MENU halten: Schnellmenü", color = tokens.textDim.color, textAlign = TextAlign.Center, style = Type.line)
        }
    }
    BoxWithConstraints(modifier.fillMaxSize().ground(tokens).statusBarsPadding()) {
        val wide = maxWidth >= Metrics.WIDE
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Metrics.MARGIN, vertical = 12.dp), Arrangement.spacedBy(24.dp)) {
            Text("Fernseher", Modifier.semantics { heading() }, color = tokens.text.color, style = Type.title)
            if (wide) Row(horizontalArrangement = Arrangement.spacedBy(32.dp)) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(24.dp)) { card(); TvDownloads(status) }
                Column(Modifier.weight(1f)) { remote() }
            } else { card(); remote(); TvDownloads(status) }
        }
    }
}

@Composable
private fun Head(text: String) {
    val tokens = LocalTokens.current
    Text(tokens.header(text), Modifier.fillMaxWidth().semantics { heading() }, color = tokens.text.color, style = Type.shelf)
}

@Composable
private fun TvDownloads(status: StatusNow) {
    if (status.downloads.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Head("Downloads am Fernseher")
        for (item in status.downloads) TvDownload(item)
    }
}

@Composable
private fun TvDownload(item: Item) {
    val tokens = LocalTokens.current
    val dl = item.dl ?: return
    val words = when (dl.state) {
        DownloadState.RUNNING -> "Wird geladen · ${percent(dl.progress)}"
        DownloadState.QUEUED -> "Wartet"
        DownloadState.FAILED -> dl.failure ?: "Fehlgeschlagen"
        DownloadState.DONE, DownloadState.NONE -> return
    }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(item.title.orEmpty(), color = tokens.text.color, style = Type.tile, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(words, color = if (dl.state == DownloadState.FAILED) DANGER else tokens.textDim.color, style = Type.line)
        if (dl.state == DownloadState.RUNNING) ProgressLine { dl.progress.toFloat() }
    }
}
