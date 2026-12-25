package de.sofa.core

import kotlin.math.roundToInt

/** A change of an item's marks or its download: one field of `POST /state`. */
data class Mark(val field: Field, val on: Boolean) {
    enum class Field(val wire: String) {
        LATER("later"), WATCHED("watched"), FOLLOW("follow"), FORGET("forget"), DOWNLOAD("download"), KEEP("keep")
    }
}

/** Asked before what can't be undone. */
data class Question(val title: String, val text: String, val yes: String)

sealed interface ChoiceAction {
    /** Says something, does nothing. */
    data object Note : ChoiceAction
    data class Play(val fromStart: Boolean) : ChoiceAction
    data object ToTv : ChoiceAction

    /** [done]: what to tell after it worked, when Sofa's answer says nothing. */
    data class Change(val mark: Mark, val done: String? = null, val ask: Question? = null) : ChoiceAction
    data object Keep : ChoiceAction
    data object Open : ChoiceAction
    data object OpenShow : ChoiceAction
}

enum class Symbol { LOCK, PLAY, START, TV, LATER, LATER_OFF, PHONE, DOWNLOAD, CANCEL, RETRY, REMOVE, PIN, DELETE, SEEN, UNSEEN, SHOW, OPEN, FOLLOW, UNFOLLOW }

data class Choice(val label: String, val symbol: Symbol, val action: ChoiceAction, val detail: String? = null, val destructive: Boolean = false)

/**
 * An item's options as the TV's options menu has them for its state (src/Browse/SFBrowseScreen+Context.m:
 * the same labels, conditions, order and notes), plus what only a phone has.
 */
object Choices {
    /**
     * [toPhone]: this device can take a copy now; [channels]: the item's app has channels, not shows;
     * [here]: the show whose page is open (no way to where one is).
     */
    fun of(item: Item, toPhone: Boolean, channels: Boolean, here: String?): List<Choice> = when {
        item.plays && (item.d != null || item.drm) -> buildList { playable(item, toPhone); show(item, channels, here) }
        item.kind == ItemKind.FOLDER -> buildList { folder(item) }
        else -> emptyList()
    }

    private fun MutableList<Choice>.playable(item: Item, toPhone: Boolean) {
        if (item.drm) {
            add(Choice("Kopiergeschützt (DRM)", Symbol.LOCK, ChoiceAction.Note, "nicht abspielbar"))
            return
        }
        val seen = if (item.watched) 1f else item.progress ?: 0f
        val partly = seen > 0 && seen < 1
        add(Choice(if (partly) "Fortsetzen" else "Abspielen", Symbol.PLAY, ChoiceAction.Play(fromStart = false)))
        if (partly) add(Choice("Von Anfang abspielen", Symbol.START, ChoiceAction.Play(fromStart = true)))
        add(Choice("Auf dem Fernseher abspielen", Symbol.TV, ChoiceAction.ToTv))
        if (item.kind != ItemKind.VIDEO) return
        if (item.id != null && seen < 1) add(
            if (item.later) change("Aus „Später ansehen“ entfernen", Symbol.LATER_OFF, Mark.Field.LATER, false, "Aus „Später ansehen“ entfernt")
            else change("Später ansehen", Symbol.LATER, Mark.Field.LATER, true, "Gemerkt – steht unter „Später ansehen“"))
        if (toPhone && item.id != null) add(Choice("Aufs Handy laden", Symbol.PHONE, ChoiceAction.Keep))
        item.dl?.let { download(it) }
        add(if (seen >= 1) change("Als ungesehen markieren", Symbol.UNSEEN, Mark.Field.WATCHED, false)
            else change("Als gesehen markieren", Symbol.SEEN, Mark.Field.WATCHED, true))
        if (partly) add(change("Aus „Weiterschauen“ entfernen", Symbol.CANCEL, Mark.Field.FORGET, true))
    }

    private fun MutableList<Choice>.download(dl: Download) {
        when (dl.state) {
            DownloadState.NONE -> add(change("Herunterladen", Symbol.DOWNLOAD, Mark.Field.DOWNLOAD, true, detail = "am Fernseher"))
            DownloadState.QUEUED, DownloadState.RUNNING -> add(change("Download abbrechen", Symbol.CANCEL, Mark.Field.DOWNLOAD, false,
                "Download abgebrochen", if (dl.state == DownloadState.QUEUED) "wartet" else percent(dl.progress)))
            DownloadState.FAILED -> {
                add(change("Erneut herunterladen", Symbol.RETRY, Mark.Field.DOWNLOAD, true, detail = dl.failure))
                add(change("Aus Downloads entfernen", Symbol.REMOVE, Mark.Field.DOWNLOAD, false, "Aus Downloads entfernt"))
            }
            DownloadState.DONE -> {
                add(change("Behalten", Symbol.PIN, Mark.Field.KEEP, !dl.kept,
                    if (dl.kept) "Nicht mehr behalten" else "Wird behalten – nie zum Löschen vorgeschlagen", if (dl.kept) "An" else "Aus"))
                val why = when {
                    dl.gone -> "Dieses Video ist nicht mehr online – die Kopie auf dem Mac ist die einzige."
                    dl.kept -> "Dieses Video ist als „Behalten“ markiert."
                    else -> null
                }
                val ask = why?.let { Question("Download löschen?", it, "Ja, endgültig löschen") }
                add(Choice("Download löschen", Symbol.DELETE,
                    ChoiceAction.Change(Mark(Mark.Field.DOWNLOAD, false), "Download gelöscht", ask), "am Fernseher", destructive = true))
            }
        }
    }

    private fun MutableList<Choice>.show(item: Item, channels: Boolean, here: String?) {
        if (item.showRef == null || item.showRef == here) return
        val to = if (channels) "Zum Kanal" else "Zur Sendung"
        add(Choice(if (item.channel.isNullOrEmpty()) to else "$to „${item.channel}“", Symbol.SHOW, ChoiceAction.OpenShow))
    }

    private fun MutableList<Choice>.folder(item: Item) {
        if (item.target != null) add(Choice("Öffnen", Symbol.OPEN, ChoiceAction.Open))
        if (item.d == null) return
        when (item.following) {
            true -> add(change("Nicht mehr folgen", Symbol.UNFOLLOW, Mark.Field.FOLLOW, false, "„${item.title}“ entfernt"))
            false -> add(change("Folgen", Symbol.FOLLOW, Mark.Field.FOLLOW, true, "Du folgst „${item.title}“ – neue Folgen erscheinen unter „Neue Folgen“"))
            null -> Unit
        }
    }

    private fun change(label: String, symbol: Symbol, field: Mark.Field, on: Boolean, done: String? = null, detail: String? = null) =
        Choice(label, symbol, ChoiceAction.Change(Mark(field, on), done), detail)
}

/** 0.42 → "42 %" */
fun percent(part: Double) = "${(part * 100).roundToInt()} %"
