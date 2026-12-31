import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_service.dart';

class LeagueService {
  static final _db = FirebaseService.db;

  // Namba 6 pekee bila herufi (mfano: 482915)
  static String _generate6DigitCode() {
    final rnd = Random();
    return (100000 + rnd.nextInt(900000)).toString();
  }

  static Future<String> createLeague(String name, int maxPlayers, String userId, String gamerName) async {
    final code = _generate6DigitCode();
    final expires = Timestamp.fromDate(DateTime.now().add(const Duration(days: 7)));
    final doc = await _db.collection('leagues').add({
      'name': name,
      'invite_code': code,
      'max_players': maxPlayers,
      'status': 'OPEN',
      'creator_id': userId,
      'players': [userId],
      'expires_at': expires,
      'created_at': FieldValue.serverTimestamp(),
    });

    await _db.collection('leagues').doc(doc.id).collection('standings').doc(userId).set({
      'userId': userId, 'gamerName': gamerName,
      'played': 0, 'won': 0, 'drawn': 0, 'lost': 0, 'gf': 0, 'ga': 0, 'points': 0,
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
      'played': 0, 'won': 0, 'drawn': 0, 'lost': 0, 'gf': 0, 'ga': 0, 'points': 0,
    });

    if (players.length == maxP) {
      await _generateFixtures(doc.id, List<String>.from(players));
    }
    return "OK";
  }

  static Future<void> _generateFixtures(String leagueId, List<String> playerIds) async {
    Map<String, String> names = {};
    for (String uid in playerIds) {
      final u = await _db.collection('users').doc(uid).get();
      names[uid] = u.data()?['gamer_name'] ?? 'Player';
    }

    int round = 1;
    for (int i = 0; i < playerIds.length; i++) {
      for (int j = i + 1; j < playerIds.length; j++) {
        // Badilisha Home na Away kwa usawa
        bool swap = (i + j) % 2 == 1;
        String hId = swap ? playerIds[j] : playerIds[i];
        String aId = swap ? playerIds[i] : playerIds[j];
        await _db.collection('matches').add({
          'league_id': leagueId,
          'round': round++,
          'home_id': hId,
          'home_name': names[hId],
          'away_id': aId,
          'away_name': names[aId],
          'home_score': 0,
          'away_score': 0,
          'status': 'SCHEDULED',
          'created_at': FieldValue.serverTimestamp(),
        });
      }
    }
    await _db.collection('leagues').doc(leagueId).update({'status': 'ONGOING'});
  }

  static Future<void> finalizeMatchResult(String matchId, String leagueId, String homeId, String awayId, int hScore, int aScore) async {
    await _db.collection('matches').doc(matchId).update({
      'home_score': hScore, 'away_score': aScore, 'status': 'FULL_TIME',
    });

    final lRef = _db.collection('leagues').doc(leagueId);
    final hRef = lRef.collection('standings').doc(homeId);
    final aRef = lRef.collection('standings').doc(awayId);

    int hPts = hScore > aScore ? 3 : (hScore == aScore ? 1 : 0);
    int aPts = aScore > hScore ? 3 : (aScore == hScore ? 1 : 0);

    await hRef.update({
      'played': FieldValue.increment(1),
      'won': FieldValue.increment(hScore > aScore ? 1 : 0),
      'drawn': FieldValue.increment(hScore == aScore ? 1 : 0),
      'lost': FieldValue.increment(hScore < aScore ? 1 : 0),
      'gf': FieldValue.increment(hScore),
      'ga': FieldValue.increment(aScore),
      'points': FieldValue.increment(hPts),
    });

    await aRef.update({
      'played': FieldValue.increment(1),
      'won': FieldValue.increment(aScore > hScore ? 1 : 0),
      'drawn': FieldValue.increment(aScore == hScore ? 1 : 0),
      'lost': FieldValue.increment(aScore < hScore ? 1 : 0),
      'gf': FieldValue.increment(aScore),
      'ga': FieldValue.increment(hScore),
      'points': FieldValue.increment(aPts),
    });

    final remaining = await _db.collection('matches').where('league_id', isEqualTo: leagueId).where('status', isNotEqualTo: 'FULL_TIME').get();
    if (remaining.docs.isEmpty) {
      final stSnap = await lRef.collection('standings').orderBy('points', descending: true).get();
      final list = stSnap.docs.map((d) => d.data()).toList();
      list.sort((a, b) {
        int pCmp = (b['points'] as int).compareTo(a['points'] as int);
        if (pCmp != 0) return pCmp;
        return ((b['gf'] as int) - (b['ga'] as int)).compareTo((a['gf'] as int) - (a['ga'] as int));
      });

      String p1Id = list.isNotEmpty ? list[0]['userId'] : '';
      String p1 = list.isNotEmpty ? list[0]['gamerName'] : 'Champion';
      String p2 = list.length > 1 ? list[1]['gamerName'] : 'Runner-up';
      String p3 = list.length > 2 ? list[2]['gamerName'] : '3rd Place';
      final lData = (await lRef.get()).data();

      if (p1Id.isNotEmpty) {
        await _db.collection('users').doc(p1Id).update({'trophies_won': FieldValue.increment(1)});
      }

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
}
