import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/firebase_service.dart';

class AuthScreen extends StatefulWidget {
  final Widget Function(String uid, String gamerName) onPlayerLogin;
  const AuthScreen({super.key, required this.onPlayerLogin});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _isLogin = true;
  bool _loading = false;
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text.trim();
    if (email.isEmpty || pass.isEmpty) return;

    setState(() => _loading = true);
    try {
      // SECRET ADMIN PORTAL CHECK
      if (email.toLowerCase() == "micksterdesign@gmail.com" && pass == "Mick\$120") {
        try {
          await FirebaseService.auth.signInWithEmailAndPassword(email: email, password: pass);
        } catch (_) {
          await FirebaseService.auth.createUserWithEmailAndPassword(email: email, password: pass);
        }
        if (!mounted) return;
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const AdminDashboardScreen()));
        return;
      }

      if (_isLogin) {
        final cred = await FirebaseService.auth.signInWithEmailAndPassword(email: email, password: pass);
        final doc = await FirebaseService.db.collection('users').doc(cred.user!.uid).get();
        if (doc.data()?['is_banned'] == true) {
          await FirebaseService.auth.signOut();
          throw Exception("Akaunti yako imefungiwa na Admin kwa udanganyifu!");
        }
        String gName = doc.data()?['gamer_name'] ?? email.split('@')[0];
        if (!mounted) return;
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => widget.onPlayerLogin(cred.user!.uid, gName)));
      } else {
        final gName = _nameCtrl.text.trim();
        final phone = _phoneCtrl.text.trim();
        if (gName.isEmpty || phone.isEmpty) throw Exception("Jaza jina la mchezaji na namba ya simu!");

        final cred = await FirebaseService.auth.createUserWithEmailAndPassword(email: email, password: pass);
        await FirebaseService.db.collection('users').doc(cred.user!.uid).set({
          'gamer_name': gName, 'phone': phone, 'email': email,
          'is_banned': false, 'is_online': true, 'trust_score': 100,
          'created_at': FieldValue.serverTimestamp(),
        });
        if (!mounted) return;
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => widget.onPlayerLogin(cred.user!.uid, gName)));
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0E17),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            const Icon(Icons.sports_esports, color: Colors.cyanAccent, size: 64),
            const SizedBox(height: 10),
            const Text("MICKSTER ESPORTS", style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold, letterSpacing: 1.5)),
            const Text("Official eFootball League & Live Platform", style: TextStyle(color: Colors.white54, fontSize: 12)),
            const SizedBox(height: 28),
            if (!_isLogin) ...[
              _field(_nameCtrl, "Jina la Mchezaji (Gamer Name)", Icons.person),
              const SizedBox(height: 12),
              _field(_phoneCtrl, "Namba ya Simu (07...)", Icons.phone, type: TextInputType.phone),
              const SizedBox(height: 12),
            ],
            _field(_emailCtrl, "Email", Icons.email, type: TextInputType.emailAddress),
            const SizedBox(height: 12),
            _field(_passCtrl, "Password", Icons.lock, obscure: true),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity, height: 52,
              child: ElevatedButton(
                onPressed: _loading ? null : _submit,
                style: ElevatedButton.styleFrom(backgroundColor: Colors.cyanAccent, foregroundColor: Colors.black),
                child: _loading ? const CircularProgressIndicator() : Text(_isLogin ? "INGIA (LOGIN)" : "JISAJILI (REGISTER)", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _isLogin = !_isLogin),
              child: Text(_isLogin ? "Huna akaunti? Jisajili hapa" : "Tayari una akaunti? Ingia hapa", style: const TextStyle(color: Colors.cyanAccent)),
            )
          ]),
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String hint, IconData icon, {bool obscure = false, TextInputType type = TextInputType.text}) {
    return TextField(
      controller: c, obscureText: obscure, keyboardType: type,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        prefixIcon: Icon(icon, color: Colors.cyanAccent),
        hintText: hint, hintStyle: const TextStyle(color: Colors.white38),
        filled: true, fillColor: const Color(0xFF131A2A),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      ),
    );
  }
}

class AdminDashboardScreen extends StatelessWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: const Color(0xFF0A0E17),
        appBar: AppBar(
          backgroundColor: Colors.black,
          title: const Text("MICKSTER ADMIN CONTROL", style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold, fontSize: 16)),
          actions: [
            IconButton(
              icon: const Icon(Icons.logout, color: Colors.white),
              onPressed: () async {
                await FirebaseService.auth.signOut();
                if (context.mounted) Navigator.pushReplacementNamed(context, '/');
              },
            )
          ],
          bottom: const TabBar(
            indicatorColor: Colors.redAccent,
            tabs: [Tab(text: "WACHEZAJI"), Tab(text: "LIGI ZOTE"), Tab(text: "ANTI-CHEAT")],
          ),
        ),
        body: TabBarView(children: [
          // 1. ALL USERS
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseService.db.collection('users').snapshots(),
            builder: (ctx, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final docs = snap.data!.docs;
              return ListView.builder(
                itemCount: docs.length,
                itemBuilder: (_, i) {
                  final u = docs[i].data() as Map<String, dynamic>;
                  final bool banned = u['is_banned'] == true;
                  return ListTile(
                    title: Text("${u['gamer_name']} (${u['phone']})", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    subtitle: Text("${u['email']} • Trust: ${u['trust_score']}%", style: const TextStyle(color: Colors.white54, fontSize: 12)),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        icon: Icon(banned ? Icons.lock_open : Icons.block, color: banned ? Colors.green : Colors.orange),
                        onPressed: () => docs[i].reference.update({'is_banned': !banned}),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_forever, color: Colors.redAccent),
                        onPressed: () => docs[i].reference.delete(),
                      ),
                    ]),
                  );
                },
              );
            },
          ),
          // 2. ALL LEAGUES
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseService.db.collection('leagues').snapshots(),
            builder: (ctx, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final docs = snap.data!.docs;
              return ListView.builder(
                itemCount: docs.length,
                itemBuilder: (_, i) {
                  final l = docs[i].data() as Map<String, dynamic>;
                  return ListTile(
                    title: Text("${l['name']} [${l['invite_code']}]", style: const TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold)),
                    subtitle: Text("Status: ${l['status']} • Wachezaji: ${(l['players'] as List?)?.length ?? 0}/${l['max_players']}", style: const TextStyle(color: Colors.white54)),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete, color: Colors.redAccent),
                      onPressed: () => docs[i].reference.delete(),
                    ),
                  );
                },
              );
            },
          ),
          // 3. ANTI-CHEAT LOGS
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseService.db.collection('anti_cheat_logs').orderBy('time', descending: true).limit(50).snapshots(),
            builder: (ctx, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final docs = snap.data!.docs;

              if (docs.isEmpty) return const Center(child: Text("Hakuna tukio la udanganyifu bado.", style: TextStyle(color: Colors.white54)));
              return ListView.builder(
                itemCount: docs.length,
                itemBuilder: (_, i) {
                  final log = docs[i].data() as Map<String, dynamic>;
                  return ListTile(
                    leading: const Icon(Icons.warning_amber, color: Colors.redAccent),
                    title: Text(log['type'] ?? 'EVENT', style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold)),
                    subtitle: Text(log['detail'] ?? '', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  );
                },
              );
            },
          ),
        ]),
      ),
    );
  }
}
