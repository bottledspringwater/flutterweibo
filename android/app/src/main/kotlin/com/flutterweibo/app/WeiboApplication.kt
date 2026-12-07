package com.flutterweibo.app

import android.app.Application

// Flutter embedding v2 uses android.app.Application; FlutterApplication is an empty,
// deprecated compatibility class. Keep normal Application initialization before installing.
class WeiboApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        NativeDiagnostics.install(this)
    }
}
