import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/firebase_service.dart';
import 'auth_and_admin.dart';

class ProfileScreen extends StatelessWidget {
  final String uid;
  final String gamerName;
  final Widget Function(String uid, String name) onPlayerLogin;

  const ProfileScreen({
    super.key,
    required this.uid,
    required this.gamerName,
    required this.onPlayerLogin,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseService.db.collection('users').doc(uid).snapshots(),
      builder: (context, userSnap) {
        final u = (userSnap.data?.data() as Map<String, dynamic>?) ?? {};
        final phone = u['phone'] ?? '-';
        final email = u['email'] ?? '-';
        final trust = u['trust_score'] ?? 100;
        final trophies = u['trophies_won'] ?? 0;

        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseService.db.collection('leagues').where('players', arrayContains: uid).snapshots(),
          builder: (context, leagueSnap) {
            final joinedLeagues = leagueSnap.data?.docs ?? [];
            final wonLeagues = joinedLeagues.where((d) => (d.data() as Map)['champion_id'] == uid).toList();

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF131A2A),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.cyanAccent.withOpacity(0.4)),
                  ),
                  child: Column(
                    children: [
                      const CircleAvatar(
                        radius: 36,
                        backgroundColor: Colors.cyanAccent,
                        child: Icon(Icons.person, size: 42, color: Colors.black),
                      ),
                      const SizedBox(height: 12),
                      Text(gamerName, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                      Text("$phone  •  $email", style: const TextStyle(color: Colors.white54, fontSize: 12)),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _statBox("LIGI ALIZOSHIRIKI", "${joinedLeagues.length}", Colors.cyanAccent),
                          _statBox("ALIZOSHINDA 🏆", "${wonLeagues.isNotEmpty ? wonLeagues.length : trophies}", Colors.amber),
                          _statBox("TRUST SCORE", "$trust%", Colors.greenAccent),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const Text("HISTORIA YA LIGI ULIZOSHIRIKI", style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                if (joinedLeagues.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text("Hujashiriki ligi yoyote bado.", style: TextStyle(color: Colors.white38)),
                  )
                else
                  ...joinedLeagues.map((doc) {
                    final l = doc.data() as Map<String, dynamic>;
                    final isChamp = l['champion_id'] == uid;
                    return Card(
                      color: const Color(0xFF131A2A),
                      child: ListTile(
                        leading: Icon(isChamp ? Icons.emoji_events : Icons.sports_soccer, color: isChamp ? Colors.amber : Colors.cyanAccent),
                        title: Text(l['name'] ?? 'Ligi', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        subtitle: Text("Status: ${l['status']} • Bingwa: ${l['champion'] ?? 'Bado'}", style: const TextStyle(color: Colors.white54, fontSize: 12)),
                        trailing: isChamp ? const Text("WINNER", style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 11)) : null,
                      ),
                    );
                  }),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      await FirebaseService.auth.signOut();
                      if (context.mounted) {
                        Navigator.pushAndRemoveUntil(
                          context,
                          MaterialPageRoute(builder: (_) => AuthScreen(onPlayerLogin: onPlayerLogin)),
                          (route) => false,
                        );
                      }
                    },
                    icon: const Icon(Icons.logout),
                    label: const Text("LOG OUT (TOKA KWENYE AKAUNTI)", style: TextStyle(fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _statBox(String label, String val, Color c) {
    return Column(
      children: [
        Text(val, style: TextStyle(color: c, fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 10)),
      ],
    );
  }
}
