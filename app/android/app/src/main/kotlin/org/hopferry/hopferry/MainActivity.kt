package org.hopferry.hopferry

import android.content.Context
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

// A window onto the shared engine. Closing it leaves the ferry running only
// when the person chose to keep helping in the background.
class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine = Engine.get(context)

    override fun onCreate(savedInstanceState: Bundle?) {
        Engine.screen = this
        super.onCreate(savedInstanceState)
    }

    override fun onStart() {
        super.onStart()
        Engine.visible = true
        Notices.clearMessage(this)
        RelayService.start(this)
    }

    override fun onStop() {
        Engine.visible = false
        super.onStop()
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        // Post the ongoing notification again now that it can be seen.
        if (code == Notices.REQUEST) RelayService.start(this, again = true)
    }

    override fun onDestroy() {
        super.onDestroy()
        if (Engine.screen === this) {
            Engine.screen = null
            if (!isChangingConfigurations) Engine.screenClosed(this)
        }
    }
}
