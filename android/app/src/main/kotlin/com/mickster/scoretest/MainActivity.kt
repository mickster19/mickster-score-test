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
    private val REQUEST_MEDIA_PROJECTION = 1001
    private var pendingResult: MethodChannel.Result? = null
    private var pendingHome = "MICKSTER"
    private var pendingAway = "OPPONENT"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkOverlayPermission" -> {

cd ~/mickster-score-test && python3 -c '
open("android/app/src/main/kotlin/com/mickster/scoretest/MainActivity.kt", "w").write("""package com.mickster.scoretest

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
    private val REQUEST_MEDIA_PROJECTION = 1001
    private var pendingResult: MethodChannel.Result? = null
    private var pendingHome = "MICKSTER"
    private var pendingAway = "OPPONENT"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkOverlayPermission" -> {
                    val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) Settings.canDrawOverlays(this) else true
                    result.success(granted)
                }
                "requestOverlayPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                        startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
                    }
                    result.success(true)
                }
                "startMatch" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                        result.error("NO_OVERLAY", "Ruhusu Display Over Other Apps kwanza!", null)
                        return@setMethodCallHandler
                    }
                    pendingHome = call.argument("home") ?: "MICKSTER"
                    pendingAway = call.argument("away") ?: "OPPONENT"
                    pendingResult = result
                    val pm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                    startActivityForResult(pm.createScreenCaptureIntent(), REQUEST_MEDIA_PROJECTION)
                }
                "grabFrame" -> result.success(ScreenCaptureService.instance?.captureCurrentFrame())
                "updateScore" -> {
                    ScreenCaptureService.instance?.updateScoreOverlay(
                        call.argument("home") ?: 0,
                        call.argument("away") ?: 0,
                        call.argument("status") ?: "LIVE"
                    )
                    result.success(true)
                }
                "stopMatch" -> {
                    stopService(Intent(this, ScreenCaptureService::class.java))
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_MEDIA_PROJECTION) {
            if (resultCode == Activity.RESULT_OK && data != null) {
                val i = Intent(this, ScreenCaptureService::class.java).apply {
                    putExtra("resultCode", resultCode)
                    putExtra("data", data)
                    putExtra("homeName", pendingHome)
                    putExtra("awayName", pendingAway)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
                pendingResult?.success(true)
            } else {
                pendingResult?.success(false)
            }
            pendingResult = null
        }
    }
}
""")
print("MAIN_ACTIVITY_OK")
'

cat << 'EOF' > lib/main.dart
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

void main() => runApp(const MaterialApp(debugShowCheckedModeBanner: false, home: MicksterLeagueHome()));

class MicksterLeagueHome extends StatefulWidget {
  const MicksterLeagueHome({super.key});
  @override
  State<MicksterLeagueHome> createState() => _MicksterLeagueHomeState();
}

class _MicksterLeagueHomeState extends State<MicksterLeagueHome> {
  static const platform = MethodChannel('com.mickster.scoretest/screen');
  final _textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

  bool _hasOverlayPerm = false;
  bool _isMatchActive = false;
  int _activeMatchIndex = -1;
  Timer? _ocrTimer;
  String _lastOcrLog = "Tayari kuanza mechi...";

  final List<Map<String, dynamic>> _matches = [
    {"id": "MV-01", "home": "MICKSTER", "away": "SIMBA_PRO", "hScore": 0, "aScore": 0, "status": "READY", "viewers": 142},
    {"id": "MV-02", "home": "YANGA_KING", "away": "AZAM_FC", "hScore": 2, "aScore": 1, "status": "LIVE 68'", "viewers": 89},
    {"id": "MV-03", "home": "ARSENAL_TZ", "away": "MBEYA_CITY", "hScore": 1, "aScore": 1, "status": "LIVE 42'", "viewers": 64},
  ];

  @override
  void initState() {
    super.initState();
    _checkPerms();
  }

  Future<void> _checkPerms() async {
    final bool granted = await platform.invokeMethod('checkOverlayPermission');
    setState(() => _hasOverlayPerm = granted);
  }

  Future<void> _requestOverlay() async {
    await platform.invokeMethod('requestOverlayPermission');
    await Future.delayed(const Duration(seconds: 2));
    _checkPerms();
  }

  Future<void> _startMatch(int index) async {
    await _checkPerms();
    if (!_hasOverlayPerm) {
      await _requestOverlay();
      return;
    }
    final match = _matches[index];
    try {
      final bool started = await platform.invokeMethod('startMatch', {"home": match["home"], "away": match["away"]});
      if (started) {
        setState(() {
          _isMatchActive = true;
          _activeMatchIndex = index;
          _matches[index]["status"] = "LIVE";
          _lastOcrLog = "Overlay imewaka! Fungua eFootball sasa.";
        });
        _ocrTimer?.cancel();
        _ocrTimer = Timer.periodic(const Duration(seconds: 3), (_) => _scanScoreboard());
      }
    } on PlatformException catch (e) {
      setState(() => _lastOcrLog = "Hitilafu: ${e.message}");
    }
  }

