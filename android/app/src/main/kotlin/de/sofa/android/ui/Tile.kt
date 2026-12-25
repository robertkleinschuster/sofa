package de.sofa.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import de.sofa.core.Argb
import de.sofa.core.Broadcast
import de.sofa.core.Item
import de.sofa.core.ItemKind
import de.sofa.core.TileStyle
import de.sofa.core.Timeline
import java.time.Instant
import java.time.ZoneId

private val CAPTIONED = setOf(TileStyle.LANDSCAPE, TileStyle.POSTER, TileStyle.CIRCLE)
private val PROGRESSING = setOf(TileStyle.LANDSCAPE, TileStyle.POSTER)
private val LIVE_RED = Argb(0xFFE5162A)
private val SHADE = Color.Black.copy(alpha = 0.78f)

fun Broadcast.endHour(): String = Timeline.hour(Instant.ofEpochSecond(end.toLong()), ZoneId.systemDefault())

/** A tile as the TV draws it (SFTile). Touched, it shows the TV's focus frame; held, the item's options. Its caption is at least [captionHeight]. */
@Composable
fun Tile(item: Item, shelfStyle: TileStyle, link: (String) -> String?, modifier: Modifier = Modifier, captionHeight: Dp = 0.dp, onHold: () -> Unit, onClick: () -> Unit) {
    val tokens = LocalTokens.current
    val style = item.style ?: shelfStyle
    val touch = remember { MutableInteractionSource() }
    val pressed by touch.collectIsPressedAsState()
    Column(modifier.graphicsLayer { val s = if (pressed) 0.97f else 1f; scaleX = s; scaleY = s }
        .combinedClickable(touch, indication = null, role = Role.Button, onLongClickLabel = "Optionen", onLongClick = onHold, onClick = onClick)) {
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val width = maxWidth
            val unit = width / style.tvWidth   // one of the TV's design units on this tile
            val shape = if (style == TileStyle.CIRCLE || style == TileStyle.BUTTON) CircleShape else RoundedCornerShape(unit * tokens.corner.toFloat())
            Box(Modifier.fillMaxWidth().then(if (style == TileStyle.BUTTON) Modifier.heightIn(min = 44.dp).height(width / style.aspect) else Modifier.height(width / style.aspect))
                .clip(shape).background((Argb.parse(item.tint) ?: tokens.surface).color)
                .then(if (pressed) Modifier.border(3.dp, tokens.focus.color, shape) else Modifier)) {
                when (style) {
                    TileStyle.APP -> AppFace(item, unit, width, link)
                    TileStyle.BUTTON -> Text(item.title.orEmpty(), Modifier.align(Alignment.Center).padding(horizontal = 12.dp), style = Type.tile, maxLines = 1,
                        overflow = TextOverflow.Ellipsis, fontWeight = FontWeight.Bold, color = Argb.parse(item.tint)?.ink ?: tokens.text.color)
                    else -> Picture(item, style, link)
                }
                if (style == TileStyle.WIDE) WideTitle(item, unit)
                Marks(item, style, unit)
            }
        }
        if (style in CAPTIONED) Caption(item, style, Modifier.heightIn(min = captionHeight))
    }
}

/** The watched part; watched: 1; a live channel: its programme so far. */
private fun Item.shownProgress(): Float = when {
    kind == ItemKind.LIVE -> now?.progressAt(System.currentTimeMillis() / 1000.0)?.toFloat() ?: 0f
    watched -> 1f
    else -> progress ?: 0f
}.coerceIn(0f, 1f)

@Composable
private fun Picture(item: Item, style: TileStyle, link: (String) -> String?) {
    var failed by remember(item.img) { mutableStateOf(false) }
    val path = if (failed) item.imgFallback else item.picture
    val seen = style in PROGRESSING && item.kind != ItemKind.LIVE && item.shownProgress() >= 0.99f
    if (path != null) AsyncImage(sized(link(path), 640), null, Modifier.fillMaxSize(), onError = { failed = true },
        contentScale = if (item.fit) ContentScale.Fit else ContentScale.Crop, alpha = if (seen) 0.6f else 1f)
}

