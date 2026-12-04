import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:home_widget/home_widget.dart';

import '../data/repo.dart';
import '../data/space.dart';
import 'notifications.dart';
import 'widget_sync.dart';

/// Notifiche push ai telefoni degli altri membri dello spazio
/// (abbraccio, "X ha aggiunto…").
///
/// Ogni telefono salva il proprio token in users/{uid}.fcmToken.
/// Per inviare serve la chiave di un account di servizio Google con il solo
/// permesso di mandare notifiche: viene messa nell'app durante la build
/// (assets/fcm_sa.json, dal secret FCM_SA_B64). Se manca, le push sono spente
/// e tutto il resto funziona lo stesso.
class Push {
  Push._();
  static final Push instance = Push._();

  final _db = FirebaseFirestore.instance;
  String? _uid;
  List<Item> _members = [];
  Map<String, dynamic>? _sa;
  AutoRefreshingAuthClient? _client;
  bool _inited = false;

  /// L'utente vuole ricevere gli avvisi dal partner.
  final ValueNotifier<bool> receive = ValueNotifier<bool>(true);

  bool get configured => _sa != null;

  /// Perché l'ultima notifica al partner non è partita (per la prova).
  String lastError = '';

  /// Manda una notifica di prova e spiega com'è andata.
  Future<String> testPartner() async {
    if (kIsWeb) return 'Le notifiche partono dall\'app Android.'; // sul web non ci sono widget, notifiche locali né push
    final ok = await toPartner(
        title: '🔔 Prova da $myName',
        body: 'Se la vedi, le notifiche tra voi funzionano',
        tag: 'test');
    if (ok) {
      return SpaceNow.couple || others.length == 1
          ? 'Partita! Se $partnerName non la riceve con l\'app chiusa, '
              'sul suo telefono va tolto il risparmio batteria per Ukeep.'
          : 'Partita! Chi non la riceve con l\'app chiusa deve togliere '
              'il risparmio batteria per Ukeep sul suo telefono.';
    }
    switch (lastError) {
      case 'no_partner':
        return SpaceNow.couple
            ? 'Il partner non è ancora entrato nel vostro spazio.'
            : 'Nessun altro è ancora entrato nello spazio.';
      case 'off':
        return SpaceNow.couple
            ? '$partnerName ha spento gli avvisi dal partner.'
            : 'Gli altri hanno spento gli avvisi.';
      case 'no_token':
        return SpaceNow.couple
            ? '$partnerName deve aprire Ukeep (versione nuova) almeno una volta.'
            : 'Gli altri devono aprire Ukeep (versione nuova) almeno una volta.';
      case 'no_key':
        return 'Manca la chiave per le notifiche nella build (secret FCM_SA_B64).';
      case 'unregistered':
        return 'Il telefono di $partnerName va riaperto: deve aprire Ukeep una volta.';
      case 'forbidden':
        return 'Google rifiuta l\'invio: controlla che l\'API "Firebase Cloud '
            'Messaging" sia attiva e che la chiave abbia il ruolo giusto.';
    }
    return 'Non partita: $lastError';
  }

  Item? get _me {
    for (final m in _members) {
      if (m.id == _uid) return m;
    }
    return null;
  }

  /// Il primo degli altri (in coppia: il partner).
  Item? get partner {
    for (final m in _members) {
      if (m.id != _uid) return m;
    }
    return null;
  }

  List<Item> get others => [
        for (final m in _members)
          if (m.id != _uid) m
      ];

  String _first(Item? m, String fallback) {
    final n = (m?.str('name') ?? '').trim();
    return n.isEmpty ? fallback : n.split(' ').first;
  }

  String get myName => _first(_me, 'Qualcuno');

  /// In coppia il nome del partner, altrimenti "la famiglia",
  /// "i coinquilini"… (o il nome, se c'è una sola altra persona).
  String get partnerName {
    final o = others;
    if (SpaceNow.couple || o.length == 1) {
      return _first(o.isEmpty ? null : o.first, SpaceNow.type.someone);
    }
    return SpaceNow.type.others;
  }

  /// Nome di un membro dello spazio aperto.
  String nameOf(String? uid) {
    for (final m in _members) {
      if (m.id == uid) return _first(m, SpaceNow.type.someone);
    }
    return SpaceNow.type.someone;
  }

  void setMembers(List<Item> members, String? uid, {String? coupleId}) {
    _members = members;
    _uid = uid;
    final me = _me;
    if (me != null) receive.value = me.data['pushOff'] != true;
    // il widget "Ti penso" è solo per le coppie
    final p = SpaceNow.couple ? partner : null;
    WidgetSync.saveIdentity(
      coupleId: coupleId,
      myUid: uid,
      myName: myName,
      partnerUid: p?.id,
      partnerName: partnerName,
      partnerToken: p?.str('fcmToken') ?? '',
      partnerOff: p?.data['pushOff'] == true,
    );
  }

  Future<void> _loadKey() async {
    if (_sa != null) return;
    try {
      final raw = await rootBundle.loadString('assets/fcm_sa.json');
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (j['client_email'] != null && j['private_key'] != null) _sa = j;
    } catch (_) {
      _sa = null;
    }
  }

