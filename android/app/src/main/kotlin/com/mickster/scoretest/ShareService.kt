package com.mickster.scoretest

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

class ShareService : Service() {
    companion object { var ready = false }
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel("mv_share", "Live Share", NotificationManager.IMPORTANCE_LOW))
            val n = Notification.Builder(this, "mv_share")
                .setContentTitle("MV eSports LIVE")
                .setContentText("Unashare screen yako")
                .setSmallIcon(android.R.drawable.ic_media_play).build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
                startForeground(202, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            else startForeground(202, n)
        }
        ready = true
        return START_NOT_STICKY
    }
    override fun onDestroy() { ready = false; super.onDestroy() }
}
