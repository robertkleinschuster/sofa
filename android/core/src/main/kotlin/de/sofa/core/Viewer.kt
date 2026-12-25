package de.sofa.core

/** Talking to the viewer, whatever screen is in front. All texts are German. */
interface Viewer {
    /** A short note that goes by itself. */
    fun note(text: String)

    /** A note that stays until it is read. */
    fun tell(text: String)

    suspend fun ask(question: Question): Boolean
}
