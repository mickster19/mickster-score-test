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

    // Inarudisha "home,away,FT" au "home,away,LIVE"; tupu kama haijasomeka
    private fun parseScore(text: Text, w: Int, h: Int): String {
        val words = text.textBlocks.flatMap { it.lines }.flatMap { it.elements }
            .mapNotNull { e -> e.boundingBox?.let { e.text.uppercase() to it } }
        fun number(t: String) = if (t.matches(Regex("[0-9O]{1,2}"))) t.replace("O", "0").toInt() else null

        val line = text.textBlocks.flatMap { it.lines }.firstOrNull {
            val t = it.text.uppercase()
            t.contains("FULL TIME") || t.contains("HALF TIME")
        }
        val label = line?.boundingBox
        if (label != null) {
            val row = words.filter {
                val y = it.second.exactCenterY()
                y < label.top && y > label.top - h * 0.10f && it.second.exactCenterX() > w * 0.38f && it.second.exactCenterX() < w * 0.62f
            }.sortedBy { it.second.left }.mapNotNull { number(it.first) }
            val state = if (line.text.uppercase().contains("FULL TIME")) "FT" else "LIVE"
            return if (row.size == 2) "${row[0]},${row[1]},$state" else ""
        }

        val top = words.filter { it.second.exactCenterY() < h * 0.12f && it.second.exactCenterX() < w * 0.40f }
            .sortedBy { it.second.left }
        val teams = top.filter { it.first.matches(Regex("[A-Z]{3}")) }
        if (teams.size < 2) return ""
        val goals = top.filter { it.second.left > teams[0].second.left && it.second.left < teams[1].second.left }
            .mapNotNull { number(it.first) }
        return if (goals.size == 2) "${goals[0]},${goals[1]},LIVE" else ""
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
                        recognizer.process(InputImage.fromBitmap(bmp, 0))
                            .addOnSuccessListener { result.success(parseScore(it, bmp.width, bmp.height)) }
                            .addOnFailureListener { result.success("") }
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
