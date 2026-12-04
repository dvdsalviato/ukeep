import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'space.dart';

/// Gestisce gli spazi condivisi (coppia, famiglia, coinquilini, gruppi).
/// users/{uid}            -> { coupleId (spazio aperto ora), name, photo, email }
/// couples/{id}           -> { members: [uid…], type, name, inviteCode,
///                             since (coppia), pinned (messaggio fissato) }
/// invites/{code}         -> { coupleId, type, name }
/// couples/{id}/...       -> tutti i dati condivisi (attività, liste, ecc.)
///
/// Il nome "couples" resta per non spostare i dati di chi usa già l'app.
class CoupleService {
  final _db = FirebaseFirestore.instance;

  Stream<Map<String, dynamic>?> watchUser(String uid) =>
      _db.collection('users').doc(uid).snapshots().map((s) => s.data());

  Stream<Map<String, dynamic>?> watchCouple(String coupleId) =>
      _db.collection('couples').doc(coupleId).snapshots().map((s) => s.data());

  /// Tutti gli spazi di cui faccio parte.
  Stream<List<(String, Map<String, dynamic>)>> watchMySpaces(String uid) => _db
      .collection('couples')
      .where('members', arrayContains: uid)
      .snapshots()
      .map((s) => [for (final d in s.docs) (d.id, d.data())]);

  Map<String, dynamic> _profile(User u) => {
        'name': u.displayName,
        'photo': u.photoURL,
        'email': u.email,
      };

  /// Crea uno spazio. Con [open] diventa subito quello aperto.
  Future<({String id, String code})> createSpace(User user,
      {required SpaceType type, required String name, bool open = true}) async {
    final ref = _db.collection('couples').doc();
    final code = _randomCode();
    final batch = _db.batch();
    batch.set(ref, {
      'members': [user.uid],
      'inviteCode': code,
      'type': type.id,
      'name': name.trim(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.set(_db.collection('invites').doc(code),
        {'coupleId': ref.id, 'type': type.id, 'name': name.trim()});
    batch.set(
        _db.collection('users').doc(user.uid),
        {..._profile(user), if (open) 'coupleId': ref.id},
        SetOptions(merge: true));
    await batch.commit();
    return (id: ref.id, code: code);
  }

  /// Vecchio nome: crea uno spazio di coppia.
  Future<void> createCouple(User user) =>
      createSpace(user, type: SpaceType.couple, name: '');

  /// Cosa c'è dietro un codice invito (per mostrarlo prima di entrare).
  Future<Map<String, dynamic>?> lookupInvite(String rawCode) async {
    final code = cleanCode(rawCode);
    if (code.length < 4) return null;
    final invite = await _db.collection('invites').doc(code).get();
    return invite.data();
  }

  /// Entra in uno spazio con il codice e lo apre.
  Future<String> joinSpace(User user, String rawCode) async {
    final code = cleanCode(rawCode);
    final invite = await _db.collection('invites').doc(code).get();
    if (!invite.exists) throw 'Codice non valido';
    final coupleId = invite.data()!['coupleId'] as String;
    final batch = _db.batch();
    batch.update(_db.collection('couples').doc(coupleId), {
      'members': FieldValue.arrayUnion([user.uid]),
      'joinCode': code,
    });
    batch.set(_db.collection('users').doc(user.uid),
        {..._profile(user), 'coupleId': coupleId}, SetOptions(merge: true));
    try {
      await batch.commit();
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        throw 'Non è possibile entrare: lo spazio è al completo '
            '(una coppia è di 2 persone).';
      }
      rethrow;
    }
    return coupleId;
  }

  Future<void> joinCouple(User user, String rawCode) =>
      joinSpace(user, rawCode);

  /// Apre un altro dei miei spazi.
  Future<void> switchTo(String uid, String coupleId) => _db
      .collection('users')
      .doc(uid)
      .set({'coupleId': coupleId}, SetOptions(merge: true));

  /// Esce dallo spazio: i dati condivisi restano agli altri.
  /// Se ho altri spazi, si apre il primo di quelli.
  Future<void> leaveCouple(String uid, String coupleId,
      {String? openNext}) async {
    final batch = _db.batch();
    batch.update(_db.collection('couples').doc(coupleId), {
      'members': FieldValue.arrayRemove([uid]),
    });
    batch.set(
        _db.collection('users').doc(uid),
        {'coupleId': openNext ?? FieldValue.delete()},
        SetOptions(merge: true));
    await batch.commit();
  }

  /// Nome, tipo e messaggio fissato dello spazio.
  Future<void> updateSpace(String coupleId, Map<String, dynamic> data) async {
    final ref = _db.collection('couples').doc(coupleId);
    await ref.update(data);
    if (data.containsKey('name') || data.containsKey('type')) {
      final snap = await ref.get();
      final code = snap.data()?['inviteCode'] as String?;
      if (code == null) return;
      try {
        await _db.collection('invites').doc(code).set({
          'coupleId': coupleId,
          'type': snap.data()?['type'] ?? 'couple',
          'name': snap.data()?['name'] ?? '',
        });
      } catch (_) {}
    }
  }

  static String cleanCode(String raw) {
    var t = raw.trim();
    final i = t.lastIndexOf('/join/');
    if (i >= 0) t = t.substring(i + 6);
    return t.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
  }

  String _randomCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    return List.generate(6, (_) => chars[r.nextInt(chars.length)]).join();
  }
}

/// Link d'invito (apre la webapp, che fa entrare nello spazio).
String inviteLink(String code) => 'https://ukeepapp.web.app/join/$code';

/// Codice arrivato aprendo un link d'invito (webapp).
String? pendingInvite;
