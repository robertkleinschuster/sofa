package de.sofa.android.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.background
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import de.sofa.core.Argb
import de.sofa.core.ThemeTokens
import de.sofa.core.Themes

val LocalThemes = staticCompositionLocalOf { Themes.NONE }

/** The theme of the area being drawn: Sofa's own screens are home's, an app's pages the app's. */
val LocalTokens = staticCompositionLocalOf { ThemeTokens.BASE }

val Argb.color get() = Color(value)

/** Text on this ground. */
val Argb.ink get() = if (wantsDarkText) Color(0xFF111111) else Color.White

/**
 * The type scale both phone apps share (ios/UI/SFITheme.m). The themes' faces are the Mac's; Android has none
 * of them, so the system's face stands for all, in each role's weight.
 */
object Type {
    val title = TextStyle(fontSize = 28.sp, lineHeight = 34.sp, fontWeight = FontWeight.Bold)
    val headline = TextStyle(fontSize = 22.sp, lineHeight = 28.sp, fontWeight = FontWeight.Bold)
    val shelf = TextStyle(fontSize = 19.sp, lineHeight = 24.sp, fontWeight = FontWeight.Bold)
    val body = TextStyle(fontSize = 16.sp, lineHeight = 22.sp)
    val tile = TextStyle(fontSize = 14.sp, lineHeight = 18.sp, fontWeight = FontWeight.Medium)
    val line = TextStyle(fontSize = 12.sp, lineHeight = 16.sp)
    val mark = TextStyle(fontSize = 11.sp, lineHeight = 14.sp, fontWeight = FontWeight.Bold)
    val action = TextStyle(fontSize = 12.sp, lineHeight = 15.sp, fontWeight = FontWeight.SemiBold)
}

fun ThemeTokens.header(title: String) = if (uppercaseHeaders) title.uppercase() else title

/** The TV's ground: its top colour running into the background. */
fun Modifier.ground(tokens: ThemeTokens) = background(Brush.verticalGradient(listOf(tokens.backgroundTop.color, tokens.background.color)))

/** Sofa's tokens, also as Material's roles so its bars, dialogs and fields match. */
@Composable
fun SofaTheme(tokens: ThemeTokens, content: @Composable () -> Unit) {
    val base = if (tokens.light) lightColorScheme() else darkColorScheme()
    val scheme = base.copy(
        primary = tokens.accent.color, onPrimary = tokens.accentText.color,
        primaryContainer = tokens.accent.color, onPrimaryContainer = tokens.accentText.color,
        secondary = tokens.text.color, onSecondary = tokens.background.color,
        secondaryContainer = tokens.accent.color, onSecondaryContainer = tokens.accentText.color,
        tertiary = tokens.accent.color, onTertiary = tokens.accentText.color,
        outline = tokens.textDim.color, outlineVariant = tokens.text.color.copy(alpha = 0.12f), surfaceVariant = tokens.surface.color,
        background = tokens.background.color, onBackground = tokens.text.color,
        surface = tokens.background.color, onSurface = tokens.text.color, onSurfaceVariant = tokens.textDim.color,
        surfaceContainer = tokens.surface.color, surfaceContainerLow = tokens.surface.color,
        surfaceContainerHigh = tokens.surface.color, surfaceContainerHighest = tokens.surface.color,
    )
    MaterialTheme(scheme) { CompositionLocalProvider(LocalTokens provides tokens, content = content) }
}
