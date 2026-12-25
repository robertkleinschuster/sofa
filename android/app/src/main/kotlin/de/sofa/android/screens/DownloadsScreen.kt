package de.sofa.android.screens

import android.text.format.Formatter
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil3.compose.AsyncImage
import de.sofa.android.LocalSofa
import de.sofa.android.R
import de.sofa.android.ui.IconKey
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.Metrics
import de.sofa.android.ui.ProgressLine
import de.sofa.android.ui.Type
import de.sofa.android.ui.color
import de.sofa.android.ui.ground
import de.sofa.android.ui.sized
import de.sofa.core.KeptState
import de.sofa.core.KeptVideo
import de.sofa.core.Question
import de.sofa.core.percent
import kotlinx.coroutines.launch
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** The videos kept on this device; they play without Sofa. */
@Composable
fun DownloadsScreen(modifier: Modifier) {
    val sofa = LocalSofa.current
    val tokens = LocalTokens.current
    val videos by sofa.kept.videos.collectAsStateWithLifecycle()
    Column(modifier.fillMaxSize().ground(tokens).statusBarsPadding()) {
        Text("Downloads", Modifier.padding(horizontal = Metrics.MARGIN, vertical = 12.dp).semantics { heading() }, color = tokens.text.color, style = Type.title)
        if (videos.isEmpty()) Box(Modifier.fillMaxSize(), Alignment.Center) {
            Text("Noch nichts auf diesem Handy. Halte eine Kachel gedrückt und wähle „Aufs Handy laden“ – dann läuft das Video auch ohne Verbindung.",
                Modifier.padding(32.dp), color = tokens.textDim.color, style = Type.body, textAlign = TextAlign.Center)
        }
        LazyVerticalGrid(GridCells.Adaptive(320.dp), contentPadding = PaddingValues(bottom = 24.dp)) {
            items(videos, key = { it.key }) { v ->
                KeptRow(v, onDelete = {
                    sofa.scope.launch { if (sofa.notices.ask(Question("Vom Handy löschen?", "„${v.item.title.orEmpty()}“", "Löschen"))) sofa.kept.remove(v.key) }
                }) {
                    val source = v.source
                    if (source != null) sofa.playback.playKept(v.item, source) else if (v.state == KeptState.FAILED) sofa.kept.add(v.item)
                }
            }
        }
    }
}

/** From the Sofa the video came from, also when another is in use; without a connection from the image cache. */
@Composable
private fun link(v: KeptVideo, path: String): String? {
    val now = LocalSofa.current.connection.state.collectAsStateWithLifecycle().value
    return if (now.host?.toString() == v.host) now.api?.link(path) else "https://${v.host}".toHttpUrlOrNull()?.resolve(path)?.toString()
}

@Composable
private fun KeptRow(v: KeptVideo, onDelete: () -> Unit, onOpen: () -> Unit) {
    val tokens = LocalTokens.current
    val failed = v.state == KeptState.FAILED
    val words = when (v.state) {
        KeptState.ON_TV -> "Wird zuerst auf den Fernseher geladen …"
        KeptState.LOADING -> "Wird geladen … ${percent(v.progress)}"
        KeptState.FAILED -> v.failure ?: "Fehlgeschlagen – zum Wiederholen tippen"
        KeptState.DONE -> Formatter.formatFileSize(LocalContext.current, v.bytes)
    }
    Row(Modifier.fillMaxWidth().clickable(enabled = failed || v.state == KeptState.DONE, onClick = onOpen).padding(start = Metrics.MARGIN, end = 8.dp, top = 8.dp, bottom = 8.dp),
        Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        val picture = v.item.picture?.let { link(v, it) }
        AsyncImage(sized(picture, 384), null, Modifier.width(112.dp).aspectRatio(16f / 9).clip(RoundedCornerShape(6.dp)).background(tokens.surface.color), contentScale = ContentScale.Crop)
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            Text(v.item.title.orEmpty(), color = tokens.text.color, style = Type.tile, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(words, color = if (failed) DANGER else tokens.textDim.color, style = Type.line, maxLines = 3, overflow = TextOverflow.Ellipsis)
            if (v.state == KeptState.LOADING) ProgressLine { v.progress.toFloat() }
        }
        IconKey(R.drawable.ic_delete, "Löschen", tint = tokens.textDim.color, onClick = onDelete)
    }
}
