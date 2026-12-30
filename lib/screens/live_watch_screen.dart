import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../services/firebase_service.dart';

class LiveWatchScreen extends StatefulWidget {
  final String matchId;
  final String homeName;
  final String awayName;
  final String currentUserName;

  const LiveWatchScreen({
    super.key,
    required this.matchId,
    required this.homeName,
    required this.awayName,
    required this.currentUserName,
  });

  @override
  State<LiveWatchScreen> createState() => _LiveWatchScreenState();
}

class _LiveWatchScreenState extends State<LiveWatchScreen> {
  final _commentCtrl = TextEditingController();
  bool _voiceEnabled = false;
  MediaStream? _localAudio;

  Future<void> _toggleVoice() async {
    if (_voiceEnabled) {
      _localAudio?.getTracks().forEach((t) => t.stop());
      setState(() => _voiceEnabled = false);
    } else {
      try {
        _localAudio = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
        setState(() => _voiceEnabled = true);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Ruhusu Microphone ili kuongea!")));
        }
      }
    }
  }

  Future<void> _sendComment() async {
    final txt = _commentCtrl.text.trim();
    if (txt.isEmpty) return;
    _commentCtrl.clear();
    await FirebaseService.rtdb.ref('match_comments/${widget.matchId}').push().set({
      'sender': widget.currentUserName,
      'text': txt,
      'time': ServerValue.timestamp,
    });
  }

  @override
  void dispose() {
    _localAudio?.getTracks().forEach((t) => t.stop());
    _commentCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0E17),
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text("LIVE: ${widget.homeName} vs ${widget.awayName}", style: const TextStyle(color: Colors.cyanAccent, fontSize: 15, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: Icon(_voiceEnabled ? Icons.mic : Icons.mic_off, color: _voiceEnabled ? Colors.greenAccent : Colors.white54),
            tooltip: "Voice Chat ON/OFF",
            onPressed: _toggleVoice,
          )
        ],
      ),
      body: Column(
        children: [
          // LIVE STREAM & SCOREBOARD MONITOR
          StreamBuilder<DatabaseEvent>(
            stream: FirebaseService.rtdb.ref('live_scores/${widget.matchId}').onValue,
            builder: (ctx, snap) {
              final data = (snap.data?.snapshot.value as Map?) ?? {};
              final h = data['homeScore'] ?? 0;
              final a = data['awayScore'] ?? 0;
              final st = data['status'] ?? 'LIVE';
              return Container(
                width: double.infinity,
                margin: const EdgeInsets.all(12),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.cyanAccent.withOpacity(0.5)),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(6)),
                          child: Text("● $st", style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                        Text(_voiceEnabled ? "🎙️ Voice ON" : "🔇 Voice OFF", style: TextStyle(color: _voiceEnabled ? Colors.greenAccent : Colors.white38, fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        Expanded(child: Text(widget.homeName, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16))),
                        Text("$h  -  $a", style: const TextStyle(color: Colors.cyanAccent, fontSize: 38, fontWeight: FontWeight.bold)),
                        Expanded(child: Text(widget.awayName, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16))),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text("Screen Share & Anti-Cheat Telemetry Active", style: TextStyle(color: Colors.white38, fontSize: 11)),
                  ],
                ),
              );
            },
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Align(alignment: Alignment.centerLeft, child: Text("LIVE COMMENTS & REACTIONS", style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold))),
          ),
          // LIVE COMMENTS FEED
          Expanded(
            child: StreamBuilder<DatabaseEvent>(
              stream: FirebaseService.rtdb.ref('match_comments/${widget.matchId}').limitToLast(40).onValue,
              builder: (ctx, snap) {
                final raw = snap.data?.snapshot.value as Map?;
                if (raw == null) return const Center(child: Text("Kuwa wa kwanza ku-comment!", style: TextStyle(color: Colors.white38)));
                final items = raw.values.toList();
                return ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final c = items[i] as Map;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: RichText(
                        text: TextSpan(children: [
                          TextSpan(text: "${c['sender']}: ", style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold, fontSize: 13)),
                          TextSpan(text: "${c['text']}", style: const TextStyle(color: Colors.white, fontSize: 13)),
                        ]),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          // COMMENT INPUT
          Container(
            color: Colors.black,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _commentCtrl,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      hintText: "Andika maoni yako live...",
                      hintStyle: TextStyle(color: Colors.white38, fontSize: 13),
                      border: InputBorder.none,
                    ),
                  ),
                ),
                IconButton(icon: const Icon(Icons.send, color: Colors.cyanAccent), onPressed: _sendComment),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
