package org.hopferry.hopferry

import android.Manifest
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager

// Keeps the process in the foreground while HopFerry helps nearby devices.
class RelayService : Service() {
    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) {
            Engine.quit(this)
            return START_NOT_STICKY
        }
        try {
            startForeground(Notices.NEARBY, Notices.nearby(this))
        } catch (_: RuntimeException) {
            // Android can refuse, for example after a permission was removed.
            stopSelf()
            return START_NOT_STICKY
        }
        running = true
        // With no screen open this starts the engine after a reboot or restart.
        Engine.get(this)
        return if (Choices(this).background) START_STICKY else START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (!Choices(this).background) Engine.quit(this)
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }

    companion object {
        const val STOP = "org.hopferry.hopferry.STOP"
        private var running = false

        fun start(context: Context, again: Boolean = false): Boolean {
            // A connected-device service needs this permission before it starts.
            if (context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) !=
                PackageManager.PERMISSION_GRANTED
            ) return false
            if (running && !again) return true
            return try {
                context.startForegroundService(Intent(context, RelayService::class.java))
                true
            } catch (_: RuntimeException) {
                false
            }
        }
    }
}

// Runs after the first unlock following a reboot, and after an app update.
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED &&
            intent.action != Intent.ACTION_MY_PACKAGE_REPLACED
        ) return
        if (Choices(context).autostart) RelayService.start(context)
    }
}
