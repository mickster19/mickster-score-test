package com.mickster.scoretest

import android.app.*
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.*
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.*
import android.util.DisplayMetrics
import android.view.*
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.app.NotificationCompat
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions

class ScreenCaptureService : Service() {
    companion object {
        var instance: ScreenCaptureService? = null
        var homeScore = 0
        var awayScore = 0
        var homeName = "HOME"
        var awayName = "AWAY"
        var currentMatchId = ""
        var isScanning = false
        var isHalfTimeLogged = false
        var isFullTimeLogged = false
        var eventHistory = mutableListOf<Map<String, Any>>()
    }

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var windowManager: WindowManager? = null
    private var overlayView: View? = null
    private var scoreTv: TextView? = null
    private var eyeBtn: TextView? = null
    private var actionBtn: Button? = null
    private var isMinimized = false

    private var lastFrameHash: Int = 0
    private var identicalFramesCount: Int = 0

    private val handler = Handler(Looper.getMainLooper())
    private val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
    private var w = 1280
    private var h = 720
    private var dpi = 320

    private val scanTask = object : Runnable {
        override fun run() {
            if (isScanning) {
                scanScreenFrame()
                handler.postDelayed(this, 2000)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel("mv_esports", "MICKSTER ESPORTS Live", NotificationManager.IMPORTANCE_LOW)
            getSystemService(NotificationManager::class.java).createNotificationChannel(ch)
        }
        val notif = NotificationCompat.Builder(this, "mv_esports")
            .setContentTitle("MICKSTER ESPORTS Overlay")
            .setContentText("Gusa START ukiwa ndani ya eFootball")
            .setSmallIcon(android.R.drawable.ic_media_play)
            .build()

        // Anza kama dataSync foreground service kwanza ili isicrash kwenye Android 14/15 kabla ya MediaProjection
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(101, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(101, notif)
        }
        showFloatingBar()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        intent?.getStringExtra("matchId")?.let { if (it.isNotEmpty()) currentMatchId = it }
        intent?.getStringExtra("homeName")?.let { if (it.isNotEmpty()) homeName = it }
        intent?.getStringExtra("awayName")?.let { if (it.isNotEmpty()) awayName = it }
        if (!isScanning) scoreTv?.text = "$homeName $homeScore - $awayScore $awayName "

        val rc = intent?.getIntExtra("resultCode", Activity.RESULT_CANCELED) ?: Activity.RESULT_CANCELED
        val data: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent?.getParcelableExtra("data", Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent?.getParcelableExtra("data")
        }

        if (rc == Activity.RESULT_OK && data != null) {
            try {
                val notif = NotificationCompat.Builder(this, "mv_esports")
                    .setContentTitle("MICKSTER ESPORTS LIVE SCAN")
                    .setContentText("$homeName vs $awayName")
                    .setSmallIcon(android.R.drawable.ic_media_play)
                    .build()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    startForeground(101, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
                }
                val pm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                mediaProjection = pm.getMediaProjection(rc, data)
                startProjectionNow()
            } catch (e: Exception) {
                logEvent("ERROR", "MediaProjection error: ${e.message}")
            }
        }
        return START_NOT_STICKY
    }

    private fun logEvent(type: String, detail: String) {
        eventHistory.add(mapOf(
            "matchId" to currentMatchId, "type" to type,
            "homeScore" to homeScore, "awayScore" to awayScore,
            "detail" to detail, "time" to System.currentTimeMillis()
        ))
    }

    private fun startProjectionNow() {
        val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val metrics = DisplayMetrics()
        @Suppress("DEPRECATION")
        wm.defaultDisplay.getRealMetrics(metrics)
        w = metrics.widthPixels; h = metrics.heightPixels; dpi = metrics.densityDpi

        imageReader?.close(); virtualDisplay?.release()
        imageReader = ImageReader.newInstance(w, h, PixelFormat.RGBA_8888, 2)
        virtualDisplay = mediaProjection?.createVirtualDisplay(
            "MVScreen", w, h, dpi, DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, imageReader?.surface, null, null
        )

        homeScore = 0; awayScore = 0; isHalfTimeLogged = false; isFullTimeLogged = false; isScanning = true
        identicalFramesCount = 0
        logEvent("KICKOFF", "Mechi imeanza ($homeName vs $awayName)")

        scoreTv?.text = "● $homeName 0 - 0 $awayName "
        scoreTv?.setTextColor(Color.parseColor("#00E5FF"))
        actionBtn?.text = "FINISH"
        actionBtn?.setBackgroundColor(Color.RED)
        handler.removeCallbacks(scanTask)
        handler.postDelayed(scanTask, 1500)
    }

    private fun finishMatch() {
        if (isScanning && !isFullTimeLogged) logEvent("EARLY_FINISH", "Mechi imemalizwa mapema ($homeScore - $awayScore)")
        else logEvent("FULL_TIME", "Mechi imekamilika ($homeScore - $awayScore)")
        isScanning = false
        handler.removeCallbacks(scanTask)
        virtualDisplay?.release(); imageReader?.close(); mediaProjection?.stop(); mediaProjection = null
        scoreTv?.text = "✔ FT $homeName $homeScore - $awayScore $awayName "
        scoreTv?.setTextColor(Color.GREEN)
        actionBtn?.text = "START"
        actionBtn?.setBackgroundColor(Color.parseColor("#00E5FF"))
    }

    private fun showFloatingBar() {
        windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY else @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
            type, WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE, PixelFormat.TRANSLUCENT
        ).apply { gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL; y = 20 }

        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(Color.parseColor("#EE0A0E17"))
            setPadding(20, 10, 20, 10)
            gravity = Gravity.CENTER_VERTICAL
        }

