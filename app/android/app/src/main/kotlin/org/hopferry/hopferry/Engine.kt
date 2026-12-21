package org.hopferry.hopferry

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

// What the person chose. The boot receiver reads this before Dart is running.
class Choices(context: Context) {
    private val saved = context.applicationContext.getSharedPreferences("device", Context.MODE_PRIVATE)
    val background get() = saved.getBoolean("background", false)
    val autostart get() = background && saved.getBoolean("autostart", false)
    fun save(background: Boolean, autostart: Boolean) =
        saved.edit().putBoolean("background", background).putBoolean("autostart", autostart).apply()
}

// The single messaging engine, shared by the screen and the background service.
// Everything here runs on the main thread.
object Engine {
    private const val DOWNLOAD = "https://hopferry.github.io/hopferry/#download"
    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var quitting: Context? = null
    private val finish = Runnable { finishQuitting() }
    var screen: MainActivity? = null
    var visible = false

    fun get(context: Context): FlutterEngine {
        // Reopening while a stop is in progress simply carries on.
        quitting = null
        main.removeCallbacks(finish)
        engine?.let { return it }
        val app = context.applicationContext
        val created = FlutterEngine(app)
        channel = MethodChannel(created.dartExecutor.binaryMessenger, "hopferry/device").apply {
            setMethodCallHandler { call, result -> handle(app, call, result) }
        }
        engine = created
        created.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        return created
    }

    private fun handle(app: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> result.success(RelayService.start(app))
            "mode" -> {
                val background = call.argument<Boolean>("background") == true
                Choices(app).save(background, call.argument<Boolean>("autostart") == true)
                result.success(!background || RelayService.start(app))
            }
            "watch" -> {
                Internet.watch(app, call.argument<Boolean>("on") == true) {
                    channel?.invokeMethod("network", it)
                }
                result.success(true)
            }
            "askNotify" -> {
                screen?.let(Notices::ask)
                result.success(true)
            }
            "notify" -> {
                if (!visible) Notices.message(app)
                result.success(true)
            }
            "open" -> result.success(
                try {
                    app.startActivity(
                        Intent(Intent.ACTION_VIEW, Uri.parse(DOWNLOAD)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                    true
                } catch (_: ActivityNotFoundException) {
                    false
                }
            )
            // Copying the APK takes a moment, so not on the main thread.
            "install" -> {
                val path = call.argument<String>("path") ?: ""
                Thread {
                    val answer = try {
                        Installer.install(app, path)
                    } catch (_: Exception) {
                        "failed"
                    }
                    main.post { result.success(answer) }
                }.start()
            }
            "exit" -> {
                result.success(true)
                main.post(finish)
            }
            else -> result.notImplemented()
        }
    }

    fun updateFailed(message: String) {
        channel?.invokeMethod("updateFailed", message)
    }

    fun screenClosed(context: Context) {
        if (quitting != null) finishQuitting()
        else if (!Choices(context).background) quit(context)
    }

    // Dart saves first and answers with "exit". The delay covers no answer.
    fun quit(context: Context) {
        if (quitting != null) return
        quitting = context.applicationContext
        channel?.invokeMethod("quit", null)
        main.postDelayed(finish, 1500)
    }

    private fun finishQuitting() {
        val app = quitting ?: return
        main.removeCallbacks(finish)
        // The screen detaches from the engine before it is destroyed.
        screen?.let {
            it.finishAndRemoveTask()
            return
        }
        quitting = null
        app.stopService(Intent(app, RelayService::class.java))
        Internet.watch(app, false) {}
        channel?.setMethodCallHandler(null)
        channel = null
        engine?.destroy()
        engine = null
    }
}
