import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import '../../core/feed.dart';
import '../../core/notifications.dart';
import '../../core/push.dart';
import '../../core/shop.dart';
import '../../core/sub_items.dart';
import '../../core/ui.dart';
import '../../data/repo.dart';
import '../../data/space.dart';
import '../calendar/calendar_page.dart' show nextOccurrence;
import '../tasks/tasks_page.dart' show toggleTask;
import 'marcello_parse.dart';

/// La testa di Marcello. Gira in un motore Flutter senza schermate, acceso
/// da MarcelloActivity: riceve la frase, scrive su Firestore, risponde.
Future<void> runMarcelloBrain() async {
  WidgetsFlutterBinding.ensureInitialized();
  const ch = MethodChannel('ukeep/marcello');
  final brain = MarcelloBrain();
  ch.setMethodCallHandler((call) async {
    if (call.method != 'ask') return null;
    Reply r;
    try {
      r = await brain.ask('${call.arguments}');
    } catch (e) {
      debugPrint('Marcello: $e');
      r = const Reply('Qualcosa è andato storto. Riprova tra poco.');
    }
    return {'say': r.say, 'again': r.again};
  });
  await initializeDateFormatting('it_IT');
  await ch.invokeMethod('ready');
}

class Reply {
  const Reply(this.say, {this.again = false});
  final String say;

  /// Marcello ha fatto una domanda: torna ad ascoltare.
  final bool again;
}

class MarcelloBrain {
  Future<void> Function()? _undo;

  /// Promemoria appena segnato senza data: aspetto "domani alle 9".
  Item? _pending;
  bool _missed = false;

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  Future<Repo?> _open() async {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    if (FirebaseAuth.instance.currentUser == null) {
      await FirebaseAuth.instance
          .authStateChanges()
          .first
          .timeout(const Duration(seconds: 6), onTimeout: () => null);
    }
    final uid = _uid;
    if (uid == null) return null;
    final db = FirebaseFirestore.instance;
    final id = (await _doc(db.collection('users').doc(uid)))?['coupleId'];
    if (id is! String || id.isEmpty) return null;
    final space = await _doc(db.collection('couples').doc(id));
    SpaceNow.id = id;
    SpaceNow.type = spaceTypeFrom(space?['type']);
    SpaceNow.name = spaceTitle(space);
    final ids = [...?(space?['members'] as List?)].map((e) => '$e').toList();
    SpaceNow.count = ids.isEmpty ? 1 : ids.length;
    final repo = Repo(id);
    try {
      await Push.instance.initForWidget();
      final m = await repo.watchMembers(ids).first
          .timeout(const Duration(seconds: 4));
      if (m.any((x) => x.id == uid)) {
        Push.instance.setMembers(m, uid, coupleId: id);
      }
    } catch (_) {}
    return repo;
  }

  /// Dal server se risponde subito, altrimenti la copia sul telefono.
  Future<Map<String, dynamic>?> _doc(
      DocumentReference<Map<String, dynamic>> ref) async {
    try {
      return (await ref
              .get(const GetOptions(source: Source.server))
              .timeout(const Duration(seconds: 4)))
          .data();
    } catch (_) {
      try {
        return (await ref.get(const GetOptions(source: Source.cache))).data();
      } catch (_) {
        return null;
      }
    }
  }

  Future<List<Item>> _all(CollectionReference<Map<String, dynamic>> c) async {
    QuerySnapshot<Map<String, dynamic>> s;
    try {
      s = await c
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      s = await c.get(const GetOptions(source: Source.cache));
    }
    return [for (final d in s.docs) Item(d.id, d.data())];
  }

  /// Senza internet Firestore salva sul telefono e manda dopo: non aspetto.
  Future<void> _wait(Future<void> f) =>
      f.timeout(const Duration(seconds: 3), onTimeout: () {});

  Map<String, dynamic> get _stamp =>
      {'createdAt': FieldValue.serverTimestamp(), 'by': _uid};

