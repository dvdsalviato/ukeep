import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'couple_service.dart';

class AuthService {
  final _auth = FirebaseAuth.instance;

  Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      await _auth.signInWithPopup(GoogleAuthProvider());
      return;
    }
    final account = await GoogleSignIn.instance.authenticate();
    final idToken = account.authentication.idToken;
    final credential = GoogleAuthProvider.credential(idToken: idToken);
    await _auth.signInWithCredential(credential);
  }

  Future<void> signOut() async {
    if (!kIsWeb) await GoogleSignIn.instance.signOut();
    await _auth.signOut();
  }

  /// Elimina l'account: prima riconferma l'accesso Google (lo chiede
  /// Firebase), poi esce dalla coppia, cancella il profilo e l'account.
  Future<void> deleteAccount(List<String> spaces) async {
    final u = _auth.currentUser;
    if (u == null) return;
    if (kIsWeb) {
      await u.reauthenticateWithPopup(GoogleAuthProvider());
    } else {
      final account = await GoogleSignIn.instance.authenticate();
      final cred =
          GoogleAuthProvider.credential(idToken: account.authentication.idToken);
      await u.reauthenticateWithCredential(cred);
    }
    // esce da tutti i suoi spazi: i dati restano agli altri
    for (final id in spaces) {
      await CoupleService().leaveCouple(u.uid, id);
    }
    await FirebaseFirestore.instance.collection('users').doc(u.uid).delete();
    await u.delete();
    if (!kIsWeb) await GoogleSignIn.instance.signOut();
  }
}
