package de.sofa.android

import android.app.Application
import android.content.Context
import androidx.compose.runtime.staticCompositionLocalOf
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import coil3.request.crossfade

open class SofaApplication : Application(), SingletonImageLoader.Factory {
    val sofa by lazy(LazyThreadSafetyMode.NONE) { create() }

    protected open fun create() = Sofa(this, Stores(this))

    override fun newImageLoader(context: PlatformContext) = ImageLoader.Builder(context)
        .components { add(OkHttpNetworkFetcherFactory(callFactory = { sofa.media })) }.crossfade(true).build()
}

val Context.sofa get() = (applicationContext as SofaApplication).sofa

val LocalSofa = staticCompositionLocalOf<Sofa> { error("outside Root") }
