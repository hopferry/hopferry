package org.hopferry.hopferry

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hopferry/relay")
            .setMethodCallHandler { call, result ->
                if (call.method != "start") {
                    result.notImplemented()
                } else {
                    try {
                        startForegroundService(Intent(this, RelayService::class.java))
                        result.success(true)
                    } catch (_: RuntimeException) {
                        result.success(false)
                    }
                }
            }
    }

    override fun onDestroy() {
        if (!isChangingConfigurations) stopService(Intent(this, RelayService::class.java))
        super.onDestroy()
    }
}

// Keeps the activity-owned Flutter engine's process foreground while the
// task exists. Closing the task also ends the notification and radio work.
class RelayService : Service() {
    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val channel = "nearby"
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(channel, "Nearby devices", NotificationManager.IMPORTANCE_LOW)
        )
        val open = PendingIntent.getActivity(this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE)
        val notification = Notification.Builder(this, channel)
            .setContentTitle("HopFerry is helping nearby")
            .setContentText("Looking for devices to carry private messages.")
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setContentIntent(open)
            .setOngoing(true)
            .build()
        try {
            startForeground(21, notification)
        } catch (_: SecurityException) {
            stopSelf()
        }
        return START_NOT_STICKY
    }
}