  Future<Reply> ask(String raw) async {
    final now = DateTime.now();
    final c = parseMarcello(raw, now);
    switch (c.ask) {
      case Ask.none:
        return const Reply('Dimmi.', again: true);
      case Ask.bye:
        return const Reply('Va bene.');
      case Ask.help:
        return const Reply(
            'Posso aggiungere cose alle liste, ricordarti impegni, segnare '
            'date in calendario e ricordare dove hai messo gli oggetti. '
            'Prova: ho messo le chiavi nel cassetto.');
      case Ask.clock:
        return Reply('Sono le ${DateFormat('H:mm').format(now)} di '
            '${DateFormat('EEEE d MMMM', 'it_IT').format(now)}.');
      case Ask.unknown:
        final first = !_missed;
        _missed = true;
        return Reply(
            first
                ? 'Non ho capito. Puoi ridirlo?'
                : 'Non ho capito. Chiedimi: cosa sai fare?',
            again: first);
      default:
        _missed = false;
    }
    final repo = await _open();
    if (repo == null) {
      return const Reply('Prima apri Ukeep e accedi, poi ci penso io.');
    }
    if (c.ask == Ask.whenOnly) return _setWhen(repo, c.when);
    _pending = null;
    switch (c.ask) {
      case Ask.undo:
        final u = _undo;
        if (u == null) return const Reply('Non c’è niente da annullare.');
        _undo = null;
        await _wait(u());
        return const Reply('Annullato.');
      case Ask.listAdd:
        return _listAdd(repo, c);
      case Ask.listRead:
        return _listRead(repo, c.list);
      case Ask.stored:
        return _store(repo, c);
      case Ask.where:
        return _find(repo, c.text);
      case Ask.remind:
        return _task(repo, c,
            assignee: c.shared ? null : _uid, askWhen: true);
      case Ask.task:
        return _task(repo, c, assignee: null);
      case Ask.event:
        return _event(repo, c);
      case Ask.done:
        return _done(repo, c.text);
      case Ask.agenda:
        return _agenda(repo, c.when.day ?? dayOnly(now));
      case Ask.note:
        return _note(repo, c.text);
      case Ask.hug:
        return _hug(repo);
      default:
        return const Reply('Non ho capito.');
    }
  }

  // --- liste

  /// La lista che somiglia di più al nome detto. Le liste segrete restano
  /// segrete: Marcello non le vede.
  Item? _pickList(List<Item> all, String name) {
    final open = all.where((l) => !l.flag('locked')).toList();
    if (name.isEmpty || roots(name).contains('spes')) {
      for (final l in open) {
        if (roots(l.str('name')).contains('spes')) return l;
      }
      for (final l in open) {
        if (l.flag('shop') || l.str('icon') == '🛒') return l;
      }
      if (name.isEmpty && open.length == 1) return open.first;
      return null;
    }
    Item? best;
    var top = 0.0;
    for (final l in open) {
      final k = likeness(name, l.str('name'));
      if (k > top) {
        top = k;
        best = l;
      }
    }
    return top >= .5 ? best : null;
  }

  Future<Reply> _listAdd(Repo repo, Cmd c) async {
    if (c.items.isEmpty) {
      return const Reply('Cosa aggiungo?', again: true);
    }
    final lists = await _all(repo.col('lists'));
    var l = _pickList(lists, c.list);
    if (l == null && c.list.isNotEmpty && !roots(c.list).contains('spes')) {
      return Reply('Non trovo la lista ${c.list}. Creala in Ukeep e riprova.');
    }
    final undo = <DocumentReference>[];
    if (l == null) {
      final ref = repo.col('lists').doc();
      const data = {'name': 'Spesa', 'icon': '🛒', 'shop': true};
      await _wait(ref.set({...data, ..._stamp}));
      l = Item(ref.id, data);
      undo.add(ref);
    }
    final shop = l.flag('shop') || l.str('icon') == '🛒';
    final sub = SubItems(repo, 'lists', l.id, 'items');
    final writes = <Future<void>>[];
    final base = DateTime.now().millisecondsSinceEpoch;
    final said = <String>[];
    for (var i = 0; i < c.items.length; i++) {
      final (q, t) = shop ? parseQty(c.items[i]) : (1, c.items[i]);
      final ref = sub.ref.doc();
      undo.insert(0, ref);
      said.add(q > 1 ? '$q $t' : t);
      writes.add(ref.set({
        't': t,
        'd': false,
        'o': base + i,
        'by': _uid,
        if (q != 1) 'q': q,
        if (shop) 'cat': guessDept(t).key,
      }));
    }
    await _wait(Future.wait(writes));
    _undo = () => Future.wait(undo.map((r) => r.delete()));
    final what = _join(said);
    Feed.log(repo,
        icon: l.str('icon', '📝'),
        text: 'ha aggiunto $what a ${l.str('name')}',
        tag: 'list_${l.id}');
    return Reply('Fatto: $what, nella lista ${l.str('name')}.');
  }

