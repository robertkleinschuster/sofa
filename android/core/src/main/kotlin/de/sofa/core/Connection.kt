package de.sofa.core

import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Where the Sofa in use is kept between launches. */
interface HostStore { var host: SofaHost? }

/**
 * Which Sofa is used, and whether it lets this device in. Its functions run on the main thread and ask only
 * while their coroutine lives: the screen scopes them to the app being in front.
 */
class Connection(private val store: HostStore, private val apiFor: (SofaHost) -> Api) {
    data class State(val host: SofaHost? = null, val api: Api? = null, val refusal: String? = null, val features: Set<String> = emptySet()) {
        val usable get() = api != null && refusal == null
    }

    /** The Sofa in use, while it lets this device in. */
    val usableApi: Api? get() = state.value.run { api.takeIf { usable } }

    private val _state = MutableStateFlow(store.host.let { h -> State(h, h?.let(apiFor)) })
    val state: StateFlow<State> = _state.asStateFlow()

    /**
     * Connects to [host]; null when it is in use now, else why not (German). While Sofa is still finding out,
     * it says so through [waiting] and asks again. The Sofa in use is replaced only by a yes.
     */
    suspend fun connect(host: SofaHost, waiting: () -> Unit = {}): String? {
        val api = if (_state.value.host == host) _state.value.api!! else apiFor(host)
        val backoff = Backoff()
        while (true) {
            when (val hello = Hello.ask(api)) {
                is Hello.Allowed -> { adopt(State(host, api, null, hello.features)); follow(hello.address); return null }
                is Hello.Refused -> {
                    val switching = _state.value.usable && _state.value.host != host
                    if (!switching) adopt(State(host, api, hello.message))
                    return hello.message
                }
                is Hello.NoSofa -> return hello.message
                is Hello.Undecided -> { if (!hello.notReady) return hello.message; waiting() }
            }
            delay(backoff.next())
        }
    }

    /** Asks the Sofa in use whether it still lets this device in, until it has decided. */
    suspend fun check() {
        val backoff = Backoff()
        while (true) {
            val asked = _state.value
            val hello = Hello.ask(asked.api ?: return)
            if (_state.value.api !== asked.api) return   // forgotten or replaced meanwhile
            when (hello) {
                is Hello.Allowed -> {
                    _state.value = asked.copy(refusal = null, features = hello.features)
                    follow(hello.address)
                    return
                }
                is Hello.Refused -> { _state.value = asked.copy(refusal = hello.message); return }
                is Hello.NoSofa -> return
                is Hello.Undecided -> delay(backoff.next())
            }
        }
    }

    /** Any answer may be the refusal: the owner can change on the TV. True when [error] was one. */
    fun noteRefusal(error: ApiError): Boolean {
        if (!error.hasCode(ApiError.NOT_ALLOWED)) return false
        _state.value = _state.value.copy(refusal = error.message)
        return true
    }

    fun forget() = adopt(State())

    private fun adopt(state: State) {
        store.host = state.host
        _state.value = state
    }

    /** Sofa names another address for itself (it moved): used once its own hello says yes, else this one stays. */
    private suspend fun follow(address: SofaHost?) {
        if (address == null || address == _state.value.host) return
        val from = _state.value.api
        val api = apiFor(address)
        val hello = Hello.ask(api)
        if (hello is Hello.Allowed && _state.value.api === from) adopt(State(address, api, null, hello.features))
    }
}

/** 1, 2, 4 … at most 30 s between two questions. */
class Backoff {
    private var wait = FIRST_MS

    fun reset() { wait = FIRST_MS }

    fun next(): Long = wait.also { wait = (wait * 2).coerceAtMost(MAX_MS) }

    private companion object { const val FIRST_MS = 1_000L; const val MAX_MS = 30_000L }
}