  /// Per il widget (app chiusa): ricostruisce chi siamo dai dati salvati.
  Future<void> initForWidget() async {
    if (kIsWeb) return; // sul web non ci sono widget, notifiche locali né push
    await _loadKey();
    final myUid = await HomeWidget.getWidgetData<String>('myUid') ?? '';
    final pUid = await HomeWidget.getWidgetData<String>('partnerUid') ?? '';
    final myN = await HomeWidget.getWidgetData<String>('myName') ?? '';
    final pN = await HomeWidget.getWidgetData<String>('partnerName') ?? '';
    final tok = await HomeWidget.getWidgetData<String>('partnerToken') ?? '';
    final off = await HomeWidget.getWidgetData<bool>('partnerOff') ?? false;
    _uid = myUid;
    _members = [
      Item(myUid, {'name': myN}),
      if (pUid.isNotEmpty)
        Item(pUid, {'name': pN, 'fcmToken': tok, 'pushOff': off}),
    ];
  }

  Future<void> init(String uid) async {
    if (kIsWeb) return; // sul web non ci sono widget, notifiche locali né push
    _uid = uid;
    if (_inited) return;
    _inited = true;
    await _loadKey();
    try {
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission();
      final token = await fm.getToken();
      if (token != null) await _saveToken(token);
      fm.onTokenRefresh.listen(_saveToken);
      FirebaseMessaging.onMessage.listen((m) {
        final n = m.notification;
        if (n != null) {
          NotifService.instance.showPartner(n.title ?? 'Ukeep', n.body ?? '');
        }
        if (m.data['type'] == 'hug') {
          WidgetSync.setHug('recv', from: m.data['from']);
        }
      });
    } catch (e) {
      debugPrint('Push init: $e');
    }
  }

  Future<void> _saveToken(String token) async {
    final uid = _uid;
    if (uid == null) return;
    await _db
        .collection('users')
        .doc(uid)
        .set({'fcmToken': token}, SetOptions(merge: true));
  }

  Future<void> setReceive(bool on) async {
    receive.value = on;
    final uid = _uid;
    if (uid == null) return;
    await _db
        .collection('users')
        .doc(uid)
        .set({'pushOff': !on}, SetOptions(merge: true));
  }

  Future<AutoRefreshingAuthClient?> _auth() async {
    if (_client != null) return _client;
    final sa = _sa;
    if (sa == null) return null;
    final creds = ServiceAccountCredentials.fromJson(sa);
    _client = await clientViaServiceAccount(
        creds, ['https://www.googleapis.com/auth/firebase.messaging']);
    return _client;
  }

  /// Manda una notifica agli altri membri dello spazio (o solo a [to]).
  /// Restituisce true se è partita verso almeno una persona.
  /// [tag]: notifiche con lo stesso tag si sostituiscono (niente pioggia).
  /// [space]: lo spazio dell'azione; se non è quello aperto non si manda
  /// niente (non sappiamo chi c'è dentro).
  Future<bool> toPartner(
      {required String title,
      required String body,
      String? tag,
      String? to,
      String? space,
      Map<String, String>? data}) async {
    try {
      if (space != null && SpaceNow.id.isNotEmpty && space != SpaceNow.id) {
        lastError = 'other_space';
        return false;
      }
      final targets = [
        for (final m in others)
          if (to == null || m.id == to) m
      ];
      if (targets.isEmpty) {
        lastError = 'no_partner';
        return false;
      }
      if (kIsWeb) {
        lastError = 'web';
        return false;
      }
      final client = await _auth();
      final sa = _sa;
      if (client == null || sa == null) {
        lastError = 'no_key';
        return false;
      }
      final project = sa['project_id'] as String;
      // fuori dalla coppia il titolo dice da quale spazio arriva
      final shownTitle = SpaceNow.couple || SpaceNow.name.isEmpty
          ? title
          : '${SpaceNow.name} · $title';
      var sent = false;
      var err = '';
      for (final p in targets) {
        if (p.data['pushOff'] == true) {
          err = 'off';
          continue;
        }
        final token = p.str('fcmToken');
        if (token.isEmpty) {
          err = 'no_token';
          continue;
        }
        final res = await client.post(
          Uri.parse(
              'https://fcm.googleapis.com/v1/projects/$project/messages:send'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'message': {
              'token': token,
              'notification': {'title': shownTitle, 'body': body},
              if (data != null) 'data': data,
              'android': {
                'priority': 'HIGH',
                'notification': {
                  'channel_id': 'ukeep_partner',
                  'icon': 'ic_stat',
                  'color': '#B9743C',
                  if (tag != null) 'tag': tag,
                },
              },
            },
          }),
        );
        if (res.statusCode == 200) {
          sent = true;
        } else {
          debugPrint('Push ${res.statusCode}: ${res.body}');
          err = res.body.contains('UNREGISTERED') || res.statusCode == 404
              ? 'unregistered'
              : (res.statusCode == 403
                  ? 'forbidden'
                  : 'errore ${res.statusCode}');
        }
      }
      lastError = sent ? '' : err;
      return sent;
    } catch (e) {
      debugPrint('Push: $e');
      lastError = '$e';
      return false;
    }
  }
}

/// Notifiche push arrivate con l'app chiusa: aggiorna il widget "Ti penso".
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage m) async {
  if (m.data['type'] == 'hug') {
    await WidgetSync.setHug('recv', from: m.data['from']);
  }
}
