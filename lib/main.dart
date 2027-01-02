import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:share_plus/share_plus.dart';
import 'package:confetti/confetti.dart';
import 'package:url_launcher/url_launcher.dart';
import 'services/firebase_service.dart';
import 'services/league_service.dart';
import 'screens/auth_and_admin.dart';
import 'screens/live_watch_screen.dart';
import 'screens/profile_screen.dart';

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
      title: 'MV eSports',
      theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: const Color(0xFF0A0E17)),
      home: StreamBuilder<User?>(
        stream: FirebaseService.auth.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(body: Center(child: CircularProgressIndicator(color: Colors.cyanAccent)));
          }
          final user = snapshot.data;
          if (user == null) {
            return AuthScreen(onPlayerLogin: (uid, name) => PlayerDashboard(uid: uid, gamerName: name));
          }
          if (user.email?.toLowerCase() == "micksterdesign@gmail.com") {
            return const AdminDashboardScreen();
          }
          return FutureBuilder<DocumentSnapshot>(
            future: FirebaseService.db.collection('users').doc(user.uid).get(),
            builder: (context, docSnap) {
              if (!docSnap.hasData) {
                return const Scaffold(body: Center(child: CircularProgressIndicator(color: Colors.cyanAccent)));
              }
              final gName = (docSnap.data?.data() as Map<String, dynamic>?)?['gamer_name'] ?? user.email?.split('@')[0] ?? 'Player';
              return PlayerDashboard(uid: user.uid, gamerName: gName);
            },
          );
        },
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
  bool _banned = false;

  void _watchBan() {
    _subs.add(FirebaseService.db.collection('users').doc(widget.uid).snapshots().listen((d) {
      if (mounted) setState(() => _banned = d.data()?['banned'] == true);
    }));
  }

  Future<void> _report(String targetId, String name) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Ripoti $name?'),
        content: const Text('Ripoti tu kama amedanganya. Akiripotiwa na watu 3 anafungiwa.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('HAPANA')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('RIPOTI', style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (yes != true) return;
    var msg = 'Ripoti imetumwa.';
    try {
      final by = FirebaseService.db.collection('reports').doc(targetId).collection('by');
      // Kila mtu ana ripoti moja tu kwa mchezaji mmoja
      await by.doc(widget.uid).set({'name': widget.gamerName, 'time': FieldValue.serverTimestamp()});
      if ((await by.get()).docs.length >= 3) {
        await FirebaseService.db.collection('users').doc(targetId).set({'banned': true}, SetOptions(merge: true));
        msg = '$name amefungiwa.';
      }
    } catch (e) {
      msg = 'Imeshindikana: $e';
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _editResult(String matchId, String leagueId, Map<String, dynamic> m) async {
    final c = TextEditingController(text: '${m['home_score']}-${m['away_score']}');
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${m['home_name']} vs ${m['away_name']}'),
        content: TextField(controller: c, decoration: const InputDecoration(labelText: 'Matokeo, mfano 2-1')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('HIFADHI'))],
      ),
    );
    final r = RegExp(r'^\s*(\d{1,2})\s*-\s*(\d{1,2})\s*$').firstMatch(text ?? '');
    if (r != null) {
      await LeagueService.correctResult(matchId, leagueId, int.parse(r.group(1)!), int.parse(r.group(2)!));
    }
  }

  Set<String> _liveIds = {};
  Set<String> _onlineIds = {};
  final _subs = <StreamSubscription>[];

  void _watchPresence() {
    final rtdb = FirebaseService.rtdb;
    _subs.add(rtdb.ref('.info/connected').onValue.listen((e) async {
      if (e.snapshot.value != true) return;
      final me = rtdb.ref('presence/${widget.uid}');
      await me.onDisconnect().remove();
      await me.set(true);
    }));
    _subs.add(rtdb.ref('presence').onValue.listen((e) {
      final v = e.snapshot.value as Map?;
      if (mounted) setState(() => _onlineIds = {...?v?.keys.map((k) => '$k')});
    }));
    _subs.add(rtdb.ref('live_rtc').onValue.listen((e) {
      final v = e.snapshot.value as Map?;
      if (mounted) {
        setState(() => _liveIds = {
          for (final x in (v ?? {}).entries)
            if (x.value is Map && (x.value as Map)['host'] == true) '${x.key}'
        });
      }
    }));
  }

  Future<void> _deleteLeague(String id, String name) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Futa ligi "$name"?'),
        content: const Text('Mechi na msimamo vitafutwa kabisa.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('HAPANA')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('FUTA', style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (yes != true) return;
    final league = FirebaseService.db.collection('leagues').doc(id);
    final matches = await FirebaseService.db.collection('matches').where('league_id', isEqualTo: id).get();
    for (final d in matches.docs) { await d.reference.delete(); }
    final table = await league.collection('standings').get();
    for (final d in table.docs) { await d.reference.delete(); }
    await league.delete();
  }

  @override
  void initState() {
    super.initState();
    _confetti = ConfettiController(duration: const Duration(seconds: 4));
    _watchPresence();
    _watchBan();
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
          'homeScore': h, 'awayScore': a, 'status': ft ? 'FULL_TIME' : 'LIVE',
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
    try {
      await FirebaseService.db.collection('matches').doc(matchId).update({'status': 'LIVE'});
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(builder: (_) => LiveWatchScreen(
        matchId: matchId, homeName: m['home_name'], awayName: m['away_name'],
        currentUserName: widget.gamerName, isHost: true)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
    }
  }

  Future<void> _openWhatsApp(String phone) async {
    var n = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (n.startsWith('0')) n = '255${n.substring(1)}';
    var ok = false;
    if (n.length >= 11) {
      final text = Uri.encodeComponent('Habari, mimi ni ${widget.gamerName} wa MV eSports. Tucheze mechi?');
      try {
        ok = await launchUrl(Uri.parse('https://wa.me/$n?text=$text'), mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Imeshindikana kufungua WhatsApp. Hakiki namba.')));
    }
  }

  void _showStandings(String leagueId, String name) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131A2A),
        insetPadding: const EdgeInsets.all(12),
        title: Text('MSIMAMO: $name', style: const TextStyle(color: Colors.cyanAccent, fontSize: 15)),
        content: StreamBuilder<QuerySnapshot>(
          stream: FirebaseService.db.collection('leagues').doc(leagueId).collection('standings').snapshots(),
          builder: (_, snap) {
            if (!snap.hasData) return const LinearProgressIndicator();
            final rows = snap.data!.docs.map((d) => d.data() as Map<String, dynamic>).toList();
            int v(Map<String, dynamic> r, String k) => ((r[k] ?? 0) as num).toInt();
            int gd(Map<String, dynamic> r) => v(r, 'gf') - v(r, 'ga');
            rows.sort((a, b) {
              if (v(a, 'points') != v(b, 'points')) return v(b, 'points') - v(a, 'points');
              if (gd(a) != gd(b)) return gd(b) - gd(a);
              return v(b, 'gf') - v(a, 'gf');
            });
            return SingleChildScrollView(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 14,
                  horizontalMargin: 0,
                  columns: ['#', 'MCHEZAJI', 'P', 'W', 'D', 'L', 'GD', 'PTS'].map((h) => DataColumn(label: Text(h))).toList(),
                  rows: [
                    for (var i = 0; i < rows.length; i++)
                      DataRow(cells: [
                        '${i + 1}', '${rows[i]['gamerName']}', '${v(rows[i], 'played')}', '${v(rows[i], 'won')}',
                        '${v(rows[i], 'drawn')}', '${v(rows[i], 'lost')}', '${gd(rows[i])}', '${v(rows[i], 'points')}',
                      ].map((c) => DataCell(Text(c))).toList()),
                  ],
                ),
              ),
            );
          },
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('FUNGA'))],
      ),
    );
  }

  void _showCreateLeagueDialog() {
    final nameCtrl = TextEditingController();
    int maxP = 8;
    String lType = "LEAGUE";
    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: const Color(0xFF131A2A),
          title: const Text("CREATE LEAGUE", style: TextStyle(color: Colors.cyanAccent, fontSize: 16, fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(hintText: "Jina la Ligi (mfano: MBEYA CUP)")),
              const SizedBox(height: 14),
              DropdownButton<int>(
                value: maxP, isExpanded: true,
                items: const [
                  DropdownMenuItem(value: 8, child: Text("Wachezaji 8 (8 Players)")),
                  DropdownMenuItem(value: 16, child: Text("Wachezaji 16 (16 Players)")),
                ],
                onChanged: (v) => setS(() => maxP = v ?? 8),
              ),
              const SizedBox(height: 10),
              DropdownButton<String>(
                value: lType, isExpanded: true,
                items: const [
                  DropdownMenuItem(value: "LEAGUE", child: Text("Ligi ya Kawaida (Points & Standings)")),
                  DropdownMenuItem(value: "KNOCKOUT", child: Text("Mtoano (Ukifungwa Unatoka)")),
                ],
                onChanged: (v) => setS(() => lType = v ?? "LEAGUE"),
              ),
              const Text("Utapata Code ya Namba 6. Ligi itafutika baada ya siku 7 ikiwa haijaisha.", style: TextStyle(color: Colors.white38, fontSize: 11)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("GHAIRI")),
            ElevatedButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                final code = await LeagueService.createLeague(nameCtrl.text.trim(), maxP, lType, widget.uid, widget.gamerName);
                if (ctx.mounted) Navigator.pop(ctx);
                Share.share("Jiunge na ligi yangu ya ${nameCtrl.text.trim()} kwenye MV eSports! Code (Namba 6): $code");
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
        title: const Text("JOIN NEW WITH CODE", style: TextStyle(color: Colors.greenAccent, fontSize: 16, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: codeCtrl,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: const InputDecoration(hintText: "Weka Namba 6 (mfano: 482915)"),
        ),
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
    for (final x in _subs) { x.cancel(); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_banned) {
      return const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Account yako imefungiwa baada ya kuripotiwa na wachezaji 3.', textAlign: TextAlign.center),
          ),
        ),
      );
    }
    return DefaultTabController(
      length: 4,
      child: Stack(
        children: [
          Scaffold(
            appBar: AppBar(
              backgroundColor: Colors.black,
              title: const Text("MV eSports", style: TextStyle(color: Colors.cyanAccent, fontSize: 17, fontWeight: FontWeight.bold)),
              bottom: const TabBar(
                isScrollable: true,
                indicatorColor: Colors.cyanAccent,
                tabs: [
                  Tab(text: "LEAGUES"),
                  Tab(text: "LIVE & OPPONENTS"),
                  Tab(text: "MABINGWA 🏆"),
                  Tab(text: "PROFILE 👤"),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                // TAB 1: CREATE LEAGUE / JOIN NEW WITH CODE + CURRENT LEAGUE
                ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _showCreateLeagueDialog,
                            icon: const Icon(Icons.add_circle),
                            label: const Text("CREATE LEAGUE", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            style: ElevatedButton.styleFrom(backgroundColor: Colors.cyanAccent, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _showJoinLeagueDialog,
                            icon: const Icon(Icons.pin),
                            label: const Text("JOIN NEW WITH CODE", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            style: ElevatedButton.styleFrom(backgroundColor: Colors.greenAccent, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    const Text("CURRENT LEAGUE (LIGI ZAKO)", style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 8),
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseService.db.collection('leagues').where('players', arrayContains: widget.uid).snapshots(),
                      builder: (ctx, snap) {
                        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                        final leagues = snap.data!.docs;
                        if (leagues.isEmpty) {
                          return const Padding(padding: EdgeInsets.all(20), child: Text("Huna Current League bado. Bonyeza Create League au Join New With Code hapo juu!", style: TextStyle(color: Colors.white38)));
                        }
                        return Column(
                          children: leagues.map((doc) {
                            final l = doc.data() as Map<String, dynamic>;
                            final lId = doc.id;
                            return Card(
                              color: const Color(0xFF131A2A),
                              margin: const EdgeInsets.only(bottom: 12),
                              child: ExpansionTile(
                                title: Text("${l['name']}  •  Code: ${l['invite_code']}", style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold, fontSize: 14)),
                                subtitle: Text("Wachezaji: ${(l['players'] as List).length}/${l['max_players']} • ${l['status']}", style: const TextStyle(color: Colors.white54, fontSize: 12)),
                                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                  IconButton(
                                    icon: const Icon(Icons.share, color: Colors.white70),
                                    onPressed: () => Share.share("Jiunge na ${l['name']} kwenye MV eSports! Code (Namba 6): ${l['invite_code']}"),
                                  ),
                                  if (l['creator_id'] == widget.uid)
                                    IconButton(
                                      icon: const Icon(Icons.delete, color: Colors.redAccent),
                                      onPressed: () => _deleteLeague(lId, '${l['name']}'),
                                    ),
                                ]),
                                children: [
                                  ElevatedButton.icon(
                                    onPressed: () => _showStandings(lId, '${l['name']}'),
                                    icon: const Icon(Icons.table_chart),
                                    label: const Text("ONA MSIMAMO"),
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
                                              leading: l['creator_id'] == widget.uid && m['status'] == 'FULL_TIME'
                                                  ? IconButton(
                                                      icon: const Icon(Icons.edit, color: Colors.amber, size: 18),
                                                      onPressed: () => _editResult(mDoc.id, lId, m),
                                                    )
                                                  : null,
                                              title: Text("${m['home_name']}  ${m['home_score']} - ${m['away_score']}  ${m['away_name']}", style: const TextStyle(color: Colors.white, fontSize: 13)),
                                              subtitle: Text("${m['status']} ${isHome ? '(Wewe ni HOME)' : ''}", style: const TextStyle(color: Colors.white38, fontSize: 11)),
                                              trailing: isHome && m['status'] != 'FULL_TIME'
                                                  ? ElevatedButton(
                                                      onPressed: () => _startHomeMatch(mDoc.id, m),
                                                      style: ElevatedButton.styleFrom(backgroundColor: Colors.cyanAccent, foregroundColor: Colors.black),
                                                      child: const Text("START MATCH", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                                    )
                                                  : !_liveIds.contains(mDoc.id) ? null : OutlinedButton(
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
                          }).toList(),
                        );
                      },
                    ),
                  ],
                ),
                // TAB 2: LIVE MATCHES & FIND OPPONENT
                ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    const Text("MECHI ZINAZOENDELEA LIVE", style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseService.db.collection('matches').where('status', isEqualTo: 'LIVE').snapshots(),
                      builder: (_, snap) {
                        if (!snap.hasData || !snap.data!.docs.any((d) => _liveIds.contains(d.id))) return const Padding(padding: EdgeInsets.all(16), child: Text("Hakuna mechi Live kwa sasa.", style: TextStyle(color: Colors.white38)));
                        return Column(
                          children: snap.data!.docs.where((d) => _liveIds.contains(d.id)).map((d) {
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
                      stream: FirebaseService.db.collection('users').snapshots(),
                      builder: (_, snap) {
                        if (!snap.hasData) return const SizedBox();
                        return Column(
                          children: snap.data!.docs.where((d) => d.id != widget.uid && _onlineIds.contains(d.id)).map((d) {
                            final u = d.data() as Map<String, dynamic>;
                            return ListTile(
                              leading: const Icon(Icons.circle, color: Colors.greenAccent, size: 12),
                              title: Text(u['gamer_name'] ?? 'Player', style: const TextStyle(color: Colors.white)),
                              subtitle: Text("Simu: ${u['phone']} • Trust: ${u['trust_score']}%", style: const TextStyle(color: Colors.white54, fontSize: 12)),
                              trailing: Row(mainAxisSize: MainAxisSize.min, children: [ElevatedButton.icon(
                                onPressed: () => _openWhatsApp('${u['phone'] ?? ''}'),
                                icon: const Icon(Icons.chat, size: 16),
                                label: const Text("WhatsApp", style: TextStyle(fontSize: 11)),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366), foregroundColor: Colors.black),
                              ),
                                IconButton(
                                  icon: const Icon(Icons.flag, color: Colors.redAccent),
                                  onPressed: () => _report(d.id, '${u['gamer_name'] ?? 'mchezaji'}'),
                                ),
                              ]),
                            );
                          }).toList(),
                        );
                      },
                    ),
                  ],
                ),
                // TAB 3: CHAMPION CELEBRATIONS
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
                                  onPressed: () { _confetti.play(); Share.share("${a['title']}\n${a['message']} - MV eSports!"); },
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
                // TAB 4: PROFILE
                ProfileScreen(
                  uid: widget.uid,
                  gamerName: widget.gamerName,
                  onPlayerLogin: (u, n) => PlayerDashboard(uid: u, gamerName: n),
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