        eyeBtn = TextView(this).apply {
            text = "👁️ "; textSize = 16f
            setOnClickListener {
                isMinimized = !isMinimized
                scoreTv?.visibility = if (isMinimized) View.GONE else View.VISIBLE
                actionBtn?.visibility = if (isMinimized) View.GONE else View.VISIBLE
                eyeBtn?.text = if (isMinimized) "👁️" else "👁️ "
            }
        }

        scoreTv = TextView(this).apply {
            text = "$homeName 0 - 0 $awayName "; setTextColor(Color.WHITE); textSize = 13f; setTypeface(null, Typeface.BOLD)
        }

        actionBtn = Button(this).apply {
            text = "START"; textSize = 11f; setTextColor(Color.BLACK); setBackgroundColor(Color.parseColor("#00E5FF"))
            setPadding(18, 4, 18, 4); minimumHeight = 0; minHeight = 0
            setOnClickListener {
                if (isScanning) finishMatch()
                else startActivity(Intent(this@ScreenCaptureService, PermissionBridgeActivity::class.java).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) })
            }
        }

        bar.addView(eyeBtn); bar.addView(scoreTv); bar.addView(actionBtn)

        var ix = 0; var iy = 0; var tx = 0f; var ty = 0f
        bar.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> { ix = params.x; iy = params.y; tx = e.rawX; ty = e.rawY; true }
                MotionEvent.ACTION_MOVE -> { params.x = ix + (e.rawX - tx).toInt(); params.y = iy + (e.rawY - ty).toInt(); windowManager?.updateViewLayout(overlayView, params); true }
                else -> false
            }
        }
        overlayView = bar
        windowManager?.addView(overlayView, params)
    }

    private fun scanScreenFrame() {
        val img = imageReader?.acquireLatestImage() ?: return
        try {
            val plane = img.planes[0]
            val pad = plane.rowStride - plane.pixelStride * w

            val bmp = Bitmap.createBitmap(w + pad / plane.pixelStride, h, Bitmap.Config.ARGB_8888)
            bmp.copyPixelsFromBuffer(plane.buffer)
            val fullBmp = Bitmap.createBitmap(bmp, 0, 0, w, h)

            val centerPixelHash = fullBmp.getPixel(w / 2, h / 2) + fullBmp.getPixel(w / 4, h / 4)
            if (centerPixelHash == lastFrameHash) {
                identicalFramesCount++
                if (identicalFramesCount == 12) {
                    logEvent("FREEZE_CHEAT", "Skrini imeganda au mchezaji ametoka nje ya game!")
                }
            } else {
                lastFrameHash = centerPixelHash
                identicalFramesCount = 0
            }

            recognizer.process(InputImage.fromBitmap(fullBmp, 0)).addOnSuccessListener { visionText ->
                val raw = visionText.text.uppercase().replace("\n", " ")
                if (raw.contains("DISCONNECT") || raw.contains("ABANDONED") || raw.contains("YOU WIN")) {
                    logEvent("DISCONNECT_CHEAT", "Mpinzani amekimbia mechi / mtandao umekatika!")
                }
                if (!isHalfTimeLogged && (raw.contains("HALF TIME") || raw.contains("1ST HALF"))) {
                    isHalfTimeLogged = true
                    logEvent("HALF_TIME", "Mapumziko ($homeScore - $awayScore)")
                }
                val cleaned = raw.replace(Regex("\\b([A-Z]{2,4})\\s+([O0-9IL]{1,2})\\s+([O0-9IL]{1,2})\\s+([A-Z]{2,4})\\b")) { m ->
                    val g1 = m.groupValues[2].replace("O", "0").replace("I", "1").replace("L", "1")
                    val g2 = m.groupValues[3].replace("O", "0").replace("I", "1").replace("L", "1")
                    "${m.groupValues[1]} $g1 $g2 ${m.groupValues[4]}"
                }
                val match = Regex("\\b[A-Z]{2,4}\\s+(\\d{1,2})\\s+(\\d{1,2})\\s+[A-Z]{2,4}\\b").find(cleaned)
                    ?: Regex("\\b(\\d{1,2})\\s*[-:]\\s*(\\d{1,2})\\b").find(cleaned)
                if (match != null) {
                    val g1 = match.groupValues[1].toIntOrNull() ?: 0
                    val g2 = match.groupValues[2].toIntOrNull() ?: 0
                    if (g1 <= 20 && g2 <= 20) {
                        if (g1 > homeScore) { homeScore = g1; logEvent("GOAL_HOME", "Goli la $homeName ($homeScore - $awayScore)") }
                        if (g2 > awayScore) { awayScore = g2; logEvent("GOAL_AWAY", "Goli la $awayName ($homeScore - $awayScore)") }
                        val ft = raw.contains("FULL TIME") || raw.contains("MATCH RESULT")
                        if (ft && !isFullTimeLogged) { isFullTimeLogged = true; logEvent("FULL_TIME", "Full Time ($homeScore - $awayScore)") }
                        scoreTv?.text = if (ft) "✔ FT $homeName $homeScore - $awayScore $awayName " else "● $homeName $homeScore - $awayScore $awayName "
                        if (ft) scoreTv?.setTextColor(Color.GREEN)
                    }
                }
            }
        } catch (_: Exception) {} finally { img.close() }
    }

    override fun onDestroy() {
        if (isScanning && !isFullTimeLogged) logEvent("DISCONNECT_CHEAT", "Overlay imefungwa katikati ya mechi!")
        isScanning = false; handler.removeCallbacks(scanTask)
        if (overlayView != null) windowManager?.removeView(overlayView)
        virtualDisplay?.release(); imageReader?.close(); mediaProjection?.stop()
        super.onDestroy()
    }
}
