package de.sofa.core

import kotlin.math.pow
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A colour as 0xAARRGGBB. */
@JvmInline
value class Argb(val value: Long) {
    /** Dark text reads better on it: above the luminance where black and white have equal contrast (WCAG). */
    val wantsDarkText: Boolean get() {
        fun part(shift: Int): Double {
            val v = (value shr shift and 0xFF) / 255.0
            return if (v <= 0.03928) v / 12.92 else ((v + 0.055) / 1.055).pow(2.4)
        }
        return 0.2126 * part(16) + 0.7152 * part(8) + 0.0722 * part(0) > 0.179
    }

    companion object {
        private val RGBA = Regex("""rgba\((\d{1,3}),(\d{1,3}),(\d{1,3}),([0-9.]+)\)""")
        private val HEX = Regex("#[0-9a-f]{6}")

        /** The API's two spellings: `rgba(r,g,b,a)` (themes) and `#rrggbb` (tints). */
        fun parse(text: String?): Argb? {
            if (text == null) return null
            if (HEX.matches(text)) return Argb(0xFF000000 or text.drop(1).toLong(16))
            val (r, g, b, a) = RGBA.matchEntire(text)?.destructured ?: return null
            val alpha = a.toDoubleOrNull()?.takeIf { it in 0.0..1.0 } ?: return null
            val parts = listOf(r, g, b).map { it.toLong() }
            if (parts.any { it > 255 }) return null
            return Argb((Math.round(alpha * 255) shl 24) or (parts[0] shl 16) or (parts[1] shl 8) or parts[2])
        }
    }
}

/** A theme as the API sends it: any token may be missing. */
@Serializable
data class ThemeJson(
    val background: String? = null, val backgroundTop: String? = null, val surface: String? = null, val text: String? = null,
    val textDim: String? = null, val accent: String? = null, val accentText: String? = null, val focus: String? = null,
    val progress: String? = null, val wordmarkColor: String? = null, val corner: Double? = null, val light: Boolean? = null,
    val uppercaseHeaders: Boolean? = null, val wordmark: String? = null, val logoImg: String? = null,
    val seekBar: String? = null, val headerMark: HeaderMark? = null, val headerMarkColor: String? = null,
)

/** The sign before an app's wordmark. */
@Serializable
enum class HeaderMark { @SerialName("none") NONE, @SerialName("playPill") PLAY_PILL, @SerialName("bar") BAR, @SerialName("dot") DOT }

/** A complete theme: a token its app lacks is home's, home's are the TV's base (src/Framework/SFTheme.m). */
data class ThemeTokens(
    val background: Argb, val backgroundTop: Argb, val surface: Argb, val text: Argb, val textDim: Argb, val accent: Argb,
    val accentText: Argb, val focus: Argb, val progress: Argb, val wordmarkColor: Argb, val corner: Double, val light: Boolean,
    val uppercaseHeaders: Boolean, val wordmark: String, val logoImg: String?, val seekBar: Argb, val headerMark: HeaderMark,
    val headerMarkColor: Argb,
) {
    fun with(j: ThemeJson) = ThemeTokens(
        background = Argb.parse(j.background) ?: background, backgroundTop = Argb.parse(j.backgroundTop) ?: backgroundTop,
        surface = Argb.parse(j.surface) ?: surface, text = Argb.parse(j.text) ?: text, textDim = Argb.parse(j.textDim) ?: textDim,
        accent = Argb.parse(j.accent) ?: accent, accentText = Argb.parse(j.accentText) ?: accentText,
        focus = Argb.parse(j.focus) ?: focus, progress = Argb.parse(j.progress) ?: progress,
        wordmarkColor = Argb.parse(j.wordmarkColor) ?: wordmarkColor, corner = j.corner?.takeIf { it >= 0 } ?: corner,
        light = j.light ?: light, uppercaseHeaders = j.uppercaseHeaders ?: uppercaseHeaders,
        wordmark = j.wordmark?.ifEmpty { null } ?: wordmark,
        logoImg = j.logoImg?.ifEmpty { null },   // a logo belongs to its app: never the base's
        seekBar = Argb.parse(j.seekBar) ?: seekBar, headerMark = j.headerMark ?: headerMark,
        headerMarkColor = Argb.parse(j.headerMarkColor) ?: headerMarkColor,
    )

    companion object {
        val BASE = ThemeTokens(
            background = Argb(0xFF101114), backgroundTop = Argb(0xFF1C1F26), surface = Argb(0xFF24272E), text = Argb(0xFFF4F5F7),
            textDim = Argb(0x99F4F5F7), accent = Argb(0xFFFFFFFF), accentText = Argb(0xFF111111), focus = Argb(0xFFFFFFFF),
            progress = Argb(0xFFFFFFFF), wordmarkColor = Argb(0xFFF4F5F7), corner = 10.0, light = false,
            uppercaseHeaders = false, wordmark = "Sofa", logoImg = null, seekBar = Argb(0xFFFFFFFF),
            headerMark = HeaderMark.NONE, headerMarkColor = Argb(0xFFFFFFFF),
        )
    }
}

/** One of Sofa's apps. */
@Serializable
data class SofaApp(
    val id: String, val name: String = "", val search: Boolean = false,
    /** Its shows are channels: „Zum Kanal“, not „Zur Sendung“. */
    val channels: Boolean = false,
    val searchPlaceholder: String? = null,
)

@Serializable
data class Info(val apps: List<SofaApp> = emptyList(), val themes: Map<String, ThemeJson> = emptyMap(), val device: String = "", val host: String = "") {
    fun app(id: String?) = apps.firstOrNull { it.id == id }

    fun resolve(): Themes {
        val home = themes["home"]?.let(ThemeTokens.BASE::with) ?: ThemeTokens.BASE
        return Themes(home, themes.mapValues { (name, json) -> if (name == "home") home else home.with(json) })
    }
}

/** Every theme by name; an unknown name is home. */
class Themes(val home: ThemeTokens, private val byName: Map<String, ThemeTokens>) {
    operator fun get(name: String?) = byName[name] ?: home

    companion object { val NONE = Themes(ThemeTokens.BASE, emptyMap()) }
}