/** An app's logo on its tint, without one its wordmark. */
@Composable
private fun BoxScope.AppFace(item: Item, unit: Dp, width: Dp, link: (String) -> String?) {
    var failed by remember(item.logoImg) { mutableStateOf(false) }
    val logo = item.logoImg?.let(link)?.takeIf { !failed }
    if (logo != null) {
        AsyncImage(sized(logo, 512), item.title, Modifier.fillMaxSize().padding(horizontal = width * 0.14f, vertical = width / TileStyle.APP.aspect * 0.27f),
            contentScale = ContentScale.Fit, onError = { failed = true })
        return
    }
    val own = LocalThemes.current[item.theme]
    val ink = Argb.parse(item.tint)?.ink ?: if (own.light) own.accent.color else own.text.color
    Text(item.title.orEmpty(), Modifier.align(Alignment.Center).padding(horizontal = unit * 12), color = ink, maxLines = 1, overflow = TextOverflow.Ellipsis,
        style = TextStyle(fontSize = (if (item.title.orEmpty().length > 9) 17 else 23).sp, fontWeight = FontWeight.Black))
    item.sub?.let {
        Text(it, Modifier.align(Alignment.BottomCenter).padding(horizontal = unit * 12, vertical = unit * 16), color = ink.copy(alpha = 0.8f),
            style = Type.line, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** A wide tile's title stands in its picture. */
@Composable
private fun BoxScope.WideTitle(item: Item, unit: Dp) {
    val pictured = item.picture != null
    if (pictured) Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.35f to Color.Transparent, 1f to SHADE)))
    val ink = if (pictured) Color.White else Argb.parse(item.tint)?.ink ?: LocalTokens.current.text.color
    Text(item.title.orEmpty(), Modifier.align(Alignment.BottomStart).padding(horizontal = unit * 24, vertical = unit * 20), color = ink,
        style = Type.body, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
}

/** The badge top left, the duration bottom right, the TV's download bottom left, the progress below. */
@Composable
private fun BoxScope.Marks(item: Item, style: TileStyle, unit: Dp) {
    val tokens = LocalTokens.current
    val inset = (unit * 12).coerceAtLeast(5.dp)
    item.badge?.ifEmpty { null }?.let {
        val ground = if (it == "LIVE") LIVE_RED else tokens.accent
        Pill(it, ground.color, if (it == "LIVE") Color.White else tokens.accentText.color, Modifier.align(Alignment.TopStart).padding(inset))
    }
    if (style == TileStyle.LANDSCAPE) {
        val length = item.duration ?: 0.0
        if (length > 0) Pill(Timeline.clock(length), SHADE, Color.White, Modifier.align(Alignment.BottomEnd).padding(inset))
        if (item.kind == ItemKind.VIDEO) item.chip?.ifEmpty { null }?.let { Pill(it, SHADE, Color.White, Modifier.align(Alignment.BottomStart).padding(inset)) }
    }
    val progress = if (style in PROGRESSING) item.shownProgress() else 0f
    if (progress > 0.01f) Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().height(3.dp).background(Color.White.copy(alpha = 0.35f))) {
        Box(Modifier.fillMaxWidth(progress).height(3.dp).background(tokens.progress.color))
    }
}

@Composable
private fun Caption(item: Item, style: TileStyle, modifier: Modifier) = Column(modifier) {
    val tokens = LocalTokens.current
    val align = if (style == TileStyle.LANDSCAPE) TextAlign.Start else TextAlign.Center
    Text(item.title.orEmpty(), Modifier.fillMaxWidth().padding(top = 6.dp), color = tokens.text.color, textAlign = align, style = Type.tile,
        maxLines = 2, overflow = TextOverflow.Ellipsis)
    val line = item.lineBelow(style)
    if (line != null) Text(line, Modifier.fillMaxWidth().padding(top = 2.dp), color = tokens.textDim.color, style = Type.line, maxLines = 1, overflow = TextOverflow.Ellipsis)
}

/** What stands below the title: a live channel's programme, else the item's own line. */
private fun Item.lineBelow(style: TileStyle): String? {
    if (style != TileStyle.LANDSCAPE) return null
    val now = now.takeIf { kind == ItemKind.LIVE }
    return if (now != null) "${now.title} · bis ${now.endHour()}" else sub
}

/** The tallest caption of a rail's tiles, so that the rail keeps its height while it is moved. */
@Composable
fun captionHeight(items: List<Item>, shelfStyle: TileStyle, metrics: Metrics): Dp {
    val measurer = rememberTextMeasurer(0)
    val density = LocalDensity.current
    return remember(items, shelfStyle, metrics, density) {
        items.maxOfOrNull { item ->
            val style = item.style ?: shelfStyle
            if (style !in CAPTIONED) return@maxOfOrNull 0.dp
            with(density) {
                val width = Constraints(maxWidth = metrics.width(style).roundToPx())
                fun height(text: String, face: TextStyle, lines: Int) = measurer.measure(text, face, TextOverflow.Ellipsis, maxLines = lines, constraints = width).size.height.toDp()
                val line = item.lineBelow(style)
                6.dp + height(item.title.orEmpty(), Type.tile, 2) + if (line != null) 2.dp + height(line, Type.line, 1) else 0.dp
            }
        } ?: 0.dp
    }
}
