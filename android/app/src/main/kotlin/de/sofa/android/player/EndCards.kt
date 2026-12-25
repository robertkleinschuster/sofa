package de.sofa.android.player

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.coerceIn
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import de.sofa.android.R
import de.sofa.android.ui.LocalTokens
import de.sofa.android.ui.color
import de.sofa.android.ui.sized
import de.sofa.core.Box as Rectangle
import de.sofa.core.EndCard
import de.sofa.core.EndCardKind

/** The creator's end screen where YouTube places it over the picture (docs/api.md "End cards"). */
@Composable
fun EndCards(cards: List<EndCard>, visible: Set<EndCard>, aspect: Float, link: (String) -> String?, following: (EndCard) -> Boolean, onOpen: (EndCard) -> Unit) =
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val picture = Rectangle.fit(aspect, constraints.maxWidth, constraints.maxHeight)
        for (card in cards) {
            val place = card.boxIn(picture)
            val (w, h) = with(LocalDensity.current) { place.width.toDp() to place.height.toDp() }
            AnimatedVisibility(card in visible, Modifier.offset { IntOffset(place.x, place.y) }, enter = fadeIn(), exit = fadeOut()) {
                val follows = card.kind == EndCardKind.FOLLOW && following(card)
                Box(Modifier.size(w, h).semantics { contentDescription = card.says(follows) }.clickable(role = Role.Button) { onOpen(card) }) {
                    Face(card, w, link)
                    if (card.kind == EndCardKind.FOLLOW) FollowPill(follows, w)
                }
            }
        }
    }

private fun EndCard.says(follows: Boolean) = when (kind) {
    EndCardKind.PLAYLIST -> "Playlist „$name“"
    EndCardKind.CHANNEL -> "Kanal „$name“"
    EndCardKind.FOLLOW -> if (follows) "„$name“ gefolgt" else "„$name“ folgen"
    else -> "Video „$name“"
}

@Composable
private fun Face(card: EndCard, w: Dp, link: (String) -> String?) {
    val shape = if (card.round) CircleShape else RoundedCornerShape((w * 0.025f).coerceAtLeast(4.dp))
    val edge = if (card.round) (w * 0.025f).coerceAtLeast(1.5.dp) else 0.5.dp
    val text = textSize(w, 0.065f, 16.dp)
    Box(Modifier.fillMaxSize().clip(shape).background(Color(0xFF1F1F1F)).border(edge, Color.White.copy(alpha = if (card.round) 0.9f else 0.22f), shape)) {
        AsyncImage(sized(card.picture?.let(link), 480), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        if (card.round) return@Box
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.35f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.78f))))
        val list = card.kind == EndCardKind.PLAYLIST
        Text(card.name, Modifier.align(Alignment.BottomStart).fillMaxWidth(if (list) 0.64f else 1f).padding(6.dp), color = Color.White,
            style = text.copy(fontWeight = FontWeight.SemiBold), maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (list) Column(Modifier.align(Alignment.CenterEnd).fillMaxHeight().fillMaxWidth(0.36f).background(Color.Black.copy(alpha = 0.72f)),
            Arrangement.Center, Alignment.CenterHorizontally) {
            Icon(painterResource(R.drawable.ic_list), null, Modifier.size(w * 0.12f), tint = Color.White)
            Text("Playlist", color = Color.White, style = text, maxLines = 1)
        }
    }
}

/** Text that keeps its share of a card [w] wide, whatever size the viewer reads at: the card is a picture. */
@Composable
private fun textSize(w: Dp, share: Float, most: Dp): TextStyle {
    val size = with(LocalDensity.current) { (w * share).coerceIn(9.dp, most).toSp() }
    return TextStyle(fontSize = size, lineHeight = size * 1.2f)
}

@Composable
private fun BoxScope.FollowPill(follows: Boolean, w: Dp) {
    val tokens = LocalTokens.current
    val ink = if (follows) Color.White else tokens.accentText.color
    Row(Modifier.align(Alignment.BottomCenter).background(if (follows) Color(0xEB2E2E2E) else tokens.accent.color, CircleShape).padding(horizontal = 9.dp, vertical = 3.dp),
        Arrangement.spacedBy(3.dp), Alignment.CenterVertically) {
        Icon(painterResource(if (follows) R.drawable.ic_check else R.drawable.ic_add), null, Modifier.size(12.dp), tint = ink)
        Text(if (follows) "Gefolgt" else "Folgen", color = ink, style = textSize(w, 0.15f, 14.dp).copy(fontWeight = FontWeight.Bold), maxLines = 1)
    }
}
