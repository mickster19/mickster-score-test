import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

void main() {
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: ScoreMonitorPage(),
  ));
}

class ScoreMonitorPage extends StatefulWidget {
  const ScoreMonitorPage({super.key});

  @override
  State<ScoreMonitorPage> createState() => _ScoreMonitorPageState();
}

class _ScoreMonitorPageState extends State<ScoreMonitorPage> {
  static const platform = MethodChannel('com.mickster.scoretest/screen');
  final _textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
  
  bool _isMonitoring = false;
  String _statusText = "Bonyeza Start, kisha fungua eFootball";
  String _detectedScore = "-- : --";
  String _rawDebug = "";
  Timer? _timer;

  Future<void> _toggleMonitor() async {
    if (_isMonitoring) {
      _timer?.cancel();
      await platform.invokeMethod('stopCapture');
      setState(() {
        _isMonitoring = false;
        _statusText = "Ufuatiliaji Umesimama";
      });
      return;
    }

    try {
      final bool granted = await platform.invokeMethod('startCapture');
      if (granted) {
        setState(() {
          _isMonitoring = true;
          _statusText = "Inasoma skrini kila sekunde 5... Fungua Game!";
        });

        _timer = Timer.periodic(const Duration(seconds: 5), (timer) async {
          await _captureAndRead();
        });
      }
    } on PlatformException catch (e) {
      setState(() {
        _statusText = "Hitilafu: ${e.message}";
      });
    }
  }

  Future<void> _captureAndRead() async {
    try {
      final String? imagePath = await platform.invokeMethod('grabFrame');
      if (imagePath == null) return;

      final inputImage = InputImage.fromFilePath(imagePath);
      final RecognizedText recognized = await _textRecognizer.processImage(inputImage);
      final String fullText = recognized.text.toUpperCase();

      setState(() {
        _rawDebug = fullText.length > 150 ? fullText.substring(0, 150) : fullText;
      });

      if (fullText.contains("FULL TIME") || fullText.contains("MATCH RESULT") || fullText.contains("FINAL")) {
        RegExp scoreRegex = RegExp(r'\b(\d{1,2})\s*[-:]\s*(\d{1,2})\b');
        Match? match = scoreRegex.firstMatch(fullText);

        if (match != null) {
          setState(() {
            _detectedScore = "${match.group(1)}  -  ${match.group(2)}";
            _statusText = "MECHI IMEISHA! Matokeo Yamepatikana!";
          });
        }
      }
      
      final file = File(imagePath);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    _textRecognizer.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0E17),
      appBar: AppBar(
        title: const Text("MICKSTER AUTO-SCORE TEST", style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.black,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(_statusText, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 16)),
            const SizedBox(height: 30),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 25, horizontal: 40),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.cyanAccent, width: 2),
              ),
              child: Text(_detectedScore, style: const TextStyle(color: Colors.white, fontSize: 48, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 30),
            ElevatedButton(
              onPressed: _toggleMonitor,
              style: ElevatedButton.styleFrom(
                backgroundColor: _isMonitoring ? Colors.redAccent : Colors.cyanAccent,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
              ),
              child: Text(_isMonitoring ? "STOP MONITOR" : "START MATCH MONITOR", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            const SizedBox(height: 25),
            Text("OCR Debug: $_rawDebug", style: const TextStyle(color: Colors.white38, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
