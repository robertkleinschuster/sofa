package de.sofa.android.player

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Rect
import android.util.Log
import android.util.Rational
import android.view.OrientationEventListener
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import kotlin.math.abs

/** Below this smallest width an app may turn the screen; on larger ones Android 16 ignores the wish. */
private const val PHONE_DP = 600

/** Turns the screen of a phone for full screen, and back. */
class Turning(private val activity: Activity) {
    private val configuration get() = activity.resources.configuration
    private var forced = false

    /** Follows the hand again once the device is held upright, else it would turn back at once. */
    private val upright = object : OrientationEventListener(activity) {
        override fun onOrientationChanged(degrees: Int) {
            if (degrees == ORIENTATION_UNKNOWN) return
            val off = degrees % 360
            if (off <= 20 || off >= 340 || abs(off - 180) <= 20) free()
        }
    }

    fun enter() {
        if (configuration.smallestScreenWidthDp >= PHONE_DP) return
        upright.disable()
        forced = true
        activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
    }

    fun leave() {
        val turned = configuration.smallestScreenWidthDp < PHONE_DP && configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
        if (!forced && !turned) return
        forced = true
        activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        if (upright.canDetectOrientation()) upright.enable() else free()
    }

    fun free() {
        upright.disable()
        if (!forced) return
        forced = false
        activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
    }
}

/** The system's bars: gone in full screen (a swipe shows them for a moment), else in what reads on the ground. */
fun Activity.showBars(shown: Boolean, onLight: Boolean) {
    val bars = WindowCompat.getInsetsController(window, window.decorView)
    bars.isAppearanceLightStatusBars = onLight
    bars.isAppearanceLightNavigationBars = onLight
    bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
    if (shown) bars.show(WindowInsetsCompat.Type.systemBars()) else bars.hide(WindowInsetsCompat.Type.systemBars())
}

val Activity.canFloat get() = packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

/** The narrowest and widest window Android allows. */
private const val NARROW = 0.42f
private const val WIDE = 2.39f

private fun params(aspect: Float, from: Rect?, playing: Boolean) = PictureInPictureParams.Builder()
    .setAspectRatio(Rational(((if (aspect > 0) aspect else 16f / 9).coerceIn(NARROW, WIDE) * 1000).toInt(), 1000))
    .setSourceRectHint(from).setAutoEnterEnabled(playing).setSeamlessResizeEnabled(true).build()

/** Leaving the app while a video plays goes on in the small window; [from]: where the picture is now. */
fun Activity.floatWhenLeft(aspect: Float, from: Rect?, playing: Boolean) {
    if (canFloat) attempt { setPictureInPictureParams(params(aspect, from, playing)) }
}

fun Activity.floatNow(aspect: Float, from: Rect?, playing: Boolean) = attempt { enterPictureInPictureMode(params(aspect, from, playing)) }

/** The viewer may have forbidden the small window, or the system may not have it now. */
private fun attempt(work: () -> Unit) {
    try { work() } catch (e: IllegalStateException) { Log.w("sofa", "picture in picture", e) }
}
