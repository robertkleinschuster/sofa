package de.sofa.android.player

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import de.sofa.android.LocalSofa
import de.sofa.android.Options
import de.sofa.android.R
import de.sofa.android.ui.Glow
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.Type
import de.sofa.android.ui.color
import de.sofa.android.ui.sized
import de.sofa.core.Item
import de.sofa.core.PlaybackNow
import de.sofa.core.PlaybackState
import de.sofa.core.Timeline
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** What plays: its channel, title and end, where it can go on, its description. */
@Composable
fun PlayerInfo(now: PlaybackNow, item: Item, modifier: Modifier) {
    val sofa = LocalSofa.current
    val tokens = LocalTokens.current
    val link = { path: String -> sofa.connection.usableApi?.link(path) }
    val channels = sofa.actions.channels(item)
    Box(modifier.fillMaxSize(), Alignment.TopCenter) {
        Glow(item.picture?.let(link))
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).widthIn(max = 688.dp).padding(horizontal = 24.dp, vertical = 18.dp)) {
            item.by?.let { Maker(it, item, link) }
            Text(item.title.orEmpty(), Modifier.semantics { heading() }, color = tokens.text.color, style = Type.headline, maxLines = 3, overflow = TextOverflow.Ellipsis)
            val meta = meta(now)
            if (meta.isNotEmpty()) Text(meta, Modifier.padding(top = 4.dp), color = tokens.textDim.color, style = Type.line)
            val options = Options(item)
            Row(Modifier.fillMaxWidth().padding(vertical = 18.dp), Arrangement.spacedBy(10.dp)) {
                if (item.d != null) Act(R.drawable.ic_tv, "Fernseher", "Auf dem Fernseher fortsetzen", Modifier.weight(1f)) { sofa.scope.launch { toTv(sofa) } }
                if (item.show != null) Act(R.drawable.ic_show, if (channels) "Kanal" else "Sendung", if (channels) "Zum Kanal" else "Zur Sendung", Modifier.weight(1f)) { sofa.actions.openShow(item) }
                if (sofa.actions.choices(options).isNotEmpty()) Act(R.drawable.ic_more, "Mehr", "Mehr", Modifier.weight(1f)) { sofa.shell.options = options }
            }
            item.plot?.ifEmpty { null }?.let { Text(it, color = tokens.textDim.color, style = Type.body) }
        }
    }
}

/** Who made it, with their picture or first letter; leads to the channel or show. */
@Composable
private fun Maker(name: String, item: Item, link: (String) -> String?) {
    val sofa = LocalSofa.current
    val tokens = LocalTokens.current
    Row(Modifier.padding(bottom = 12.dp).clip(CircleShape).clickable(enabled = item.show != null) { sofa.actions.openShow(item) }, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Box(Modifier.size(36.dp).clip(CircleShape).background(tokens.text.color.copy(alpha = 0.12f)), Alignment.Center) {
            Text(name.take(name.offsetByCodePoints(0, 1)).uppercase(), color = tokens.text.color, style = Type.body, fontWeight = FontWeight.SemiBold)
            item.channelImg?.let(link)?.let { AsyncImage(sized(it, 128), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
        }
        Text(name, Modifier.weight(1f, fill = false), color = tokens.text.color, style = Type.body, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (item.show != null) Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.padding(end = 6.dp).size(18.dp), tint = tokens.textDim.color)
    }
}

/** When it ends if it plays on from now, or Live; a video kept on this device says so. */
@Composable
private fun meta(now: PlaybackNow): String {
    val playback = LocalSofa.current.playback
    var ends by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(now.state, now.duration, now.jumps, now.session) {
        while (true) {
            val known = !now.live && now.duration > 0 && now.state != PlaybackState.ENDED && now.state != PlaybackState.FAILED
            ends = if (known) Timeline.endsAt(now.duration - playback.position, Instant.now(), ZoneId.systemDefault()) else null
            delay(5_000)
        }
    }
    return listOfNotNull(if (now.live) "Live" else ends, "Auf dem Handy".takeIf { now.kept }).joinToString(" · ")
}

/** An action: the sign above its word on a quiet field. */
@Composable
private fun Act(@DrawableRes icon: Int, word: String, says: String, modifier: Modifier, onClick: () -> Unit) {
    val ink = LocalTokens.current.text.color
    Column(modifier.clip(RoundedCornerShape(12.dp)).background(ink.copy(alpha = 0.1f)).clickable(onClick = onClick).semantics(mergeDescendants = true) { contentDescription = says }
        .padding(horizontal = 4.dp, vertical = 10.dp), Arrangement.spacedBy(5.dp), Alignment.CenterHorizontally) {
        Icon(painterResource(icon), null, Modifier.size(22.dp), tint = ink)
        Text(word, color = ink, style = Type.action, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}
