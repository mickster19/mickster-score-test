import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';

class FirebaseService {
  static const FirebaseOptions options = FirebaseOptions(
    apiKey: "AIzaSyBXLW5Vq7dbpxh750DGCIia-camkIiJ1S8",
    authDomain: "moby-42aca.firebaseapp.com",
    databaseURL: "https://moby-42aca-default-rtdb.firebaseio.com",
    projectId: "moby-42aca",
    storageBucket: "moby-42aca.firebasestorage.app",
    messagingSenderId: "170893692184",
    appId: "1:170893692184:web:1ea7276b746260789da26d",
  );

  static final FirebaseAuth auth = FirebaseAuth.instance;
  static final FirebaseFirestore db = FirebaseFirestore.instance;
  static final FirebaseDatabase rtdb = FirebaseDatabase.instance;

  static Future<void> init() async {
    await Firebase.initializeApp(options: options);
    await cleanupExpiredLeagues();
  }

  // Futa ligi zilizopita siku 7 bila kukamilika permanently
  static Future<void> cleanupExpiredLeagues() async {
    try {
      final now = Timestamp.now();
      final expired = await db
          .collection('leagues')
          .where('status', isNotEqualTo: 'COMPLETED')
          .where('expires_at', isLessThan: now)
          .get();

      for (var doc in expired.docs) {
        final matches = await db.collection('matches').where('league_id', isEqualTo: doc.id).get();
        for (var m in matches.docs) {
          await m.reference.delete();
        }
        await rtdb.ref('live_matches/${doc.id}').remove();
        await doc.reference.delete();
      }
    } catch (_) {}
  }
}
