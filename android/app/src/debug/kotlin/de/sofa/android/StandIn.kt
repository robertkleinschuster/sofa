package de.sofa.android

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.os.Bundle
import de.sofa.core.Api
import de.sofa.core.SofaHost
import java.io.File
import okhttp3.HttpUrl

/**
 * Only in debug builds, and only for adb's shell: starts the app on the stand-in Sofa of android/standin
 * (docs/android.md "Trying it out") at 127.0.0.1:`port`. What the app keeps lies apart from the real one's,
 * so neither its Sofa nor its downloads are touched. With `recreate` the running app's activity is made anew.
 */
class StandInActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = application as StandInApplication
        if (intent.getBooleanExtra("recreate", false)) app.main?.recreate()
        else {
            app.port = intent.getIntExtra("port", 0)
            startActivity(Intent(this, MainActivity::class.java))
        }
        finish()
    }
}

class StandInApplication : SofaApplication() {
    /** Counts only until the app's objects are made: started anew without it, the app is the real one. */
    var port = 0
    var main: Activity? = null
        private set

    override fun onCreate() {
        super.onCreate()
        registerActivityLifecycleCallbacks(object : ActivityLifecycleCallbacks {
            override fun onActivityCreated(activity: Activity, state: Bundle?) { if (activity is MainActivity) main = activity }
            override fun onActivityDestroyed(activity: Activity) { if (main === activity) main = null }
            override fun onActivityStarted(activity: Activity) = Unit
            override fun onActivityResumed(activity: Activity) = Unit
            override fun onActivityPaused(activity: Activity) = Unit
            override fun onActivityStopped(activity: Activity) = Unit
            override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = Unit
        })
    }

    override fun create(): Sofa {
        if (port == 0) return super.create()
        val apart = Apart(this)
        val stores = Stores(apart)
        stores.host.host = SofaHost.of("standin.test.ts.net", port.toString())
        val here = HttpUrl.Builder().scheme("http").host("127.0.0.1").port(port).build()
        return Sofa(apart, stores) { _, http -> Api(here, http) }
    }
}

/** The same app with its files, settings and databases in places of their own. */
private class Apart(base: Context) : ContextWrapper(base) {
    override fun getApplicationContext() = this
    override fun getSharedPreferences(name: String, mode: Int) = super.getSharedPreferences("standin_$name", mode)
    override fun getFilesDir() = File(super.getFilesDir(), "standin").apply { mkdirs() }
    override fun getDatabasePath(name: String): File = super.getDatabasePath("standin_$name")
}
