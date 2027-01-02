package com.mickster.scoretest

import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import android.os.Bundle
import android.util.Log
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val recognizer by lazy { TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS) }

    // Kata sehemu ya picha (asilimia) na uikuze ili namba moja moja zisomeke
    private fun ocr(b: Bitmap, x: Float, y: Float, w: Float, h: Float, done: (Text?) -> Unit) {
        val c = Bitmap.createBitmap(b, (b.width * x).toInt(), (b.height * y).toInt(), (b.width * w).toInt(), (b.height * h).toInt())
        val big = Bitmap.createScaledBitmap(c, c.width * 2, c.height * 2, true)
        recognizer.process(InputImage.fromBitmap(big, 0))
            .addOnSuccessListener { done(it) }
            .addOnFailureListener { done(null) }
    }

    private fun words(t: Text) = t.textBlocks.flatMap { it.lines }.flatMap { it.elements }
        .mapNotNull { e -> e.boundingBox?.let { e.text.uppercase() to it } }.sortedBy { it.second.left }

    private fun digits(list: List<String>): List<Int> = list
        .map { it.replace(Regex("[OQD]"), "0").replace(Regex("[IL|]"), "1").replace("Z", "2") }
        .filter { it.matches(Regex("[0-9]{1,2}")) }
        .let { d -> if (d.size == 1 && d[0].length == 2) listOf(d[0].substring(0, 1), d[0].substring(1)) else d }
        .map { it.toInt() }

    // Inarudisha "home,away,FT|LIVE", au "?maandishi" kama haijasomeka
    private fun readStrips(bmp: Bitmap, result: MethodChannel.Result) {
        ocr(bmp, 0.15f, 0.15f, 0.70f, 0.17f) { mid ->
            val text = mid?.text?.uppercase() ?: ""
            val full = text.contains("FULL TIME")
            if (mid != null && (full || text.contains("HALF TIME"))) {
                val label = mid.textBlocks.flatMap { it.lines }.first { it.text.uppercase().contains(" TIME") }.boundingBox!!
                val width = bmp.width * 0.70f * 2
                val row = digits(words(mid).filter {
                    it.second.exactCenterY() < label.top && it.second.exactCenterX() > width * 0.33f && it.second.exactCenterX() < width * 0.67f
                }.map { it.first })
                result.success(if (row.size == 2) "${row[0]},${row[1]},${if (full) "FT" else "LIVE"}" else "?$text")
            } else {
                ocr(bmp, 0f, 0f, 0.36f, 0.12f) { top ->
                    val w = if (top == null) emptyList() else words(top)
                    val teams = w.filter { it.first.matches(Regex("[A-Z]{3}")) }
                    val goals = if (teams.size < 2) emptyList() else digits(w.filter {
                        it.second.left > teams[0].second.left && it.second.left < teams[1].second.left && it != teams[0]
                    }.map { it.first })
                    result.success(if (goals.size == 2) "${goals[0]},${goals[1]},LIVE" else "?${top?.text ?: ""}")
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val prefs = getSharedPreferences("crash", Context.MODE_PRIVATE)
        val old = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            prefs.edit().putString("log", Log.getStackTraceString(e).take(8000)).commit()
            old?.uncaughtException(t, e)
        }
        super.onCreate(savedInstanceState)
        prefs.getString("log", null)?.let { log ->
            AlertDialog.Builder(this)
                .setTitle("Crash iliyopita")
                .setMessage(log)
                .setPositiveButton("COPY") { _, _ ->
                    val cb = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                    cb.setPrimaryClip(ClipData.newPlainText("crash", log))
                    prefs.edit().remove("log").apply()
                }
                .show()
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mickster.scoretest/screen").setMethodCallHandler { call, result ->
            when (call.method) {
                "launchMatchOverlay" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                        startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                        result.success(false)
                    } else {
                        val i = Intent(this, ScreenCaptureService::class.java).apply {
                            putExtra("matchId", call.argument<String>("matchId") ?: "")
                            putExtra("homeName", call.argument<String>("home") ?: "HOME")
                            putExtra("awayName", call.argument<String>("away") ?: "AWAY")
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
                        result.success(true)
                    }
                }
                "startShare" -> {
                    val i = Intent(this, ShareService::class.java)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
                    android.os.Handler(mainLooper).postDelayed({ result.success(ShareService.ready) }, 1000)
                }
                "readScore" -> {
                    val bytes = call.arguments as ByteArray
                    val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                    if (bmp == null) {
                        result.success("")
                    } else {
                        readStrips(bmp, result)
                    }
                }
                "ensureOverlay" -> {
                    val ok = Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(this)
                    if (!ok) startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                    result.success(ok)
                }
                "overlay" -> {
                    ShareService.showScore(call.arguments as String)
                    result.success(ShareService.finishRequested)
                    ShareService.finishRequested = false
                }
                "openGame" -> {
                    try {
                        startActivity(Intent(Intent.ACTION_MAIN)
                            .addCategory(Intent.CATEGORY_LAUNCHER)
                            .setPackage("jp.konami.pesam")
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "stopShare" -> {
                    stopService(Intent(this, ShareService::class.java))
                    result.success(true)
                }
                "syncOverlayEvents" -> {
                    val events = ArrayList(ScreenCaptureService.eventHistory)
                    ScreenCaptureService.eventHistory.clear()
                    result.success(mapOf(
                        "homeScore" to ScreenCaptureService.homeScore,
                        "awayScore" to ScreenCaptureService.awayScore,
                        "isScanning" to ScreenCaptureService.isScanning,
                        "isFullTime" to ScreenCaptureService.isFullTimeLogged,
                        "events" to events
                    ))
                }
                "hideOverlay" -> {
                    stopService(Intent(this, ScreenCaptureService::class.java))
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }
}
