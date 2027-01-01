package com.mickster.scoretest

import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.Log
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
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
