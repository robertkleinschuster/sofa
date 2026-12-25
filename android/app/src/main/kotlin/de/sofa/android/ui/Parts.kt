package de.sofa.android.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.BlurredEdgeTreatment
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import de.sofa.android.R

/** A picture of [path] at about [pixels] wide (Sofa scales in steps of 64, api/openapi.yaml "image"). */
fun sized(url: String?, pixels: Int): String? = url?.let { "$it&w=${((pixels + 63) / 64 * 64).coerceIn(64, 1920)}" }

@Composable
fun IconKey(@DrawableRes icon: Int, name: String, modifier: Modifier = Modifier, size: Dp = 24.dp, tint: Color = LocalTokens.current.text.color, enabled: Boolean = true, onClick: () -> Unit) =
    IconButton(onClick, modifier, enabled = enabled) { Icon(painterResource(icon), name, Modifier.size(size), tint = tint) }

/** ±10 s: the arrow with its seconds. */
@Composable
fun SkipKey(forward: Boolean, modifier: Modifier = Modifier, tint: Color = LocalTokens.current.text.color, onClick: () -> Unit) =
    IconButton(onClick, modifier.size(56.dp)) { SkipSign(forward, tint) }

@Composable
fun SkipSign(forward: Boolean, tint: Color) = Box(contentAlignment = Alignment.Center) {
    Icon(painterResource(if (forward) R.drawable.ic_forward else R.drawable.ic_again), if (forward) "10 Sekunden vor" else "10 Sekunden zurück", Modifier.size(40.dp), tint = tint)
    Text("10", Modifier.padding(top = 4.dp), color = tint, style = TextStyle(fontSize = 10.sp, fontWeight = FontWeight.Bold))
}

/** The full-width button of the player and the TV tab. */
@Composable
fun WideButton(@DrawableRes icon: Int, text: String, filled: Boolean, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    val tokens = LocalTokens.current
    val colors = if (filled) ButtonDefaults.buttonColors(tokens.accent.color, tokens.accentText.color)
        else ButtonDefaults.buttonColors(tokens.text.color.copy(alpha = 0.12f), tokens.text.color)
    Button(onClick, modifier.widthIn(max = 480.dp).fillMaxWidth().height(50.dp), enabled = enabled, colors = colors) {
        Icon(painterResource(icon), null, Modifier.size(20.dp))
        Text(text, Modifier.padding(start = 8.dp), fontWeight = FontWeight.SemiBold)
    }
}

/** The light a picture throws behind what describes it, running out downwards. */
@Composable
fun Glow(url: String?, modifier: Modifier = Modifier) {
    if (url == null) return
    AsyncImage(sized(url, 128), null, modifier.fillMaxWidth().height(420.dp).alpha(0.45f).fadingDown().blur(48.dp, BlurredEdgeTreatment.Rectangle), contentScale = ContentScale.Crop)
}

/** Runs out into what is behind it from [from] of its height on. */
fun Modifier.fadingDown(from: Float = 0f) = graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
    drawContent()
    drawRect(Brush.verticalGradient(0f to Color.Black, from to Color.Black, 1f to Color.Transparent), blendMode = BlendMode.DstIn)
}

/** A small mark on a picture. */
@Composable
fun Pill(text: String, ground: Color, ink: Color, modifier: Modifier = Modifier) =
    Text(text, modifier.background(ground, androidx.compose.foundation.shape.RoundedCornerShape(3.dp)).padding(horizontal = 5.dp, vertical = 1.dp),
        color = ink, style = Type.mark, maxLines = 1)

/** How far something is: one plain line, without Material's gap and end dot. */
@Composable
fun ProgressLine(modifier: Modifier = Modifier, progress: () -> Float) {
    val tokens = LocalTokens.current
    LinearProgressIndicator(progress, modifier.fillMaxWidth(), color = tokens.progress.color, trackColor = tokens.text.color.copy(alpha = 0.2f), gapSize = 0.dp, drawStopIndicator = {})
}
