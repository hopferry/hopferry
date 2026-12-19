package org.hopferry.hopferry

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build

object Notices {
    const val REQUEST = 4275
    const val NEARBY = 21
    private const val MESSAGE = 22

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    private fun builder(context: Context, id: String, name: String, importance: Int): Notification.Builder {
        manager(context).createNotificationChannel(NotificationChannel(id, name, importance))
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
        return Notification.Builder(context, id)
            .setContentIntent(open?.let { PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE) })
    }

    fun ask(activity: Activity) {
        if (Build.VERSION.SDK_INT >= 33) {
            activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST)
        }
    }

    fun nearby(context: Context): Notification {
        val stop = PendingIntent.getService(
            context, 1,
            Intent(context, RelayService::class.java).setAction(RelayService.STOP),
            PendingIntent.FLAG_IMMUTABLE
        )
        return builder(context, "nearby", "Nearby devices", NotificationManager.IMPORTANCE_LOW)
            .setContentTitle("HopFerry is helping nearby")
            .setContentText("Looking for devices to carry private messages.")
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null as Icon?, "Stop", stop).build())
            .build()
    }

    // Never names the friend or shows the text, so a lock screen stays private.
    fun message(context: Context) = manager(context).notify(
        MESSAGE,
        builder(context, "messages", "New messages", NotificationManager.IMPORTANCE_HIGH)
            .setContentTitle("HopFerry")
            .setContentText("New message from a friend")
            .setSmallIcon(android.R.drawable.stat_notify_chat)
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .build()
    )

    fun clearMessage(context: Context) = manager(context).cancel(MESSAGE)
}