  Future<void> _stopMatch() async {
    _ocrTimer?.cancel();
    await platform.invokeMethod('stopMatch');
    setState(() {
      if (_activeMatchIndex != -1) _matches[_activeMatchIndex]["status"] = "FINISHED";
      _isMatchActive = false;
      _activeMatchIndex = -1;
      _lastOcrLog = "Mechi imesimamishwa na matokeo yamehifadhiwa.";
    });
  }

  Future<void> _scanScoreboard() async {
    if (!_isMatchActive || _activeMatchIndex == -1) return;
    try {
      final String? path = await platform.invokeMethod('grabFrame');
      if (path == null) return;
      final input = InputImage.fromFilePath(path);
      final recognized = await _textRecognizer.processImage(input);
      final text = recognized.text.toUpperCase();

      setState(() {
        _lastOcrLog = text.replaceAll('\n', ' ').trim();
        if (_lastOcrLog.length > 80) _lastOcrLog = _lastOcrLog.substring(0, 80);
      });

      RegExp scoreRegex = RegExp(r'\b(\d{1,2})\s*[-:]\s*(\d{1,2})\b');
      Match? m = scoreRegex.firstMatch(text);
      if (m != null) {
        int h = int.parse(m.group(1)!);
        int a = int.parse(m.group(2)!);
        bool isFullTime = text.contains("FULL TIME") || text.contains("MATCH RESULT") || text.contains("FINAL");
        String st = isFullTime ? "FULL TIME" : "LIVE";
        if (h <= 15 && a <= 15) {
          setState(() {
            _matches[_activeMatchIndex]["hScore"] = h;
            _matches[_activeMatchIndex]["aScore"] = a;
            _matches[_activeMatchIndex]["status"] = st;
          });
          await platform.invokeMethod('updateScore', {"home": h, "away": a, "status": st});
        }
      }
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  void _watchMatchDialog(Map<String, dynamic> match) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF111827),
        title: Text("LIVE: ${match['home']} vs ${match['away']}", style: const TextStyle(color: Colors.cyanAccent, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.live_tv, color: Colors.redAccent, size: 42),
            const SizedBox(height: 8),
            Text("${match['hScore']}  -  ${match['aScore']}", style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold)),
            Text("${match['viewers']} Watazamaji Live", style: const TextStyle(color: Colors.white54, fontSize: 12)),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text("FUNGA", style: TextStyle(color: Colors.cyanAccent)))],
      ),
    );
  }

  @override
  void dispose() {
    _ocrTimer?.cancel();
    _textRecognizer.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0E17),
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Row(children: [
          Icon(Icons.sports_esports, color: Colors.cyanAccent),
          SizedBox(width: 8),
          Text("MICKSTER VAULT LIVE", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
        ]),
        actions: [
          IconButton(
            icon: Icon(_hasOverlayPerm ? Icons.verified_user : Icons.warning_amber, color: _hasOverlayPerm ? Colors.greenAccent : Colors.orangeAccent),
            onPressed: _requestOverlay,
          )
        ],
      ),
      body: Column(
        children: [
          if (!_hasOverlayPerm)
            Container(
              color: Colors.orangeAccent.withOpacity(0.15),
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                const Expanded(child: Text("Ruhusu 'Overlay' ili kibao kionekane juu ya eFootball.", style: TextStyle(color: Colors.orangeAccent, fontSize: 12))),
                ElevatedButton(onPressed: _requestOverlay, style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black), child: const Text("RUHUSU"))
              ]),
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: _matches.length,
              itemBuilder: (context, index) {
                final m = _matches[index];
                final bool isThisLive = _isMatchActive && _activeMatchIndex == index;
                return Card(
                  color: const Color(0xFF131A2A),
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: isThisLive ? Colors.cyanAccent : Colors.white12)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(children: [
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Text(m["id"], style: const TextStyle(color: Colors.white38, fontSize: 12)),
                        Text(m["status"], style: TextStyle(color: m["status"].toString().contains("LIVE") ? Colors.redAccent : Colors.cyanAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                      ]),
                      const SizedBox(height: 12),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                        Expanded(child: Text(m["home"], textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                          decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(8)),
                          child: Text("${m['hScore']} - ${m['aScore']}", style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold, fontSize: 22)),
                        ),
                        Expanded(child: Text(m["away"], textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                      ]),
                      const SizedBox(height: 14),
                      Row(children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: isThisLive ? _stopMatch : () => _startMatch(index),
                            icon: Icon(isThisLive ? Icons.stop : Icons.play_arrow, size: 18),
                            label: Text(isThisLive ? "MALIZA MECHI" : "START MATCH", style: const TextStyle(fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(backgroundColor: isThisLive ? Colors.redAccent : Colors.cyanAccent, foregroundColor: isThisLive ? Colors.white : Colors.black),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: () => _watchMatchDialog(m),
                          icon: const Icon(Icons.visibility, size: 18, color: Colors.white70),
                          label: const Text("WATCH", style: TextStyle(color: Colors.white)),
                        ),
                      ])
                    ]),
                  ),

                );
              },
            ),
          ),
          Container(
            width: double.infinity,
            color: Colors.black,
            padding: const EdgeInsets.all(10),
            child: Text("AI OCR: $_lastOcrLog", style: const TextStyle(color: Colors.white38, fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}