  Future<Reply> _listRead(Repo repo, String name) async {
    final l = _pickList(await _all(repo.col('lists')), name);
    if (l == null) return const Reply('Non trovo questa lista.');
    final items = (await _all(repo.col('lists').doc(l.id).collection('items')))
        .where((i) => !i.flag('d'))
        .toList()
      ..sort((a, b) => ((a.data['o'] as num?) ?? 0)
          .compareTo((b.data['o'] as num?) ?? 0));
    if (items.isEmpty) return Reply('La lista ${l.str('name')} è vuota.');
    final t = [
      for (final i in items.take(12))
        ((i.data['q'] as num?) ?? 1) > 1
            ? '${i.data['q']} ${i.str('t')}'
            : i.str('t')
    ];
    final more = items.length - t.length;
    return Reply(more > 0
        ? 'In ${l.str('name')} c’è: ${t.join(', ')} e altre $more cose.'
        : 'In ${l.str('name')} c’è: ${_join(t)}.');
  }

  // --- oggetti: couples/{id}/things/{chiave}: name, place, at, by

  Future<Reply> _store(Repo repo, Cmd c) async {
    final key = thingKey(c.text);
    if (key.isEmpty) return const Reply('Che cosa hai messo via?', again: true);
    final ref = repo.col('things').doc(key);
    final old = await _doc(ref);
    await _wait(ref.set({
      'name': bare(c.text),
      'place': c.place,
      'at': Timestamp.now(),
      'by': _uid,
    }));
    _undo = () => old == null ? ref.delete() : ref.set(old);
    return Reply('Me lo ricordo: ${c.text}, ${c.place}.');
  }

  Future<Reply> _find(Repo repo, String what) async {
    Item? best;
    var top = 0.0;
    for (final t in await _all(repo.col('things'))) {
      final k = likeness(what, t.str('name'));
      final newer = best != null &&
          k == top &&
          (t.date('at') ?? DateTime(2000))
              .isAfter(best.date('at') ?? DateTime(2000));
      if (k > top || newer) {
        top = k;
        best = t;
      }
    }
    if (best == null || top < .5) {
      return Reply('Non so dove sia. Quando lo metti via dimmi: '
          'ho messo $what nel cassetto.');
    }
    final at = best.date('at');
    final by = best.str('by');
    final who = by == _uid || by.isEmpty
        ? 'Me l’hai detto'
        : 'Me l’ha detto ${Push.instance.nameOf(by)}';
    return Reply('${capitalize(best.str('place'))}.'
        '${at == null ? '' : ' $who ${_ago(at)}.'}');
  }

  // --- attività e promemoria

  /// Ultima attività creata: se la stessa frase arriva di nuovo subito
  /// (risposta non sentita, frase ripetuta) non la duplico.
  String _lastKey = '';
  DateTime _lastAt = DateTime(2000);
  Item? _lastItem;

