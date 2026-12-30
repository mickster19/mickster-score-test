package com.mickster.scoretest

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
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
