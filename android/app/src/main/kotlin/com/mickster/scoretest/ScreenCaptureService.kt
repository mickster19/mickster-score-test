package com.mickster.scoretest

import android.app.*
import android.content.Context
import android.content.Intent
import android.graphics.*
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.IBinder
import android.util.DisplayMetrics
import android.view.*
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.app.NotificationCompat
import java.io.File
import java.io.FileOutputStream

class ScreenCaptureService : Service() {
    companion object {
        var instance: ScreenCaptureService? = null
        var homeScore = 0
        var awayScore = 0
        var homeName = "HOME"
        var awayName = "AWAY"
        var matchStatus = "LIVE"
        var isRunning = false
    }

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var windowManager: WindowManager? = null
    private var overlayView: View? = null
    private var scoreTextView: TextView? = null
    private var statusTextView: TextView? = null
    private var screenWidth = 720
    private var screenHeight = 1280
    private var screenDensity = 320

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel("mickster_live", "Live Monitor", NotificationManager.IMPORTANCE_LOW)
            getSystemService(NotificationManager::class.java).createNotificationChannel(ch)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notif = NotificationCompat.Builder(this, "mickster_live")
            .setContentTitle("MICKSTER VAULT Live")
            .setContentText("Inasoma matokeo moja kwa moja...")
            .setSmallIcon(android.R.drawable.ic_media_play)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(101, notif, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(101, notif)
        }

        val rc = intent?.getIntExtra("resultCode", Activity.RESULT_CANCELED) ?: Activity.RESULT_CANCELED
        val data: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent?.getParcelableExtra("data", Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent?.getParcelableExtra("data")
        }

        homeName = intent?.getStringExtra("homeName") ?: "MICKSTER"
        awayName = intent?.getStringExtra("awayName") ?: "OPPONENT"
        homeScore = 0
        awayScore = 0
        matchStatus = "LIVE"

        if (rc == Activity.RESULT_OK && data != null) {
            val pm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            mediaProjection = pm.getMediaProjection(rc, data)
            val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
            val metrics = DisplayMetrics()
            @Suppress("DEPRECATION")
            wm.defaultDisplay.getRealMetrics(metrics)
            screenWidth = metrics.widthPixels / 2
            screenHeight = metrics.heightPixels / 2
            screenDensity = metrics.densityDpi

            imageReader = ImageReader.newInstance(screenWidth, screenHeight, PixelFormat.RGBA_8888, 2)
            virtualDisplay = mediaProjection?.createVirtualDisplay(
                "MicksterLive", screenWidth, screenHeight, screenDensity,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, imageReader?.surface, null, null
            )
            showFloatingOverlay()
            isRunning = true
        }
        return START_NOT_STICKY
    }

    private fun showFloatingOverlay() {
        windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY else @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
            type, WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE, PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            y = 40
        }

        val box = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(Color.parseColor("#E60A0E17"))
            setPadding(28, 14, 28, 14)
            gravity = Gravity.CENTER_VERTICAL
        }

        statusTextView = TextView(this).apply {
            text = "● LIVE  "
            setTextColor(Color.parseColor("#00E5FF"))
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
        }

        scoreTextView = TextView(this).apply {
            text = "$homeName  $homeScore - $awayScore  $awayName"
            setTextColor(Color.WHITE)
            textSize = 14f
            setTypeface(null, Typeface.BOLD)
        }

        box.addView(statusTextView)
        box.addView(scoreTextView)

        var ix = 0; var iy = 0; var tx = 0f; var ty = 0f
        box.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> { ix = params.x; iy = params.y; tx = e.rawX; ty = e.rawY; true }
                MotionEvent.ACTION_MOVE -> { params.x = ix + (e.rawX - tx).toInt(); params.y = iy + (e.rawY - ty).toInt(); windowManager?.updateViewLayout(overlayView, params); true }
                else -> false
            }
        }
        overlayView = box
        windowManager?.addView(overlayView, params)
    }

    fun updateScoreOverlay(h: Int, a: Int, st: String) {
        homeScore = h; awayScore = a; matchStatus = st
        scoreTextView?.post {
            statusTextView?.text = if (st == "FULL TIME") "✔ FT  " else "● LIVE  "
            statusTextView?.setTextColor(if (st == "FULL TIME") Color.GREEN else Color.parseColor("#00E5FF"))
            scoreTextView?.text = "$homeName  $homeScore - $awayScore  $awayName"
        }
    }

    fun captureCurrentFrame(): String? {
        val img = imageReader?.acquireLatestImage() ?: return null
        val p = img.planes[0]
        val rowPad = p.rowStride - p.pixelStride * screenWidth
        val bmp = Bitmap.createBitmap(screenWidth + rowPad / p.pixelStride, screenHeight, Bitmap.Config.ARGB_8888)
        bmp.copyPixelsFromBuffer(p.buffer)
        img.close()
        val crop = Bitmap.createBitmap(bmp, 0, 0, (screenWidth * 0.55).toInt(), (screenHeight * 0.28).toInt())
        val f = File(cacheDir, "live_${System.currentTimeMillis()}.jpg")
        FileOutputStream(f).use { crop.compress(Bitmap.CompressFormat.JPEG, 85, it) }
        return f.absolutePath
    }

    override fun onDestroy() {
        isRunning = false; instance = null
        if (overlayView != null) windowManager?.removeView(overlayView)
        virtualDisplay?.release(); imageReader?.close(); mediaProjection?.stop()
        super.onDestroy()
    }
}
