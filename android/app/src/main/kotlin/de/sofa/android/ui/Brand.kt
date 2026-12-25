package de.sofa.android.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import de.sofa.core.HeaderMark

/** The TV's top left at half its design units: the app's logo, else its mark and wordmark. */
@Composable
fun Brand(link: (String) -> String?, modifier: Modifier = Modifier) {
    val tokens = LocalTokens.current
    var failed by remember(tokens.logoImg) { mutableStateOf(false) }
    val logo = tokens.logoImg?.let(link)?.takeIf { !failed }
    if (logo != null) {
        AsyncImage(sized(logo, 640), tokens.wordmark, modifier.height(30.dp).widthIn(max = 210.dp), contentScale = ContentScale.Fit,
            alignment = Alignment.CenterStart, onError = { failed = true })
        return
    }
    Row(modifier, Arrangement.spacedBy(if (tokens.headerMark == HeaderMark.PLAY_PILL) 6.dp else 8.dp), Alignment.CenterVertically) {
        val ink = tokens.headerMarkColor.color
        when (tokens.headerMark) {
            HeaderMark.PLAY_PILL -> Canvas(Modifier.size(26.dp, 19.dp).background(ink, RoundedCornerShape(5.dp))) {
                val triangle = Path().apply { moveTo(10.dp.toPx(), 5.dp.toPx()); lineTo(18.dp.toPx(), 9.5.dp.toPx()); lineTo(10.dp.toPx(), 14.dp.toPx()); close() }
                drawPath(triangle, Color.White)
            }
            HeaderMark.BAR -> Box(Modifier.size(4.dp, 21.dp).background(ink))
            HeaderMark.DOT -> Box(Modifier.size(22.dp).background(ink, CircleShape))
            HeaderMark.NONE -> Unit
        }
        Text(tokens.wordmark, color = tokens.wordmarkColor.color, maxLines = 1, style = TextStyle(fontSize = 23.sp, fontWeight = FontWeight.Black))
    }
}