  Future<Reply> _task(Repo repo, Cmd c,
      {required String? assignee, bool askWhen = false}) async {
    if (c.text.isEmpty) return const Reply('Cosa devo ricordarti?', again: true);
    final title = capitalize(c.text);
    final day = c.when.day;
    final key = '${title.toLowerCase()}|$day|${c.when.time}';
    if (key == _lastKey &&
        DateTime.now().difference(_lastAt) < const Duration(minutes: 3)) {
      _lastAt = DateTime.now();
      if (day != null && c.when.guessed && askWhen) {
        _pending = _lastItem;
        return Reply('L\'ho già segnato: $title ${_when(c.when)}. '
            'Per che giorno? Se non mi dici niente resta ${_dayName(day)}.',
            again: true);
      }
      return Reply('L\'avevo già segnato: $title'
          '${day == null ? '' : ', ${_when(c.when)}'}. Non lo metto due volte.');
    }
    final data = <String, dynamic>{
      'title': title,
      'note': '',
      'due': day == null ? null : Timestamp.fromDate(day),
      'time': day == null ? '' : c.when.time,
      'assignee': assignee,
      'repeat': '',
      'photoId': null,
      'done': false,
    };
    final ref = repo.col('tasks').doc();
    await _wait(ref.set({...data, ..._stamp}));
    final item = Item(ref.id, data);
    _lastKey = key;
    _lastAt = DateTime.now();
    _lastItem = item;
    await NotifService.instance.scheduleOne(item, repo.coupleId);
    _undo = () async {
      await NotifService.instance.cancelOne(ref.id);
      await ref.delete();
    };
    if (assignee == null) {
      Feed.log(repo,
          icon: '✅', text: 'ha aggiunto un\'attività: "$title"', tag: 'tasks');
    }
    if (day == null && askWhen) {
      _pending = item;
      return Reply('Fatto, ho segnato: $title. Per quando?', again: true);
    }
    // ha detto solo l'ora: chiedo il giorno (intanto vale la prossima volta)
    if (day != null && c.when.guessed && askWhen) {
      _pending = item;
      return Reply('Fatto: $title alle ${c.when.time}. Per che giorno? '
          'Se non mi dici niente, ${_dayName(day)}.',
          again: true);
    }
    return Reply(day == null
        ? 'Fatto, l\'ho messo nelle attività: $title.'
        : 'Fatto! $title, ${_when(c.when)}.');
  }

  Future<Reply> _setWhen(Repo repo, When w) async {
    final p = _pending;
    _pending = null;
    if (p == null) {
      return const Reply('Per quella data cosa segno?', again: true);
    }
    final day = w.day ?? dayOnly(DateTime.now());
    // "domani" detto da solo: tengo l'ora che avevo già
    final time = w.time.isNotEmpty ? w.time : p.str('time');
    final data = {'due': Timestamp.fromDate(day), 'time': time};
    await _wait(repo.update('tasks', p.id, data));
    await NotifService.instance
        .scheduleOne(Item(p.id, {...p.data, ...data}), repo.coupleId);
    return Reply('Fatto! ${p.str('title')}, '
        '${_when(When('', day, time))}.');
  }

  Future<Reply> _done(Repo repo, String what) async {
    Item? best;
    var top = 0.0;
    for (final t in await _all(repo.col('tasks'))) {
      if (t.flag('done')) continue;
      final k = likeness(what, t.str('title'));
      if (k > top) {
        top = k;
        best = t;
      }
    }
    final t = best;
    if (t == null || top < .5) {
      return Reply('Non trovo $what tra le attività da fare.');
    }
    await _wait(toggleTask(repo, t));
    await NotifService.instance.cancelOne(t.id);
    _undo = t.str('repeat').isNotEmpty
        ? null
        : () => repo.update(
            'tasks', t.id, {'done': false, 'doneAt': null, 'doneBy': null});
    return Reply('Bravo, ${t.str('title')} è fatto.');
  }

  // --- calendario

  Future<Reply> _event(Repo repo, Cmd c) async {
    final day = c.when.day;
    if (day == null) {
      return const Reply(
          'Mi manca il giorno. Ridimmelo tutto insieme, per esempio: '
          'sabato cena dai miei.',
          again: true);
    }
    final title = capitalize(c.text);
    final ref = repo.col('events').doc();
    await _wait(ref.set({
      'title': title,
      'date': Timestamp.fromDate(day),
      'time': c.when.time,
      'type': 'event',
      'special': false,
      'yearly': false,
      ..._stamp,
    }));
    _undo = ref.delete;
    Feed.log(repo,
        icon: '📅',
        text: 'ha aggiunto in calendario: $title (${fmtDay(day)}'
            '${c.when.time.isEmpty ? '' : ' ${c.when.time}'})',
        tag: 'events');
    return Reply('In calendario: $title, ${_when(c.when)}.');
  }

