import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../services/firebase_service.dart';
import '../services/league_service.dart';

class LiveWatchScreen extends StatefulWidget {
  final String matchId;
  final String homeName;
  final String awayName;
  final String currentUserName;
  final bool isHost;

  const LiveWatchScreen({
    super.key,
    required this.matchId,
    required this.homeName,
    required this.awayName,
    required this.currentUserName,
    this.isHost = false,
  });

  @override
  State<LiveWatchScreen> createState() => _LiveWatchScreenState();
}

class _LiveWatchScreenState extends State<LiveWatchScreen> with WidgetsBindingObserver {
  final _commentCtrl = TextEditingController();
  bool _voiceEnabled = false;
  MediaStream? _localAudio;

  static const _native = MethodChannel('com.mickster.scoretest/screen');
  static const _turnUser = '191b54f205ae28aeb3f9e0c7';
  static const _turnPass = 'vnYS0zQ/phNzEPVf';
  static const _ice = {'iceServers': [
    {'urls': 'stun:stun.relay.metered.ca:80'},
    {'urls': 'turn:global.relay.metered.ca:80', 'username': _turnUser, 'credential': _turnPass},
    {'urls': 'turn:global.relay.metered.ca:80?transport=tcp', 'username': _turnUser, 'credential': _turnPass},
    {'urls': 'turn:global.relay.metered.ca:443', 'username': _turnUser, 'credential': _turnPass},
    {'urls': 'turns:global.relay.metered.ca:443?transport=tcp', 'username': _turnUser, 'credential': _turnPass},
  ]};
  final _renderer = RTCVideoRenderer();
  final _peers = <String, RTCPeerConnection>{};
  final _subs = <StreamSubscription>[];
  MediaStream? _screen;
  String _status = 'Inaunganisha...';
  late final DatabaseReference _room = FirebaseService.rtdb.ref('live_rtc/${widget.matchId}');
  DatabaseReference? _me;
  Timer? _ocr;
  bool _busy = false, _saving = false;
  int _h = 0, _a = 0;
  String _last = '';

  bool _inApp = true;

