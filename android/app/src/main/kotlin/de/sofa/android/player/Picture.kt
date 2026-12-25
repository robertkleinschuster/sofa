package de.sofa.android.player

import android.graphics.Rect
import android.view.SurfaceView
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.viewinterop.AndroidView
import de.sofa.android.LocalSofa

/** The playing video's picture, fitted into its place. The player draws on the surface that came last. */
@Composable
fun Picture(awake: Boolean, modifier: Modifier = Modifier, onPlaced: (Rect) -> Unit = {}) {
    val engine = LocalSofa.current.engine
    val aspect = engine.aspect.takeIf { it > 0 } ?: (16f / 9)
    Box(modifier.background(Color.Black), Alignment.Center) {
        AndroidView(
            factory = { SurfaceView(it).also(engine.player::setVideoSurfaceView) },
            modifier = Modifier.aspectRatio(aspect).onGloballyPositioned {
                val b = it.boundsInWindow()
                onPlaced(Rect(b.left.toInt(), b.top.toInt(), b.right.toInt(), b.bottom.toInt()))
            },
            update = { it.keepScreenOn = awake },
            onRelease = engine.player::clearVideoSurfaceView,
        )
    }
}