  Future<Reply> _agenda(Repo repo, DateTime day) async {
    final today = dayOnly(DateTime.now());
    final r = await Future.wait(
        [_all(repo.col('tasks')), _all(repo.col('events'))]);
    final tasks = r[0].where((t) {
      final d = t.date('due');
      final a = t.data['assignee'];
      if (t.flag('done') || d == null || (a != null && a != _uid)) return false;
      return sameDay(d, day) || (sameDay(day, today) && d.isBefore(day));
    }).toList();
    final events = r[1].where((e) => nextOccurrence(e, day) == day).toList();
    final label = capitalize(_dayName(day));
    if (tasks.isEmpty && events.isEmpty) {
      return Reply('$label non hai niente in programma.');
    }
    String line(Item i) => i.str('time').isEmpty
        ? i.str('title')
        : '${i.str('title')} alle ${i.str('time')}';
    int byTime(Item a, Item b) => a.str('time').compareTo(b.str('time'));
    events.sort(byTime);
    tasks.sort(byTime);
    return Reply([
      if (events.isNotEmpty)
        '$label in calendario: ${_join(events.take(6).map(line).toList())}.',
      if (tasks.isNotEmpty)
        'Da fare${events.isEmpty ? ' ${_dayName(day)}' : ''}: '
            '${_join(tasks.take(6).map(line).toList())}'
            '${tasks.length > 6 ? ', e altre ${tasks.length - 6} cose' : ''}.',
    ].join(' '));
  }

  // --- agli altri

  Future<Reply> _note(Repo repo, String text) async {
    final t = capitalize(text);
    final ref = repo.col('notes').doc();
    await _wait(ref.set({
      'text': t,
      'color': 0,
      'read': false,
      'at': FieldValue.serverTimestamp(),
      ..._stamp,
    }));
    _undo = ref.delete;
    Feed.log(repo,
        icon: '📝',
        text: 'ha lasciato un post-it: "$t"',
        pushTitle: '📝 ${Push.instance.myName} ha lasciato un post-it',
        body: t,
        tag: 'notes');
    return Reply('Post-it lasciato: $t.');
  }

  Future<Reply> _hug(Repo repo) async {
    if (!SpaceNow.couple) {
      return const Reply('Gli abbracci funzionano nello spazio di coppia.');
    }
    await _wait(repo.add('hugs', {'at': FieldValue.serverTimestamp()}));
    Feed.log(repo, icon: '🤗', text: 'ha mandato un abbraccio', push: false);
    final me = Push.instance.myName;
    final ok = await Push.instance.toPartner(
        title: '🤗 $me ti pensa',
        body: 'Ti ha mandato un abbraccio',
        tag: 'hug',
        data: {'type': 'hug', 'from': me});
    return Reply(ok
        ? 'Abbraccio mandato a ${Push.instance.partnerName}.'
        : 'L’abbraccio è salvato, ma la notifica non è partita.');
  }

  // --- parole

  String _join(List<String> l) => l.length < 2
      ? l.join()
      : '${l.sublist(0, l.length - 1).join(', ')} e ${l.last}';

  String _dayName(DateTime d) {
    final n = dayOnly(d).difference(dayOnly(DateTime.now())).inHours / 24;
    if (n.round() == 0) return 'oggi';
    if (n.round() == 1) return 'domani';
    return DateFormat('EEEE d MMMM', 'it_IT').format(d);
  }

  String _when(When w) => [
        if (w.day != null) _dayName(w.day!),
        if (w.time.isNotEmpty) 'alle ${w.time}',
      ].join(' ');

  String _ago(DateTime d) {
    final days = (dayOnly(DateTime.now()).difference(dayOnly(d)).inHours / 24)
        .round();
    final h = 'alle ${DateFormat('H:mm').format(d)}';
    if (days == 0) return 'oggi $h';
    if (days == 1) return 'ieri $h';
    if (days < 7) return '${DateFormat('EEEE', 'it_IT').format(d)} $h';
    return 'il ${DateFormat('d MMMM', 'it_IT').format(d)}';
  }
}
