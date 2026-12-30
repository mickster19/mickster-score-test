import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:share_plus/share_plus.dart';
import 'package:confetti/confetti.dart';
import 'services/firebase_service.dart';
import 'services/league_service.dart';
import 'screens/auth_and_admin.dart';
import 'screens/live_watch_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseService.init();
  runApp(const MicksterEsportsApp());
}

class MicksterEsportsApp extends StatelessWidget {
  const MicksterEsportsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'MICKSTER ESPORTS',
      theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: const Color(0xFF0A0E17)),
      home: AuthScreen(
        onPlayerLogin: (uid, name) => PlayerDashboard(uid: uid, gamerName: name),
      ),
    );
  }
}

class PlayerDashboard extends StatefulWidget {
  final String uid;
  final String gamerName;
  const PlayerDashboard({super.key, required this.uid, required this.gamerName});

  @override
  State<PlayerDashboard> createState() => _PlayerDashboardState();
}

class _PlayerDashboardState extends State<PlayerDashboard> {
  static const platform = MethodChannel('com.mickster.scoretest/screen');
  Timer? _syncTimer;
  String? _activeMatchId;
  Map<String, dynamic>? _activeMatchData;
  late ConfettiController _confetti;

  @override
  void initState() {
    super.initState();
    _confetti = ConfettiController(duration: const Duration(seconds: 4));
    _syncTimer = Timer.periodic(const Duration(seconds: 3), (_) => _syncOverlayToFirebase());
  }

  Future<void> _syncOverlayToFirebase() async {
    if (_activeMatchId == null || _activeMatchData == null) return;
    try {
      final res = await platform.invokeMethod('syncOverlayEvents');
      if (res is Map) {
        int h = res['homeScore'] ?? 0;
        int a = res['awayScore'] ?? 0;
        bool ft = res['isFullTime'] == true;
        List events = res['events'] ?? [];

        await FirebaseService.rtdb.ref('live_scores/$_activeMatchId').set({
          'homeScore': h,
          'awayScore': a,
          'status': ft ? 'FULL_TIME' : 'LIVE',
        });

        for (var ev in events) {
          await FirebaseService.db.collection('anti_cheat_logs').add(Map<String, dynamic>.from(ev));
        }

        if (ft) {
          final m = _activeMatchData!;
          _activeMatchId = null;
          await LeagueService.finalizeMatchResult(m['id'], m['league_id'], m['home_id'], m['away_id'], h, a);
        }
      }
    } catch (_) {}
  }

