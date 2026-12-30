import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

void main() => runApp(const MaterialApp(debugShowCheckedModeBanner: false, home: QuickScoreHome()));

class QuickScoreHome extends StatefulWidget {
  const QuickScoreHome({super.key});
  @override
  State<QuickScoreHome> createState() => _QuickScoreHomeState();
}

class _QuickScoreHomeState extends State<QuickScoreHome> {
  static const platform = MethodChannel('com.mickster.scoretest/screen');
  final _textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

  final _p1Ctrl = TextEditingController();
  final _p2Ctrl = TextEditingController();

  bool _hasOverlay = false;
  bool _isLive = false;
  int _hScore = 0;
  int _aScore = 0;
  String _status = "READY";
  String _debugOcr = "Gusa START, kisha fungua eFootball";
  Timer? _timer;

  String get _p1Name => _p1Ctrl.text.trim().isEmpty ? "Player 1" : _p1Ctrl.text.trim();
  String get _p2Name => _p2Ctrl.text.trim().isEmpty ? "Player 2" : _p2Ctrl.text.trim();

  @override
  void initState() {
    super.initState();
    _checkPerm();
  }

  Future<void> _checkPerm() async {
    try {
      final ok = await platform.invokeMethod('checkOverlayPermission');
      setState(() => _hasOverlay = ok == true);
    } catch (_) {}
  }

  Future<void> _askOverlay() async {
    await platform.invokeMethod('requestOverlayPermission');
    await Future.delayed(const Duration(seconds: 2));
    _checkPerm();
  }

  Future<void> _toggleStart() async {
    if (_isLive) {
      _timer?.cancel();
      await platform.invokeMethod('stopMatch');
      setState(() {
        _isLive = false;
        _status = "FINISHED";
        _debugOcr = "Mechi imesimamishwa.";
      });
      return;
    }

    await _checkPerm();
    if (!_hasOverlay) {
      await _askOverlay();
      return;
    }

    try {
      final ok = await platform.invokeMethod('startMatch', {"home": _p1Name, "away": _p2Name});
      if (ok == true) {
        setState(() {
          _isLive = true;
          _hScore = 0;
          _aScore = 0;
          _status = "LIVE";
          _debugOcr = "Inasoma ubao wa eFootball kila sekunde 2...";
        });
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 2), (_) => _readScore());
      }
    } catch (e) {
      setState(() => _debugOcr = "Error: $e");
    }
  }

  Future<void> _readScore() async {
    if (!_isLive) return;
    try {
      final String? path = await platform.invokeMethod('grabFrame');
      if (path == null) return;

      final rec = await _textRecognizer.processImage(InputImage.fromFilePath(path));
      final f = File(path);
      if (await f.exists()) await f.delete();

      String raw = rec.text.toUpperCase().replaceAll('\n', ' ').trim();
      if (raw.isEmpty) return;

      setState(() => _debugOcr = "Ubao: $raw");

      // Safisha herufi zinazofanana na namba kwenye ubao (mfano CAN O 1 ARS -> CAN 0 1 ARS)
      String clean = raw.replaceAllMapped(RegExp(r'\b([A-Z]{2,4})\s+([O0-9IL]{1,2})\s+([O0-9IL]{1,2})\s+([A-Z]{2,4})\b'), (m) {
        String g1 = m.group(2)!.replaceAll('O', '0').replaceAll('I', '1').replaceAll('L', '1');
        String g2 = m.group(3)!.replaceAll('O', '0').replaceAll('I', '1').replaceAll('L', '1');
        return "${m.group(1)} $g1 $g2 ${m.group(4)}";
      });

      Match? match = RegExp(r'\b[A-Z]{2,4}\s+(\d{1,2})\s+(\d{1,2})\s+[A-Z]{2,4}\b').firstMatch(clean) ??
          RegExp(r'\b(\d{1,2})\s*[-:]\s*(\d{1,2})\b').firstMatch(clean);

      if (match != null) {
        int h = int.parse(match.group(1)!);
        int a = int.parse(match.group(2)!);
        bool ft = raw.contains("FULL") || raw.contains("RESULT") || raw.contains("FINAL");
        String st = ft ? "FULL TIME" : "LIVE";

        if (h <= 20 && a <= 20 && (h != _hScore || a != _aScore || st != _status)) {
          setState(() {
            _hScore = h;
            _aScore = a;
            _status = st;
          });
          await platform.invokeMethod('updateScore', {"home": h, "away": a, "status": st});
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    _textRecognizer.close();
    _p1Ctrl.dispose();
    _p2Ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0E17),
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Text("MICKSTER AUTO-SCORE", style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: Icon(_hasOverlay ? Icons.check_circle : Icons.error, color: _hasOverlay ? Colors.greenAccent : Colors.orangeAccent),
            onPressed: _askOverlay,
          )
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (!_hasOverlay)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: ElevatedButton.icon(
                  onPressed: _askOverlay,
                  icon: const Icon(Icons.layers),
                  label: const Text("RUHUSU OVERLAY KWANZA"),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _p1Ctrl,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: "Player 1 (Optional)",
                      hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                      filled: true,
                      fillColor: const Color(0xFF131A2A),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Text("VS", style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold)),
                ),
                Expanded(
                  child: TextField(
                    controller: _p2Ctrl,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: "Player 2 (Optional)",
                      hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                      filled: true,
                      fillColor: const Color(0xFF131A2A),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 28),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFF131A2A),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: _isLive ? Colors.cyanAccent : Colors.white12, width: 2),
              ),
              child: Column(
                children: [
                  Text(_status, style: TextStyle(color: _isLive ? Colors.redAccent : Colors.cyanAccent, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Text(_p1Name, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                      Text("$_hScore  -  $_aScore", style: const TextStyle(color: Colors.cyanAccent, fontSize: 40, fontWeight: FontWeight.bold)),
                      Text(_p2Name, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 30),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: ElevatedButton.icon(
                onPressed: _toggleStart,
                icon: Icon(_isLive ? Icons.stop : Icons.play_arrow, size: 28),
                label: Text(_isLive ? "STOP MATCH" : "START", style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isLive ? Colors.redAccent : Colors.cyanAccent,
                  foregroundColor: _isLive ? Colors.white : Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(_debugOcr, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
