package com.mickster.scoretest

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.graphics.PixelFormat
import android.provider.Settings
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.view.animation.AlphaAnimation
import android.view.animation.Animation

class ShareService : Service() {
    companion object {
        var ready = false
        var finishRequested = false
        private var button: Button? = null
        private var score = "0 - 0"
        private var confirming = false
        private var label: TextView? = null
        private var panel: LinearLayout? = null

        fun showScore(s: String) {
            score = s
            if (!confirming) button?.text = "FINISH"
            label?.text = " LIVE  $s  "
        }
    }

    private fun addButton() {
        if (button != null || (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this))) return
        score = "0 - 0"; confirming = false; finishRequested = false
        val b = Button(this)
        b.text = "FINISH"
        b.setOnClickListener {
            if (confirming) {
                finishRequested = true
                confirming = false
                b.text = "INATUMA..."
            } else {
                confirming = true
                b.text = "THIBITISHA $score?"
                b.postDelayed({ if (confirming) { confirming = false; b.text = "FINISH" } }, 4000)
            }
        }
        @Suppress("DEPRECATION")
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            else WindowManager.LayoutParams.TYPE_PHONE
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
            type, WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE, PixelFormat.TRANSLUCENT
        )
        val dot = TextView(this).apply { text = "  ●"; setTextColor(Color.RED); textSize = 18f }
        dot.startAnimation(AlphaAnimation(1f, 0.15f).apply { duration = 700; repeatMode = Animation.REVERSE; repeatCount = Animation.INFINITE })
        val t = TextView(this).apply { text = " LIVE  $score  "; setTextColor(Color.WHITE); textSize = 15f; setTypeface(null, Typeface.BOLD) }
        val box = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply { setColor(Color.parseColor("#E60A0E17")); cornerRadius = 40f; setStroke(2, Color.CYAN) }
            addView(dot); addView(t); addView(b)
        }
        label = t
        params.gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
        (getSystemService(WINDOW_SERVICE) as WindowManager).addView(box, params)
        panel = box
        button = b
    }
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
        addButton()
        ready = true
        return START_NOT_STICKY
    }
    override fun onDestroy() {
        panel?.let { (getSystemService(WINDOW_SERVICE) as WindowManager).removeView(it) }
        panel = null
        label = null
        button = null
        ready = false
        super.onDestroy()
    }
}
