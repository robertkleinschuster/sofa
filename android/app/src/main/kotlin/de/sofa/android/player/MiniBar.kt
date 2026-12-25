package de.sofa.android.player

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import de.sofa.android.LocalSofa
import de.sofa.android.R
import de.sofa.android.Tab
import de.sofa.android.ui.IconKey
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.Type
import de.sofa.android.ui.color
import de.sofa.core.PlaybackNow
import de.sofa.core.PlaybackState

/** What plays here while another tab is in front: its picture, play/pause, the end; a tap opens the player. [inset]: above the system's bar. */
@Composable
fun MiniBar(now: PlaybackNow, inset: Modifier) {
    val sofa = LocalSofa.current
    val tokens = LocalTokens.current
    val failed = now.state == PlaybackState.FAILED
    Row(Modifier.fillMaxWidth().background(tokens.surface.color).clickable(onClickLabel = "Player öffnen") { sofa.shell.show(Tab.PLAYER) }.then(inset).height(60.dp).padding(horizontal = 8.dp),
        Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Picture(now.wantsToPlay, Modifier.size(80.dp, 45.dp)) { sofa.shell.picture = it }
        Column(Modifier.weight(1f)) {
            Text(now.item?.title.orEmpty(), color = tokens.text.color, style = Type.tile, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            val line = if (failed) "Wiedergabe fehlgeschlagen" else now.item?.by
            if (line != null) Text(line, color = tokens.textDim.color, style = Type.line, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Box(Modifier.size(48.dp), Alignment.Center) {
            when {
                now.state == PlaybackState.LOADING || now.state == PlaybackState.BUFFERING -> CircularProgressIndicator(Modifier.size(24.dp), color = tokens.text.color, strokeWidth = 2.dp)
                failed -> IconKey(R.drawable.ic_again, "Erneut versuchen", onClick = sofa.playback::resume)
                now.wantsToPlay -> IconKey(R.drawable.ic_pause, "Pause", onClick = sofa.playback::pause)
                else -> IconKey(R.drawable.ic_play, "Abspielen", onClick = sofa.playback::resume)
            }
        }
        IconKey(R.drawable.ic_close, "Wiedergabe beenden", onClick = sofa.playback::close)
    }
}