  // Watazamaji hawaioni app yetu: video inazimwa ukiwa ndani ya MV eSports
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _inApp = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    _screen?.getVideoTracks().forEach((t) => t.enabled = !_inApp);
  }

  Future<void> _readScore() async {
    if (_busy || _saving || _screen == null) return;
    _busy = true;
    try {
      if (await _native.invokeMethod('overlay', '$_h - $_a') == true) {
        await _submit(_h, _a);
        return;
      }
      if (_inApp) return;
      final frame = await _screen!.getVideoTracks().first.captureFrame();
      final seen = await _native.invokeMethod<String>('readScore', frame.asUint8List()) ?? '';
      final p = seen.split(',');
      // Goli moja jipya linakubaliwa mara moja; mengine lazima yaonekane mara mbili
      final oneGoal = p.length == 3 && p[2] == 'LIVE' && (int.parse(p[0]) - _h) + (int.parse(p[1]) - _a) == 1 &&
          int.parse(p[0]) >= _h && int.parse(p[1]) >= _a;
      if (p.length == 3 && (seen == _last || oneGoal)) {
        final h = int.parse(p[0]), a = int.parse(p[1]);
        if (p[2] == 'FT') {
          _h = h;
          _a = a;
          await _submit(h, a);
        } else if (h >= _h && a >= _a) {
          _h = h;
          _a = a;
          await FirebaseService.rtdb.ref('live_scores/${widget.matchId}').set({'homeScore': h, 'awayScore': a, 'status': 'LIVE'});
          _say('UKO LIVE. Score iliyosomwa: $h - $a');
        }
      }
      _last = seen;
    } catch (e) {
      _say('Score haisomeki: $e');
    } finally {
      _busy = false;
    }
  }

  Future<void> _finishMatch() async {
    var h = _h, a = _a;
    Widget row(String name, int v, void Function(int) change) => Row(children: [
          Expanded(child: Text(name)),
          IconButton(icon: const Icon(Icons.remove), onPressed: v > 0 ? () => change(v - 1) : null),
          Text('$v', style: const TextStyle(fontSize: 22)),
          IconButton(icon: const Icon(Icons.add), onPressed: () => change(v + 1)),
        ]);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Thibitisha matokeo'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            row(widget.homeName, h, (v) => set(() => h = v)),
            row(widget.awayName, a, (v) => set(() => a = v)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('RUDI')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('TUMA')),
          ],
        ),
      ),
    );
    if (ok == true) await _submit(h, a);
  }

  Future<void> _submit(int h, int a) async {
    if (_saving) return;
    _saving = true;
    try {
      final snap = await FirebaseService.db.collection('matches').doc(widget.matchId).get();
      final d = snap.data()!;
      if (d['status'] != 'FULL_TIME') {
        await LeagueService.finalizeMatchResult(widget.matchId, d['league_id'], d['home_id'], d['away_id'], h, a);
        await FirebaseService.rtdb.ref('live_scores/${widget.matchId}').set({'homeScore': h, 'awayScore': a, 'status': 'FULL_TIME'});
        await FirebaseService.db.collection('anti_cheat_logs').add({
          'matchId': widget.matchId, 'type': 'FULL_TIME', 'detail': 'Iliyosomwa $_h-$_a, iliyotumwa $h-$a',
          'time': DateTime.now().millisecondsSinceEpoch,
        });
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _saving = false;
      _say('Imeshindikana kutuma matokeo: $e');
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  void _say(String s) { if (mounted) setState(() => _status = s); }

  Future<void> _start() async {
    try {
      await _renderer.initialize();
      widget.isHost ? await _startHost() : await _startViewer();
    } catch (e) {
      _say('Imeshindikana: $e');
    }
  }

  Future<void> _startHost() async {
    if (await _native.invokeMethod('ensureOverlay') != true) {
      return _say('Ruhusu "Display over other apps", rudi, kisha bonyeza START MATCH tena.');
    }
    if (!await Helper.requestCapturePermission()) return _say('Hujaruhusu screen share.');
    if (await _native.invokeMethod('startShare') != true) return _say('Service ya share haikuanza.');
    _screen = await navigator.mediaDevices.getDisplayMedia({'video': true, 'audio': false});
    _screen!.getVideoTracks().forEach((t) => t.enabled = false);
    await _room.remove();
    await _room.onDisconnect().remove();
    await _room.child('host').set(true);
    _subs.add(_room.child('viewers').onChildAdded.listen((e) => _offerTo(e.snapshot.key!)));
    _say('UKO LIVE. Usifunge ukurasa huu.');
    _ocr = Timer.periodic(const Duration(milliseconds: 1500), (_) => _readScore());
    if (await _native.invokeMethod('openGame') != true) {
      _say('UKO LIVE. Fungua eFootball mwenyewe.');
    }
  }

  void _sendIce(RTCPeerConnection pc, DatabaseReference ref) {
    pc.onIceCandidate = (c) => ref.push().set(c.toMap());
  }

  void _listenIce(RTCPeerConnection pc, DatabaseReference ref) {
    _subs.add(ref.onChildAdded.listen((e) {
      final c = e.snapshot.value as Map;
      pc.addCandidate(RTCIceCandidate(c['candidate'], c['sdpMid'], c['sdpMLineIndex']));
    }));
  }

  Future<void> _offerTo(String id) async {
    final ref = _room.child('viewers/$id');
    final pc = await createPeerConnection(_ice);
    _peers[id] = pc;
    for (final t in _screen!.getTracks()) { await pc.addTrack(t, _screen!); }
    _sendIce(pc, ref.child('hostIce'));
    final offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await ref.child('offer').set(offer.toMap());
    var answered = false;
    _subs.add(ref.child('answer').onValue.listen((e) async {
      final a = e.snapshot.value as Map?;
      if (a == null || answered) return;
      answered = true;
      await pc.setRemoteDescription(RTCSessionDescription(a['sdp'], a['type']));
      _listenIce(pc, ref.child('viewerIce'));
    }));
  }

  Future<void> _startViewer() async {
    _say('Inasubiri video ya mchezaji...');
    _me = _room.child('viewers').push();
    final pc = await createPeerConnection(_ice);
    _peers['host'] = pc;
    pc.onTrack = (e) {
      if (e.streams.isEmpty || !mounted) return;
      setState(() { _renderer.srcObject = e.streams.first; _status = ''; });
    };
    pc.onConnectionState = (s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) _say('Video imeshindikana. Jaribu WATCH tena.');
    };
    _sendIce(pc, _me!.child('viewerIce'));
    await _me!.onDisconnect().remove();
    await _me!.set({'name': widget.currentUserName});
    var offered = false;
    _subs.add(_me!.child('offer').onValue.listen((e) async {
      final o = e.snapshot.value as Map?;
      if (o == null || offered) return;
      offered = true;
      await pc.setRemoteDescription(RTCSessionDescription(o['sdp'], o['type']));
      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      await _me!.child('answer').set(answer.toMap());
      _listenIce(pc, _me!.child('hostIce'));
    }));
  }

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
    WidgetsBinding.instance.removeObserver(this);
    _ocr?.cancel();
    for (final s in _subs) { s.cancel(); }
    for (final p in _peers.values) { p.close(); }
    _renderer.srcObject = null;
    _renderer.dispose();
    _me?.remove();
    if (widget.isHost) {
      _screen?.getTracks().forEach((t) => t.stop());
      _room.remove();
      _native.invokeMethod('stopShare');
    }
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
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              color: Colors.black,
              alignment: Alignment.center,
              child: !widget.isHost && _status.isEmpty
                  ? RTCVideoView(_renderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain)
                  : Text(_status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            ),
          ),
          if (widget.isHost)
            ElevatedButton.icon(
              onPressed: _finishMatch,
              icon: const Icon(Icons.flag),
              label: const Text('MALIZA MECHI'),
            ),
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
