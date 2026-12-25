package de.sofa.core

import kotlinx.serialization.Serializable

@Serializable
internal data class HelloJson(
    val name: String? = null, val allowed: Boolean? = null, val refusal: String? = null,
    val features: List<String> = emptyList(), val address: String? = null,
)

/** What `GET /hello` decides about this device (docs/api.md "Access"). */
sealed interface Hello {
    /** [address]: where Sofa is to be used, when it names one (it may have moved to its own node). */
    data class Allowed(val features: Set<String>, val address: SofaHost?) : Hello

    /** The only real no. */
    data class Refused(val message: String) : Hello

    /** Not yet known, never a no: Sofa is still finding out ([notReady]), or the network failed. */
    data class Undecided(val message: String, val notReady: Boolean) : Hello

    /** Something else answers there. */
    data class NoSofa(val message: String) : Hello

    companion object {
        suspend fun ask(api: Api): Hello = try { of(api.get<HelloJson>("hello")) } catch (e: ApiError) { of(e) }

        internal fun of(j: HelloJson): Hello = when {
            j.name != "Sofa" || j.allowed == null -> NoSofa("Dort antwortet kein Sofa.")
            j.allowed -> Allowed(j.features.toSet(), SofaHost.parse(j.address))
            else -> Refused(j.refusal?.ifEmpty { null } ?: "Dieses Gerät darf Sofa nicht benutzen.")
        }

        internal fun of(e: ApiError): Hello = when {
            e.hasCode(ApiError.NOT_ALLOWED) -> Refused(e.message)
            e.hasCode(ApiError.NOT_READY) -> Undecided(e.message, notReady = true)
            e is ApiError.Unreachable -> Undecided(e.message, notReady = false)
            else -> NoSofa(e.message)
        }
    }
}
