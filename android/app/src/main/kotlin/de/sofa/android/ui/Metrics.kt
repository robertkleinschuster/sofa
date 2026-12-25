package de.sofa.android.ui

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.coerceIn
import androidx.compose.ui.unit.dp
import de.sofa.core.TileStyle

/** The TV's tiles (SFTile, in its 1920x1080 design units): picture width and height, the gap to the next. */
private enum class TvTile(val width: Int, val height: Int, val gap: Int) {
    LANDSCAPE(384, 216, 36), CIRCLE(200, 200, 52), POSTER(240, 360, 36), APP(320, 192, 40), WIDE(560, 315, 40), BUTTON(340, 76, 24)
}

private val TileStyle.tv get() = TvTile.valueOf(name)

val TileStyle.aspect get() = tv.width / tv.height.toFloat()

/** Its width on the TV, for what shrinks with the tile (the corner, the marks). */
val TileStyle.tvWidth get() = tv.width

/**
 * How big the TV's tiles are on a page of [width]: a rail shows two landscape tiles and a bit, on a wide
 * screen more tiles, not bigger ones (as on iOS, ios/UI/SFIMetrics.m).
 */
data class Metrics(private val width: Dp) {
    private val unit = ((width - MARGIN * 2 - 14.dp) / 2.2f).coerceIn(140.dp, 260.dp) / TvTile.LANDSCAPE.width

    fun width(style: TileStyle) = unit * style.tv.width
    fun gap(style: TileStyle) = unit * style.tv.gap

    companion object {
        val MARGIN = 20.dp

        /** From this window width on there is room for two things side by side: the unfolded phone, a tablet. */
        val WIDE = 600.dp
    }
}
