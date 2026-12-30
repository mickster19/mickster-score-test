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
    try {
      final bool granted = await platform.invokeMethod('checkOverlayPermission');
      setState(() => _hasOverlayPerm = granted);
    } catch (_) {}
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
    } catch (e) {
      setState(() => _lastOcrLog = "Hitilafu: $e");
    }
  }

  Future<void> _stopMatch() async {
    _ocrTimer?.cancel();
    await platform.invokeMethod('stopMatch');
    setState(() {
      if (_activeMatchIndex != -1) _matches[_activeMatchIndex]["status"] = "FINISHED";
      _isMatchActive = false;
      _activeMatchIndex = -1;
      _lastOcrLog = "Mechi imesimamishwa.";
    });
  }

  Future<void> _scanScoreboard() async {
    if (!_isMatchActive || _activeMatchIndex == -1) return;
    try {
      final String? path = await platform.invokeMethod('grabFrame');
      if (path == null) return;
      final recognized = await _textRecognizer.processImage(InputImage.fromFilePath(path));
      final text = recognized.text.toUpperCase();
      setState(() {
        _lastOcrLog = text.replaceAll('\n', ' ').trim();
        if (_lastOcrLog.length > 70) _lastOcrLog = _lastOcrLog.substring(0, 70);
      });
      Match? m = RegExp(r'\b(\d{1,2})\s*[-:]\s*(\d{1,2})\b').firstMatch(text);
      if (m != null) {
        int h = int.parse(m.group(1)!);
        int a = int.parse(m.group(2)!);
        String st = (text.contains("FULL TIME") || text.contains("MATCH RESULT")) ? "FULL TIME" : "LIVE";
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
        title: const Text("MICKSTER VAULT LIVE", style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold)),
        actions: [IconButton(icon: Icon(_hasOverlayPerm ? Icons.verified_user : Icons.warning, color: Colors.orangeAccent), onPressed: _requestOverlay)],
      ),
      body: Column(children: [
        if (!_hasOverlayPerm)
          Container(
            color: Colors.orange.withOpacity(0.2),
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              const Expanded(child: Text("Bonyeza RUHUSU kuwasha Overlay juu ya eFootball.", style: TextStyle(color: Colors.orangeAccent, fontSize: 12))),
              ElevatedButton(onPressed: _requestOverlay, child: const Text("RUHUSU"))
            ]),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(14),
            itemCount: _matches.length,
            itemBuilder: (ctx, i) {
              final m = _matches[i];
              final live = _isMatchActive && _activeMatchIndex == i;
              return Card(
                color: const Color(0xFF131A2A),
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(children: [
                    Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text(m["id"], style: const TextStyle(color: Colors.white38)),
                      Text(m["status"], style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold)),
                    ]),
                    const SizedBox(height: 10),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                      Text(m["home"], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      Text("${m['hScore']} - ${m['aScore']}", style: const TextStyle(color: Colors.cyanAccent, fontSize: 24, fontWeight: FontWeight.bold)),
                      Text(m["away"], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    ]),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                        child: ElevatedButton(
                          onPressed: live ? _stopMatch : () => _startMatch(i),
                          style: ElevatedButton.styleFrom(backgroundColor: live ? Colors.red : Colors.cyanAccent, foregroundColor: Colors.black),
                          child: Text(live ? "STOP MATCH" : "START MATCH", style: const TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton(
                        onPressed: () => showDialog(context: context, builder: (_) => AlertDialog(backgroundColor: Colors.black, title: Text("${m['home']} vs ${m['away']}", style: const TextStyle(color: Colors.cyanAccent)), content: Text("Matokeo Live: ${m['hScore']} - ${m['aScore']}\nWatazamaji: ${m['viewers']}", style: const TextStyle(color: Colors.white)))),
                        child: const Text("WATCH", style: TextStyle(color: Colors.white)),
                      )
                    ])
                  ]),
                ),
              );
            },
          ),
        ),
        Container(width: double.infinity, color: Colors.black, padding: const EdgeInsets.all(8), child: Text("OCR: $_lastOcrLog", style: const TextStyle(color: Colors.white38, fontSize: 11))),
      ]),
    );
  }
}
