package de.sofa.android.player

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil3.compose.AsyncImage
import de.sofa.android.LocalSofa
import de.sofa.android.R
import de.sofa.android.Tab
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.Type
import de.sofa.android.ui.WideButton
import de.sofa.android.ui.color
import de.sofa.android.ui.ground
import de.sofa.android.ui.sized
import de.sofa.core.TvClock
import de.sofa.core.TvPlayback
import kotlinx.coroutines.launch

/** Nothing plays here: what the TV plays, to go on with here, else the way to the videos. */
@Composable
fun PlayerIdle(modifier: Modifier) {
    val sofa = LocalSofa.current
    val tokens = LocalTokens.current
    val clock by sofa.tv.clock.collectAsStateWithLifecycle(null)
    val tv = clock?.takeIf { it.state.playableHere }
    Box(modifier.fillMaxSize().ground(tokens).statusBarsPadding(), Alignment.Center) {
        Column(Modifier.widthIn(max = 488.dp).verticalScroll(rememberScrollState()).padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            if (tv != null) OnTv(tv) { sofa.scope.launch { sofa.continuity.toPhone(tv) } }
            else {
                Box(Modifier.size(80.dp).background(tokens.surface.color, CircleShape), Alignment.Center) { Icon(painterResource(R.drawable.ic_play), null, Modifier.size(40.dp), tint = tokens.textDim.color) }
                Text("Gerade läuft nichts", Modifier.padding(top = 22.dp, bottom = 8.dp), color = tokens.text.color, style = Type.headline)
                Text("Tippe unter Start oder Suche auf ein Video. Es spielt hier und läuft weiter, während du in Sofa stöberst – auch im Hintergrund und als Bild-in-Bild.",
                    Modifier.padding(bottom = 28.dp), color = tokens.textDim.color, style = Type.body, textAlign = TextAlign.Center)
                WideButton(R.drawable.ic_home, "Videos entdecken", filled = true, Modifier.widthIn(max = 260.dp)) { sofa.shell.show(Tab.START) }
            }
        }
    }
}

@Composable
private fun OnTv(tv: TvClock, onContinue: () -> Unit) {
    val tokens = LocalTokens.current
    val api = LocalSofa.current.connection.usableApi
    val item = tv.state.item
    AsyncImage(sized(item.picture?.let { api?.link(it) }, 896), null, Modifier.fillMaxWidth().aspectRatio(16f / 9).clip(RoundedCornerShape(14.dp)).background(tokens.surface.color), contentScale = ContentScale.Crop)
    Column(Modifier.padding(top = 20.dp, bottom = 24.dp), Arrangement.spacedBy(5.dp), Alignment.CenterHorizontally) {
        Text(if (tv.state.state == TvPlayback.PAUSED) "Pausiert am Fernseher" else "Läuft am Fernseher", color = tokens.accent.color, style = Type.action)
        Text(item.title.orEmpty(), color = tokens.text.color, style = Type.headline, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
        item.by?.let { Text(it, color = tokens.textDim.color, style = Type.line, maxLines = 1, overflow = TextOverflow.Ellipsis) }
    }
    WideButton(R.drawable.ic_phone, "Auf dem Handy fortsetzen", filled = true, onClick = onContinue)
}