  Future<void> _startHomeMatch(String matchId, Map<String, dynamic> m) async {
    final ok = await platform.invokeMethod('launchMatchOverlay', {
      'matchId': matchId,
      'home': m['home_name'],
      'away': m['away_name'],
    });
    if (ok == true) {
      setState(() {
        _activeMatchId = matchId;
        _activeMatchData = {...m, 'id': matchId};
      });
      await FirebaseService.db.collection('matches').doc(matchId).update({'status': 'LIVE'});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Overlay Imewaka! Fungua eFootball na uguse START juu ya skrini.")));
      }
    }
  }

  void _showCreateLeagueDialog() {
    final nameCtrl = TextEditingController();
    int maxP = 8;
    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: const Color(0xFF131A2A),
          title: const Text("ANZISHA LIGI MPYA", style: TextStyle(color: Colors.cyanAccent, fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(hintText: "Jina la Ligi (mfano: MBEYA CUP)")),
              const SizedBox(height: 14),
              DropdownButton<int>(
                value: maxP,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: 8, child: Text("Wachezaji 8 (8 Players)")),
                  DropdownMenuItem(value: 16, child: Text("Wachezaji 16 (16 Players)")),
                ],
                onChanged: (v) => setS(() => maxP = v ?? 8),
              ),
              const Text("Ligi itafutika yenyewe baada ya siku 7 ikiwa haijaisha.", style: TextStyle(color: Colors.white38, fontSize: 11)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("GHAIRI")),
            ElevatedButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                final code = await LeagueService.createLeague(nameCtrl.text.trim(), maxP, widget.uid, widget.gamerName);
                if (ctx.mounted) Navigator.pop(ctx);
                Share.share("Jiunge na ligi yangu ya ${nameCtrl.text.trim()} kwenye MICKSTER ESPORTS! Tumia Code: $code");
              },
              child: const Text("UNDA LIGI"),
            ),
          ],
        ),
      ),
    );
  }

  void _showJoinLeagueDialog() {
    final codeCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131A2A),
        title: const Text("JIUNGE NA LIGI (CODE)", style: TextStyle(color: Colors.cyanAccent, fontSize: 16)),
        content: TextField(controller: codeCtrl, decoration: const InputDecoration(hintText: "Weka Invite Code (mfano: MV-8492)")),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("GHAIRI")),
          ElevatedButton(
            onPressed: () async {
              final msg = await LeagueService.joinLeague(codeCtrl.text, widget.uid, widget.gamerName);
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg == "OK" ? "Umejiunga kikamilifu!" : msg)));
            },
            child: const Text("JIUNGE"),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _confetti.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Stack(
        children: [
          Scaffold(
            appBar: AppBar(
              backgroundColor: Colors.black,
              title: Text("MICKSTER ESPORTS • ${widget.gamerName}", style: const TextStyle(color: Colors.cyanAccent, fontSize: 15, fontWeight: FontWeight.bold)),
              actions: [
                IconButton(icon: const Icon(Icons.add_circle, color: Colors.cyanAccent), tooltip: "Unda Ligi", onPressed: _showCreateLeagueDialog),
                IconButton(icon: const Icon(Icons.group_add, color: Colors.greenAccent), tooltip: "Jiunge na Code", onPressed: _showJoinLeagueDialog),
              ],
              bottom: const TabBar(
                indicatorColor: Colors.cyanAccent,
                tabs: [Tab(text: "LIGI & FIXTURES"), Tab(text: "LIVE & OPPONENTS"), Tab(text: "MABINGWA 🏆")],
              ),
            ),
            body: TabBarView(
              children: [
                // TAB 1: LIGI ZANGU, STANDINGS & FIXTURES
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseService.db.collection('leagues').where('players', arrayContains: widget.uid).snapshots(),
                  builder: (ctx, snap) {
                    if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                    final leagues = snap.data!.docs;
                    if (leagues.isEmpty) {
                      return Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Text("Huna ligi bado. Unda au jiunge na Code!", style: TextStyle(color: Colors.white54)),
                            const SizedBox(height: 12),
                            ElevatedButton(onPressed: _showCreateLeagueDialog, child: const Text("ANZISHA LIGI (8 / 16)")),
                          ],
                        ),
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: leagues.length,
                      itemBuilder: (_, i) {
                        final l = leagues[i].data() as Map<String, dynamic>;
                        final lId = leagues[i].id;
                        return Card(
                          color: const Color(0xFF131A2A),
                          margin: const EdgeInsets.only(bottom: 14),
                          child: ExpansionTile(
                            title: Text("${l['name']} [${l['invite_code']}]", style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold)),
                            subtitle: Text("Wachezaji: ${(l['players'] as List).length}/${l['max_players']} • ${l['status']}", style: const TextStyle(color: Colors.white54, fontSize: 12)),
                            trailing: IconButton(
                              icon: const Icon(Icons.share, color: Colors.white70),
                              onPressed: () => Share.share("Jiunge na ${l['name']} kwenye MICKSTER ESPORTS! Code: ${l['invite_code']}"),
                            ),
                            children: [
                              // STANDINGS MINI-TABLE
                              StreamBuilder<QuerySnapshot>(
                                stream: FirebaseService.db.collection('leagues').doc(lId).collection('standings').orderBy('points', descending: true).snapshots(),

                                builder: (_, stSnap) {
                                  if (!stSnap.hasData) return const SizedBox();
                                  return Column(
                                    children: [
                                      const Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Text("MSIMAMO (STANDINGS)", style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 12)),
                                      ),
                                      ...stSnap.data!.docs.asMap().entries.map((e) {
                                        final row = e.value.data() as Map<String, dynamic>;
                                        return ListTile(
                                          dense: true,
                                          leading: Text("#${e.key + 1}", style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold)),
                                          title: Text(row['gamerName'], style: const TextStyle(color: Colors.white)),
                                          trailing: Text("P:${row['played']}  GD:${(row['gf'] ?? 0) - (row['ga'] ?? 0)}  PTS:${row['points']}", style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                        );
                                      }),
                                    ],
                                  );
                                },
                              ),
                              StreamBuilder<QuerySnapshot>(
                                stream: FirebaseService.db.collection('matches').where('league_id', isEqualTo: lId).snapshots(),
                                builder: (_, mSnap) {
                                  if (!mSnap.hasData) return const SizedBox();
                                  return Column(
                                    children: [
                                      const Divider(),
                                      const Text("RATIBA YA MECHI (FIXTURES)", style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold, fontSize: 12)),
                                      ...mSnap.data!.docs.map((mDoc) {
                                        final m = mDoc.data() as Map<String, dynamic>;
                                        final bool isHome = m['home_id'] == widget.uid;
                                        return ListTile(
                                          title: Text("${m['home_name']}  ${m['home_score']} - ${m['away_score']}  ${m['away_name']}", style: const TextStyle(color: Colors.white, fontSize: 13)),
                                          subtitle: Text(m['status'], style: const TextStyle(color: Colors.white38, fontSize: 11)),
                                          trailing: isHome && m['status'] != 'FULL_TIME'
                                              ? ElevatedButton(
                                                  onPressed: () => _startHomeMatch(mDoc.id, m),
                                                  style: ElevatedButton.styleFrom(backgroundColor: Colors.cyanAccent, foregroundColor: Colors.black),
                                                  child: const Text("START MATCH", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                                )
                                              : OutlinedButton(
                                                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LiveWatchScreen(matchId: mDoc.id, homeName: m['home_name'], awayName: m['away_name'], currentUserName: widget.gamerName))),
                                                  child: const Text("WATCH", style: TextStyle(fontSize: 11)),
                                                ),
                                        );
                                      }),
                                    ],
                                  );
                                },
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),

                ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    const Text("MECHI ZINAZOENDELEA LIVE", style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseService.db.collection('matches').where('status', isEqualTo: 'LIVE').snapshots(),
                      builder: (_, snap) {
                        if (!snap.hasData || snap.data!.docs.isEmpty) return const Padding(padding: EdgeInsets.all(16), child: Text("Hakuna mechi Live kwa sasa.", style: TextStyle(color: Colors.white38)));
                        return Column(
                          children: snap.data!.docs.map((d) {
                            final m = d.data() as Map<String, dynamic>;
                            return Card(
                              color: const Color(0xFF131A2A),
                              child: ListTile(
                                leading: const Icon(Icons.live_tv, color: Colors.redAccent),
                                title: Text("${m['home_name']} vs ${m['away_name']}", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                trailing: ElevatedButton(
                                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LiveWatchScreen(matchId: d.id, homeName: m['home_name'], awayName: m['away_name'], currentUserName: widget.gamerName))),
                                  child: const Text("WATCH"),
                                ),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                    const Divider(height: 30),
                    const Text("FIND OPPONENT (WACHEZAJI ONLINE)", style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold)),
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseService.db.collection('users').where('is_online', isEqualTo: true).limit(30).snapshots(),
                      builder: (_, snap) {
                        if (!snap.hasData) return const SizedBox();
                        return Column(
                          children: snap.data!.docs.where((d) => d.id != widget.uid).map((d) {
                            final u = d.data() as Map<String, dynamic>;
                            return ListTile(
                              leading: const Icon(Icons.circle, color: Colors.greenAccent, size: 12),
                              title: Text(u['gamer_name'] ?? 'Player', style: const TextStyle(color: Colors.white)),
                              subtitle: Text("Simu: ${u['phone']} • Trust: ${u['trust_score']}%", style: const TextStyle(color: Colors.white54, fontSize: 12)),
                            );
                          }).toList(),
                        );
                      },
                    ),
                  ],
                ),
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseService.db.collection('announcements').orderBy('created_at', descending: true).snapshots(),
                  builder: (_, snap) {
                    if (!snap.hasData || snap.data!.docs.isEmpty) return const Center(child: Text("Hakuna bingwa aliyetangazwa bado.", style: TextStyle(color: Colors.white38)));
                    return ListView.builder(
                      padding: const EdgeInsets.all(14),
                      itemCount: snap.data!.docs.length,
                      itemBuilder: (_, i) {
                        final a = snap.data!.docs[i].data() as Map<String, dynamic>;
                        return Card(
                          color: const Color(0xFF1A2236),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Colors.amber)),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                const Icon(Icons.emoji_events, color: Colors.amber, size: 50),
                                const SizedBox(height: 8),
                                Text(a['title'] ?? '', textAlign: TextAlign.center, style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 16)),
                                const SizedBox(height: 8),
                                Text(a['message'] ?? '', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14)),
                                const SizedBox(height: 12),
                                ElevatedButton.icon(
                                  onPressed: () { _confetti.play(); Share.share("${a['title']}\n${a['message']} - MICKSTER ESPORTS!"); },
                                  icon: const Icon(Icons.celebration),
                                  label: const Text("SHANGILIA & SHARE"),
                                  style: ElevatedButton.styleFrom(backgroundColor: Colors.amber, foregroundColor: Colors.black),
                                )
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),
          Align(alignment: Alignment.topCenter, child: ConfettiWidget(confettiController: _confetti, blastDirectionality: BlastDirectionality.explosive)),
        ],
      ),
    );
  }
}
