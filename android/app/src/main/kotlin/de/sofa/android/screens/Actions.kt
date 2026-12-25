package de.sofa.android.screens

import de.sofa.android.Options
import de.sofa.android.Sofa
import de.sofa.core.ApiError
import de.sofa.core.Choice
import de.sofa.core.ChoiceAction
import de.sofa.core.Choices
import de.sofa.core.DownloadState
import de.sofa.core.EndCard
import de.sofa.core.EndCardKind
import de.sofa.core.Item
import de.sofa.core.KeptState
import de.sofa.core.Mark
import kotlinx.coroutines.launch

/** What a tap on an item does, and its options (docs/ios.md; the API: `POST /state`). */
class Actions(private val sofa: Sofa) {
    /** A tile's tap: a video plays here, a folder or an app opens. */
    fun open(item: Item) {
        val target = item.target
        when {
            item.plays && item.drm -> sofa.notices.tell("Dieses Video ist kopiergeschützt (DRM) und lässt sich mit Sofa nicht abspielen.")
            item.plays -> sofa.playback.play(item)
            target != null -> sofa.shell.browse(target)
            else -> sofa.notices.tell("Das kann diese App nicht öffnen.")
        }
    }

    fun choices(o: Options): List<Choice> {
        val here = sofa.kept.of(o.item)
        return Choices.of(o.item, here == null || here.state == KeptState.FAILED, channels(o.item), o.here)
    }

    /** Its app has channels, not shows. */
    fun channels(item: Item) = sofa.infos.info.app(item.source)?.channels == true

    fun run(choice: Choice, o: Options) {
        val item = o.item
        when (val a = choice.action) {
            ChoiceAction.Note -> Unit
            is ChoiceAction.Play -> sofa.playback.play(item, a.fromStart)
            ChoiceAction.ToTv -> sofa.scope.launch { sofa.tv.playAndTell(item) }
            ChoiceAction.Open -> open(item)
            ChoiceAction.OpenShow -> openShow(item)
            ChoiceAction.Keep -> {
                sofa.kept.add(item)
                sofa.notices.note(if (item.dl?.state == DownloadState.DONE) "Wird aufs Handy geladen." else "Wird zuerst auf den Fernseher geladen, dann aufs Handy.")
            }
            is ChoiceAction.Change -> sofa.scope.launch {
                if (a.ask == null || sofa.notices.ask(a.ask!!)) change(item, a.mark, a.done)?.let(o.changed)
            }
        }
    }

    fun openShow(item: Item) { item.show?.let { sofa.shell.browse(de.sofa.core.Target.Page(it)) } }

    /** The item as it is after the change; null when it didn't work (told). */
    private suspend fun change(item: Item, mark: Mark, done: String?): Item? {
        val api = sofa.connection.usableApi ?: return null
        val answer = try { api.state(item, mark) } catch (e: ApiError) {
            if (!sofa.connection.noteRefusal(e)) sofa.notices.note(e.message)
            return null
        }
        (answer.message ?: done)?.let(sofa.notices::note)
        if (mark.field == Mark.Field.DOWNLOAD) sofa.status.refresh()   // the download's progress at once
        sofa.noteChange()
        return answer.item
    }

    /** An end card's tap; [following] and [onFollow]: a follow card's state, shown at once and taken back if Sofa refuses. */
    fun open(card: EndCard, following: Boolean, onFollow: (Boolean) -> Unit) {
        if (card.kind != EndCardKind.FOLLOW) return open(card.item)
        val follow = !following
        onFollow(follow)
        val done = if (follow) "Du folgst „${card.name}“ – neue Videos erscheinen unter „Neue Folgen“" else "„${card.name}“ entfernt"
        sofa.scope.launch { onFollow(change(card.item, Mark(Mark.Field.FOLLOW, follow), done)?.following ?: following) }
    }
}
