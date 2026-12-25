package de.sofa.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

/** Fields this app doesn't know are ignored, unknown enum values become the field's default (docs/api.md). */
val SofaJson = Json { ignoreUnknownKeys = true; coerceInputValues = true; explicitNulls = false }

@Serializable
enum class ItemKind {
    @SerialName("video") VIDEO, @SerialName("live") LIVE, @SerialName("folder") FOLDER, @SerialName("action") ACTION, UNKNOWN
}

@Serializable
enum class TileStyle {
    @SerialName("landscape") LANDSCAPE, @SerialName("circle") CIRCLE, @SerialName("poster") POSTER,
    @SerialName("app") APP, @SerialName("wide") WIDE, @SerialName("button") BUTTON
}

@Serializable
enum class ShelfLayout { @SerialName("rail") RAIL, @SerialName("grid") GRID }

@Serializable
enum class DownloadState {
    @SerialName("none") NONE, @SerialName("queued") QUEUED, @SerialName("running") RUNNING,
    @SerialName("done") DONE, @SerialName("failed") FAILED
}

/** The item's download on the TV. */
@Serializable
data class Download(
    val state: DownloadState = DownloadState.NONE, val progress: Double = 0.0, val kept: Boolean = false,
    /** No longer at its source: the TV's copy is the only one. */
    val gone: Boolean = false, val failure: String? = null,
)

/** A programme of a live channel; times in epoch seconds. */
@Serializable
data class Broadcast(val title: String = "", val subtitle: String? = null, val start: Double = 0.0, val end: Double = 0.0) {
    fun progressAt(epoch: Double): Double = if (end > start) ((epoch - start) / (end - start)).coerceIn(0.0, 0.999) else 0.0
}

/** What a tile shows. [d] is Sofa's stored dictionary: never read, sent back as it is. */
@Serializable
data class Item(
    val kind: ItemKind = ItemKind.UNKNOWN, val id: String? = null, val title: String? = null, val sub: String? = null,
    val plot: String? = null, val channel: String? = null, val source: String? = null, val theme: String? = null,
    val badge: String? = null, val drm: Boolean = false, val duration: Double? = null, val style: TileStyle? = null,
    val tint: String? = null, val logoImg: String? = null, val fit: Boolean = false, val img: String? = null,
    val imgFallback: String? = null, val channelImg: String? = null, val progress: Float? = null, val watched: Boolean = false,
    val later: Boolean = false,
    /** Absent: nothing one can follow. */
    val following: Boolean? = null,
    val chip: String? = null, val dl: Download? = null, val now: Broadcast? = null, val next: Broadcast? = null,
    val showRef: String? = null, val page: String? = null, val open: String? = null, val arg: String? = null,
    val d: JsonObject? = null,
) {
    /** What a tap opens; null for what plays, or what this app doesn't know. */
    val target: Target? get() = when {
        kind == ItemKind.FOLDER && page != null -> Target.Page(PageRef("page/$page", title = title, theme = theme))
        kind == ItemKind.FOLDER -> show?.let(Target::Page)
        kind == ItemKind.ACTION && open == "app" && arg != null -> Target.Page(PageRef("app/$arg", title = title, theme = arg))
        kind == ItemKind.ACTION && open == "search" -> Target.Search(arg)
        else -> null
    }

    /** The show page: a folder's own, or that of the show or channel a video belongs to. */
    val show: PageRef? get() {
        val folder = kind == ItemKind.FOLDER
        val ref = showRef ?: id.takeIf { folder } ?: return null
        val name = title.takeIf { folder }
        return PageRef("show", buildMap { put("ref", ref); name?.let { put("title", it) } }, name, theme)
    }

    val plays get() = kind == ItemKind.VIDEO || kind == ItemKind.LIVE
    val picture get() = img ?: imgFallback

    /** Who made it, else the line below its title. */
    val by get() = channel?.ifEmpty { null } ?: sub?.ifEmpty { null }
}

/** Where a tile leads. */
sealed interface Target {
    data class Page(val ref: PageRef) : Target

    /** An app's search; null: the first app that has one. */
    data class Search(val app: String?) : Target
}

/** How to ask for a page, with what is known of it before it is there. */
data class PageRef(val path: String, val query: Map<String, String> = emptyMap(), val title: String? = null, val theme: String? = null) {
    /** The start page or an app's: its brand says what it is, it needs no title. */
    val isStart get() = path == "home" || path.startsWith("app/")

    /** The show whose page this is, if it is one. */
    val showRef get() = query["ref"].takeIf { path == "show" }

    companion object { val HOME = PageRef("home", theme = "home") }
}

@Serializable
data class Shelf(
    val title: String? = null, val layout: ShelfLayout = ShelfLayout.RAIL, val style: TileStyle = TileStyle.LANDSCAPE,
    val items: List<Item> = emptyList(), val more: String? = null,
)

@Serializable
data class More(val items: List<Item> = emptyList(), val more: Boolean = false)

@Serializable
data class Page(
    val title: String? = null, val subtitle: String? = null, val theme: String? = null, val backdrop: String? = null,
    val empty: String? = null, val shelves: List<Shelf> = emptyList(),
) {
    /** The tiles of these items (same id) in their new state. */
    fun updated(items: Collection<Item>): Page {
        val now = items.filter { it.id != null }.associateBy { it.id }
        if (now.isEmpty() || shelves.none { s -> s.items.any { it.id in now } }) return this
        return copy(shelves = shelves.map { s -> s.copy(items = s.items.map { old -> now[old.id]?.on(old) ?: old }) })
    }

    /** The answer to `GET /more/{handle}` at its shelf's end. */
    fun extended(handle: String, more: More) = copy(shelves = shelves.map { s ->
        if (s.more != handle) s else s.copy(items = s.items + more.items, more = handle.takeIf { more.more })
    })

    /** An item's new state doesn't say how its shelf draws it: the tile keeps that. */
    private fun Item.on(old: Item) = copy(style = style ?: old.style, theme = theme ?: old.theme, tint = tint ?: old.tint)
}

@Serializable
data class RecentSearches(val recent: List<String> = emptyList())

@Serializable
data class Suggestions(val list: List<String> = emptyList())
