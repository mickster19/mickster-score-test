package com.mickster.scoretest

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.mickster.scoretest/screen"
    private val REQ = 1001
    private var pending: MethodChannel.Result? = null
    private var pHome = "MICKSTER"
    private var pAway = "OPPONENT"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkOverlayPermission" -> result.success(if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) Settings.canDrawOverlays(this) else true)
                "requestOverlayPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                        startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                    }
                    result.success(true)
                }
                "startMatch" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                        result.error("NO_OVERLAY", "Ruhusu Overlay kwanza!", null)
                        return@setMethodCallHandler
                    }
                    pHome = call.argument("home") ?: "MICKSTER"
                    pAway = call.argument("away") ?: "OPPONENT"
                    pending = result
                    val pm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                    startActivityForResult(pm.createScreenCaptureIntent(), REQ)
                }
                "grabFrame" -> result.success(ScreenCaptureService.instance?.captureCurrentFrame())
                "updateScore" -> {
                    ScreenCaptureService.instance?.updateScoreOverlay(call.argument("home") ?: 0, call.argument("away") ?: 0, call.argument("status") ?: "LIVE")
                    result.success(true)
                }

                "stopMatch" -> { stopService(Intent(this, ScreenCaptureService::class.java)); result.success(true) }
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ) {
            if (resultCode == Activity.RESULT_OK && data != null) {
                val i = Intent(this, ScreenCaptureService::class.java).apply {
                    putExtra("resultCode", resultCode); putExtra("data", data)
                    putExtra("homeName", pHome); putExtra("awayName", pAway)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
                pending?.success(true)
            } else pending?.success(false)
            pending = null
        }
    }
}
