import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_service.dart';

class LeagueService {
  static final _db = FirebaseService.db;

  static String _generate6DigitCode() {
    final rnd = Random();
    return (100000 + rnd.nextInt(900000)).toString();
  }

  static Future<String> createLeague(String name, int maxPlayers, String type, String userId, String gamerName) async {
    final code = _generate6DigitCode();
    final expires = Timestamp.fromDate(DateTime.now().add(const Duration(days: 7)));
    final doc = await _db.collection('leagues').add({
      'name': name,
      'invite_code': code,
      'max_players': maxPlayers,
      'league_type': type, // 'LEAGUE' au 'KNOCKOUT'
      'status': 'OPEN',
      'creator_id': userId,
      'players': [userId],
      'expires_at': expires,
      'created_at': FieldValue.serverTimestamp(),
    });

    await _db.collection('leagues').doc(doc.id).collection('standings').doc(userId).set({
      'userId': userId, 'gamerName': gamerName,
      'played': 0, 'won': 0, 'drawn': 0, 'lost': 0, 'gf': 0, 'ga': 0, 'points': 0, 'eliminated': false,
    });
    return code;
  }

  static Future<String> joinLeague(String code, String userId, String gamerName) async {
    final cleanCode = code.trim();
    final snap = await _db.collection('leagues').where('invite_code', isEqualTo: cleanCode).get();
    if (snap.docs.isEmpty) return "Code ya ligi ($cleanCode) haipo!";

    final doc = snap.docs.first;
    final data = doc.data();
    if (data['status'] != 'OPEN') return "Ligi hii imeshajaa au imeanza!";

    List players = List.from(data['players'] ?? []);
    if (players.contains(userId)) return "Tayari upo kwenye ligi hii!";

    int maxP = data['max_players'] ?? 8;
    if (players.length >= maxP) return "Ligi imeshajaa ($maxP/$maxP)!";

    players.add(userId);
    await doc.reference.update({'players': players});
    await _db.collection('leagues').doc(doc.id).collection('standings').doc(userId).set({
      'userId': userId, 'gamerName': gamerName,
      'played': 0, 'won': 0, 'drawn': 0, 'lost': 0, 'gf': 0, 'ga': 0, 'points': 0, 'eliminated': false,
    });

    if (players.length == maxP) {
      String lType = data['league_type'] ?? 'LEAGUE';
      await _generateFixtures(doc.id, List<String>.from(players), lType);
    }
    return "OK";
  }

  static Future<void> _generateFixtures(String leagueId, List<String> playerIds, String lType) async {
    Map<String, String> names = {};
    for (String uid in playerIds) {
      final u = await _db.collection('users').doc(uid).get();
      names[uid] = u.data()?['gamer_name'] ?? 'Player';
    }

    if (lType == 'KNOCKOUT') {
      playerIds.shuffle();
      int roundNum = playerIds.length == 16 ? 16 : 8;
      for (int i = 0; i < playerIds.length; i += 2) {
        await _db.collection('matches').add({
          'league_id': leagueId, 'league_type': 'KNOCKOUT', 'stage': 'Round of $roundNum',
          'home_id': playerIds[i], 'home_name': names[playerIds[i]],
          'away_id': playerIds[i + 1], 'away_name': names[playerIds[i + 1]],
          'home_score': 0, 'away_score': 0, 'status': 'SCHEDULED', 'created_at': FieldValue.serverTimestamp(),
        });
      }
    } else {
      int round = 1;
      for (int i = 0; i < playerIds.length; i++) {
        for (int j = i + 1; j < playerIds.length; j++) {
          bool swap = (i + j) % 2 == 1;
          String hId = swap ? playerIds[j] : playerIds[i];
          String aId = swap ? playerIds[i] : playerIds[j];
          await _db.collection('matches').add({
            'league_id': leagueId, 'league_type': 'LEAGUE', 'stage': 'Matchday ${round++}',
            'home_id': hId, 'home_name': names[hId],
            'away_id': aId, 'away_name': names[aId],
            'home_score': 0, 'away_score': 0, 'status': 'SCHEDULED', 'created_at': FieldValue.serverTimestamp(),
          });
          // Mechi ya marudiano
          await _db.collection('matches').add({
            'league_id': leagueId, 'league_type': 'LEAGUE', 'stage': 'Marudiano',
            'home_id': aId, 'home_name': names[aId],
            'away_id': hId, 'away_name': names[hId],
            'home_score': 0, 'away_score': 0, 'status': 'SCHEDULED', 'created_at': FieldValue.serverTimestamp(),
          });
        }
      }
    }
    await _db.collection('leagues').doc(leagueId).update({'status': 'ONGOING'});
  }

