package de.sofa.android.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import de.sofa.android.LocalSofa
import de.sofa.android.R
import de.sofa.android.ui.IconKey
import de.sofa.android.ui.LocalThemes
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.ProgressLine
import de.sofa.android.ui.Scrubber
import de.sofa.android.ui.SkipKey
import de.sofa.android.ui.Type
import de.sofa.android.ui.WideButton
import de.sofa.android.ui.color
import de.sofa.android.ui.sized
import de.sofa.android.uptime
import de.sofa.core.StatusNow
import de.sofa.core.Timeline
import de.sofa.core.TvAction
import de.sofa.core.TvClock
import de.sofa.core.TvPlayback
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** What the TV plays, worked from here. */
@Composable
fun TvCard(clock: TvClock?, status: StatusNow, seeks: Boolean) {
    val tokens = LocalTokens.current
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
        status.problem?.let { Text(it, Modifier.fillMaxWidth(), color = DANGER, style = Type.line) }
        when {
            clock != null -> Playing(clock, seeks)
            status.known -> {
                Icon(painterResource(R.drawable.ic_tv), null, Modifier.padding(top = 12.dp).size(40.dp), tint = tokens.textDim.color)
                Text("Am Fernseher läuft gerade nichts", color = tokens.text.color, style = Type.shelf, textAlign = TextAlign.Center)
                Text("Such dir mit der Fernbedienung etwas aus – oder halte hier eine Kachel gedrückt und wähle „Auf dem Fernseher abspielen“.",
                    color = tokens.textDim.color, style = Type.tile, textAlign = TextAlign.Center)
            }
            status.problem == null -> CircularProgressIndicator(Modifier.padding(32.dp), color = tokens.accent.color)
        }
    }
}

@Composable
private fun Playing(clock: TvClock, seeks: Boolean) {
    val sofa = LocalSofa.current
    val tokens = LocalTokens.current
    val scope = rememberCoroutineScope()
    val tv = clock.state
    val picture = tv.item.picture?.let { sofa.connection.usableApi?.link(it) }
    AsyncImage(sized(picture, 1024), null, Modifier.fillMaxWidth().aspectRatio(16f / 9).clip(RoundedCornerShape(14.dp)).background(tokens.surface.color), contentScale = ContentScale.Crop)
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(4.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(7.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(7.dp).background(if (tv.state == TvPlayback.FAILED) DANGER else if (tv.state.active) tokens.accent.color else tokens.textDim.color, CircleShape))
            Text(words(tv.state), color = tokens.textDim.color, style = Type.action)
        }
        Text(tv.item.title.orEmpty(), color = tokens.text.color, style = Type.headline, maxLines = 2, overflow = TextOverflow.Ellipsis)
        val line = listOfNotNull(tv.item.by, if (tv.live) "Live" else endsAt(clock)).joinToString(" · ")
        if (line.isNotEmpty()) Text(line, color = tokens.textDim.color, style = Type.line)
    }
    if (tv.seekable) {
        val fill = LocalThemes.current[tv.item.theme].seekBar.color
        if (seeks) Scrubber({ clock.positionAt(uptime()) }, tv.duration, clock.running, clock, fill, tokens.text.color, live = false) { scope.launch { sofa.tv.seekTo(it, clock) } }
        else Progress(clock)
    }
    Row(horizontalArrangement = Arrangement.spacedBy(28.dp), verticalAlignment = Alignment.CenterVertically) {
        val skip = { by: Double -> scope.launch { sofa.tv.seekTo(clock.positionAt(uptime()) + by, clock) } }
        if (seeks && tv.seekable) SkipKey(false) { skip(-Timeline.SKIP) }
        IconKey(if (tv.state.active) R.drawable.ic_pause else R.drawable.ic_play, if (tv.state.active) "Pause" else "Abspielen", Modifier.size(72.dp), 48.dp) {
            scope.launch { sofa.tv.control(if (tv.state.active) TvAction.PAUSE else TvAction.PLAY) }
        }
        if (seeks && tv.seekable) SkipKey(true) { skip(Timeline.SKIP) }
    }
    if (tv.playableHere) WideButton(R.drawable.ic_phone, "Auf dem Handy fortsetzen", filled = true) { sofa.scope.launch { sofa.continuity.toPhone(clock) } }
    WideButton(R.drawable.ic_stop, "Beenden", filled = false) { scope.launch { sofa.tv.control(TvAction.STOP) } }
}

private fun words(state: TvPlayback) = when (state) {
    TvPlayback.PAUSED -> "Pausiert am Fernseher"
    TvPlayback.BUFFERING -> "Lädt am Fernseher …"
    TvPlayback.ENDED -> "Zu Ende"
    TvPlayback.FAILED -> "Fehler am Fernseher"
    TvPlayback.PLAYING, TvPlayback.UNKNOWN -> "Läuft am Fernseher"
}

@Composable
private fun endsAt(clock: TvClock): String? {
    val tv = clock.state
    var text by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(clock) {
        while (true) {
            val known = tv.duration > 0 && tv.state != TvPlayback.ENDED && tv.state != TvPlayback.FAILED
            text = if (known) Timeline.endsAt(tv.duration - clock.positionAt(uptime()), Instant.now(), ZoneId.systemDefault()) else null
            delay(5_000)
        }
    }
    return text
}

/** A Sofa that can't seek yet: only where it is. */
@Composable
private fun Progress(clock: TvClock) {
    val tokens = LocalTokens.current
    var at by remember { mutableDoubleStateOf(clock.positionAt(uptime())) }
    LaunchedEffect(clock) { do { at = clock.positionAt(uptime()); delay(500) } while (clock.running) }
    val duration = clock.state.duration
    ProgressLine { (at / duration).toFloat() }
    Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
        for (t in listOf(Timeline.clock(at), Timeline.remaining(at, duration))) Text(t, color = tokens.textDim.color, style = Type.line)
    }
}
