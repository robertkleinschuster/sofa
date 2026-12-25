package de.sofa.android

import android.content.Context
import androidx.core.content.edit
import de.sofa.core.HostStore
import de.sofa.core.KeptStore
import de.sofa.core.PositionStore
import de.sofa.core.SofaHost

/** What the app keeps between launches. */
class Stores(context: Context) {
    private val settings = context.getSharedPreferences("sofa", Context.MODE_PRIVATE)
    private val places = context.getSharedPreferences("positions", Context.MODE_PRIVATE)

    val host = object : HostStore {
        override var host: SofaHost?
            get() = SofaHost.parse(settings.getString("host", null))
            set(value) = settings.edit { putString("host", value?.toString()) }
    }

    val kept = object : KeptStore {
        override var text: String?
            get() = settings.getString("kept", null)
            set(value) = settings.edit { putString("kept", value) }
    }

    val positions = object : PositionStore {
        override fun position(key: String) = places.getFloat(key, 0f).toDouble()
        override fun keep(key: String, position: Double?) =
            places.edit { if (position == null) remove(key) else putFloat(key, position.toFloat()) }
    }

    /** The themes and apps last heard, so that a start without network looks right. */
    var info: String?
        get() = settings.getString("info", null)
        set(value) = settings.edit { putString("info", value) }
}