  static Future<void> finalizeMatchResult(String matchId, String leagueId, String homeId, String awayId, int hScore, int aScore) async {
    final mSnap = await _db.collection('matches').doc(matchId).get();
    final mData = mSnap.data() ?? {};
    final lType = mData['league_type'] ?? 'LEAGUE';
    final stage = mData['stage'] ?? '';

    await _db.collection('matches').doc(matchId).update({
      'home_score': hScore, 'away_score': aScore, 'status': 'FULL_TIME',
    });

    final lRef = _db.collection('leagues').doc(leagueId);
    final hRef = lRef.collection('standings').doc(homeId);
    final aRef = lRef.collection('standings').doc(awayId);

    int hPts = hScore > aScore ? 3 : (hScore == aScore ? 1 : 0);
    int aPts = aScore > hScore ? 3 : (aScore == hScore ? 1 : 0);

    await hRef.update({
      'played': FieldValue.increment(1), 'won': FieldValue.increment(hScore > aScore ? 1 : 0),
      'drawn': FieldValue.increment(hScore == aScore ? 1 : 0), 'lost': FieldValue.increment(hScore < aScore ? 1 : 0),
      'gf': FieldValue.increment(hScore), 'ga': FieldValue.increment(aScore), 'points': FieldValue.increment(hPts),
      'eliminated': lType == 'KNOCKOUT' && hScore < aScore,
    });

    await aRef.update({
      'played': FieldValue.increment(1), 'won': FieldValue.increment(aScore > hScore ? 1 : 0),
      'drawn': FieldValue.increment(aScore == hScore ? 1 : 0), 'lost': FieldValue.increment(aScore < hScore ? 1 : 0),
      'gf': FieldValue.increment(aScore), 'ga': FieldValue.increment(hScore), 'points': FieldValue.increment(aPts),
      'eliminated': lType == 'KNOCKOUT' && aScore < hScore,
    });

    // Kuchuja ndani ya app ili Firestore isihitaji index
    final all = await _db.collection('matches').where('league_id', isEqualTo: leagueId).get();
    if (all.docs.every((d) => d.data()['status'] == 'FULL_TIME')) {
      if (lType == 'KNOCKOUT' && stage != 'FINAL') {
        final stageMatches = all.docs.where((d) => d.data()['stage'] == stage);
        List<Map<String, String>> winners = [];
        List<Map<String, String>> losers = [];
        for (var d in stageMatches) {
          final md = d.data();
          bool homeWon = (md['home_score'] ?? 0) >= (md['away_score'] ?? 0);
          winners.add({'id': homeWon ? md['home_id'] : md['away_id'], 'name': homeWon ? md['home_name'] : md['away_name']});
          losers.add({'id': homeWon ? md['away_id'] : md['home_id'], 'name': homeWon ? md['away_name'] : md['home_name']});
        }
        if (winners.length >= 2) {
          String nextStage = winners.length == 2 ? 'FINAL' : 'Round of ${winners.length}';
          for (int i = 0; i < winners.length; i += 2) {
            await _db.collection('matches').add({
              'league_id': leagueId, 'league_type': 'KNOCKOUT', 'stage': nextStage,
              'home_id': winners[i]['id'], 'home_name': winners[i]['name'],
              'away_id': winners[i + 1]['id'], 'away_name': winners[i + 1]['name'],
              'home_score': 0, 'away_score': 0, 'status': 'SCHEDULED', 'created_at': FieldValue.serverTimestamp(),
            });
          }
          if (winners.length == 2 && losers.length == 2) {
            await _db.collection('matches').add({
              'league_id': leagueId, 'league_type': 'KNOCKOUT', 'stage': '3RD_PLACE',
              'home_id': losers[0]['id'], 'home_name': losers[0]['name'],
              'away_id': losers[1]['id'], 'away_name': losers[1]['name'],
              'home_score': 0, 'away_score': 0, 'status': 'SCHEDULED', 'created_at': FieldValue.serverTimestamp(),
            });
          }
          return;
        }
      }

      // Ligi Imekamilika -> Tangaza Mabingwa 1-3!
      final stSnap = await lRef.collection('standings').orderBy('points', descending: true).get();
      final list = stSnap.docs.map((d) => d.data()).toList();
      list.sort((a, b) => (b['points'] as int).compareTo(a['points'] as int));

      String p1Id = list.isNotEmpty ? list[0]['userId'] : '';
      String p1 = list.isNotEmpty ? list[0]['gamerName'] : 'Champion';
      String p2 = list.length > 1 ? list[1]['gamerName'] : 'Runner-up';
      String p3 = list.length > 2 ? list[2]['gamerName'] : '3rd Place';
      final lData = (await lRef.get()).data();

      if (p1Id.isNotEmpty) await _db.collection('users').doc(p1Id).update({'trophies_won': FieldValue.increment(1)});
      await lRef.update({'status': 'COMPLETED', 'champion_id': p1Id, 'champion': p1, 'runner_up': p2, 'third_place': p3});
      await _db.collection('announcements').add({
        'league_id': leagueId,
        'title': '🏆 BINGWA WA ${lData?['name'] ?? 'LIGI'} AMETANGAZWA!',
        'message': '1st: $p1 🥇 | 2nd: $p2 🥈 | 3rd: $p3 🥉. Hongera kwa mabingwa!',
        'champion': p1, 'runner_up': p2, 'third_place': p3,
        'created_at': FieldValue.serverTimestamp(),
      });
    }
  }

  // Marekebisho ya aliyeunda ligi: ongeza tofauti kati ya matokeo mapya na ya zamani
  static Future<void> correctResult(String matchId, String leagueId, int h, int a) async {
    final ref = _db.collection('matches').doc(matchId);
    final m = (await ref.get()).data()!;
    final oh = (m['home_score'] as num).toInt(), oa = (m['away_score'] as num).toInt();
    int pts(int x, int y) => x > y ? 3 : (x == y ? 1 : 0);
    int one(bool b) => b ? 1 : 0;
    Map<String, dynamic> diff(int x, int y, int ox, int oy) => {
          'won': FieldValue.increment(one(x > y) - one(ox > oy)),
          'drawn': FieldValue.increment(one(x == y) - one(ox == oy)),
          'lost': FieldValue.increment(one(x < y) - one(ox < oy)),
          'gf': FieldValue.increment(x - ox),
          'ga': FieldValue.increment(y - oy),
          'points': FieldValue.increment(pts(x, y) - pts(ox, oy)),
        };
    final table = _db.collection('leagues').doc(leagueId).collection('standings');
    final batch = _db.batch();
    batch.update(ref, {'home_score': h, 'away_score': a});
    batch.update(table.doc(m['home_id']), diff(h, a, oh, oa));
    batch.update(table.doc(m['away_id']), diff(a, h, oa, oh));
    await batch.commit();
  }
}
