/// Capisce le frasi dette a Marcello. Solo Dart: niente internet, niente
/// Flutter, così si può provare con i test (test/marcello_test.dart).

enum Ask {
  none, unknown, bye, undo, help, clock, hug,
  where, stored, listRead, listAdd, agenda,
  remind, event, done, note, task, whenOnly,
}

class Cmd {
  const Cmd(this.ask,
      {this.text = '',
      this.items = const [],
      this.place = '',
      this.list = '',
      this.when = const When('', null, ''),
      this.shared = false});
  final Ask ask;
  final String text;
  final List<String> items;
  final String place;

  /// Nome della lista ('' = non detto).
  final String list;
  final When when;

  /// "Ricordaci": vale per tutti, non solo per me.
  final bool shared;
}

/// Una data trovata nella frase: [rest] è la frase senza la data.
class When {
  const When(this.rest, this.day, this.time, {this.guessed = false});
  final String rest;
  final DateTime? day;

  /// true se il giorno non è stato detto: c'era solo l'ora e ho scelto io
  /// la prossima volta che capita (oggi o domani).
  final bool guessed;

  /// "HH:mm" oppure ''.
  final String time;
  bool get found => day != null || time.isNotEmpty;
}

const _numbers = <String, int>{
  'un': 1, 'uno': 1, 'una': 1, "un'": 1, 'due': 2, 'tre': 3, 'quattro': 4,
  'cinque': 5, 'sei': 6, 'sette': 7, 'otto': 8, 'nove': 9, 'dieci': 10,
  'undici': 11, 'dodici': 12, 'quindici': 15, 'venti': 20, 'trenta': 30,
  'quaranta': 40, 'quarantacinque': 45,
};
const _months = [
  'gennaio', 'febbraio', 'marzo', 'aprile', 'maggio', 'giugno', 'luglio',
  'agosto', 'settembre', 'ottobre', 'novembre', 'dicembre'
];
const _days = [
  'luned', 'marted', 'mercoled', 'gioved', 'venerd', 'sabato', 'domenica'
];

final _numAlt = (_numbers.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length)))
    .join('|');

// \b non vale con le lettere accentate: uso questi confini.
const _s = r'(?<![\wàèéìòù])';
const _e = r'(?![\wàèéìòù])';

RegExp _r(String p) => RegExp(p, caseSensitive: false);

int? _num(String? s) =>
    s == null ? null : (int.tryParse(s) ?? _numbers[s.toLowerCase()]);

String _tidy(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

String hhmm(int h, int m) =>
    '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

final _inRe = _r('$_s(?:tra|fra)\\s+(?:(mezz\\W?\\s?ora)|(\\d+|$_numAlt)\\s*'
    '(minut[oi]|or[ae]|giorn[oi]|settiman[ae]|mes[ei])(\\s+e\\s+mezza)?)$_e');
final _relRe = _r('$_s(dopodomani|domani|oggi|stasera|stamattina|stanotte|'
    'questa sera|questa mattina|questo pomeriggio)$_e');
final _weekRe = _r('$_s(?:(?:per|questo|questa|il|la|prossimo|prossima)\\s+)*'
    "(luned|marted|mercoled|gioved|venerd|sabato|domenica)(?:[iì]'?)?"
    '(?:\\s+prossim[oa])?$_e');
final _dateRe = _r("$_s(?:(?:per|entro|a partire da)\\s+)?"
    "(?:(?:luned|marted|mercoled|gioved|venerd)[iì]'?\\s+|(?:sabato|domenica)\\s+)?"
    "(?:il\\s+|l'\\s*|giorno\\s+)?(\\d{1,2}|primo|$_numAlt)\\s+(?:di\\s+)?"
    '(${_months.join('|')})(?:\\s+(?:del\\s+)?(\\d{4}))?$_e');
final _slashRe = _r('$_s(?:il\\s+)?(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}))?$_e');
final _ofMonthRe = _r('$_s(?:per\\s+)?il\\s+(?:giorno\\s+)?(\\d{1,2})$_e');
final _noonRe = _r('$_s(?:a|per)\\s+(mezzogiorno|mezzanotte)$_e');
final _timeRe = _r("$_s(?:(?:alle|per le|dalle|verso le|all'|ore|h)\\s*(?:ore\\s+)?)"
    '(\\d{1,2}|$_numAlt)(?:[:.](\\d{2})|\\s+(e|meno)\\s+'
    '(\\d{1,2}|mezza|mezzo|un quarto|tre quarti|$_numAlt))?$_e');
/// "14:30" o "14.30" detto senza "alle".
final _clockRe = _r('$_s(\\d{1,2})[:.](\\d{2})$_e');

/// Parole rimaste attaccate al titolo dopo aver tolto data e ora.
final _danglingStart = _r(r"^(?:(?:(?:per|con|il|lo|la|i|gli|le|alle|ore|di|del|"
    r'della|a|al|alla|e|entro|verso|giorno|che|da|un|una|uno)(?![\wàèéìòù])'
    r"|l'|all'|[:,-])\s*)+");
final _danglingEnd = _r(r"(?:\s+(?:per|con|il|la|alle|ore|di|del|della|a|al|"
    r'alla|e|entro|verso|giorno|da)|\s*[,:-])+$');

/// Il titolo pulito: senza "con la", "per il", "alle"… rimasti ai bordi.
String cleanTitle(String s) =>
    _tidy(s).replaceFirst(_danglingStart, '').replaceFirst(_danglingEnd, '').trim();

final _partRe = _r('$_s(?:di|del|della|in|la|nel)?\\s*(mattina|mattino|'
    'pomeriggio|sera|notte)$_e');

/// Cerca giorno e ora ("domani alle 7 e mezza", "tra dieci minuti"…).
When findWhen(String input, DateTime now) {
  var s = ' $input ';
  DateTime? day;
  int? h;
  var m = 0;
  RegExpMatch? cut(RegExp re) {
    final x = re.firstMatch(s);
    if (x != null) s = s.replaceRange(x.start, x.end, ' ');
    return x;
  }

  final rel = cut(_inRe);
  if (rel != null) {
    var n = _num(rel.group(2)) ?? 1;
    final unit = (rel.group(3) ?? 'minuti').toLowerCase();
    DateTime at;
    if (rel.group(1) != null) {
      at = now.add(const Duration(minutes: 30));
    } else if (unit.startsWith('minut')) {
      at = now.add(Duration(minutes: n));
    } else if (unit.startsWith('or')) {
      at = now.add(Duration(hours: n, minutes: rel.group(4) != null ? 30 : 0));
    } else {
      if (unit.startsWith('settiman')) n *= 7;
      day = unit.startsWith('mes')
          ? DateTime(now.year, now.month + n, now.day)
          : DateTime(now.year, now.month, now.day + n);
      at = now;
    }
    if (day == null) return When(cleanTitle(s), _day(at), hhmm(at.hour, at.minute));
  }

  String part = '';
  final r = day == null ? cut(_relRe) : null;
  if (r != null) {
    final w = r.group(1)!.toLowerCase();
    day = DateTime(now.year, now.month,
        now.day + (w == 'dopodomani' ? 2 : (w == 'domani' ? 1 : 0)));
    if (w.contains('sera')) part = 'sera';
    if (w.contains('mattina')) part = 'mattina';
    if (w.contains('pomeriggio')) part = 'pomeriggio';
    if (w == 'stanotte') part = 'notte';
  }
  RegExpMatch? x;
  if (day == null && (x = cut(_dateRe)) != null) {
    final g = x!.group(1)!.toLowerCase();
    final d = g == 'primo' ? 1 : (_num(g) ?? 1);
    final mo = _months.indexOf(x.group(2)!.toLowerCase()) + 1;
    final y = int.tryParse(x.group(3) ?? '');
    day = DateTime(y ?? now.year, mo, d);
    if (y == null && day.isBefore(_day(now))) day = DateTime(now.year + 1, mo, d);
  }
  if (day == null && (x = cut(_slashRe)) != null) {
    final d = int.parse(x!.group(1)!), mo = int.parse(x.group(2)!);
    final y = int.tryParse(x.group(3) ?? '');
    day = DateTime(y ?? now.year, mo, d);
    if (y == null && day.isBefore(_day(now))) day = DateTime(now.year + 1, mo, d);
  }
  if (day == null && (x = cut(_weekRe)) != null) {
    final i = _days.indexOf(x!.group(1)!.toLowerCase()) + 1;
    var add = (i - now.weekday) % 7;
    if (add == 0) add = 7;
    day = DateTime(now.year, now.month, now.day + add);
  }
  final t = cut(_timeRe);
  if (t != null) {
    h = _num(t.group(1));
    final extra = (t.group(4) ?? '').toLowerCase();
    if (t.group(2) != null) {
      m = int.parse(t.group(2)!);
    } else if (extra.isNotEmpty) {
      m = extra.startsWith('mezz')
          ? 30
          : extra == 'un quarto'
              ? 15
              : extra == 'tre quarti'
                  ? 45
                  : (_num(extra) ?? 0);
      if (t.group(3)!.toLowerCase() == 'meno' && h != null) {
        h = h - 1;
        m = 60 - m;
      }
    }
    if (h != null && (h > 24 || h < 0 || m > 59)) h = null;
    if (h == 24) h = 0;
  }
  if (h == null) {
    final c = cut(_clockRe);
    if (c != null) {
      final hh = int.parse(c.group(1)!), mm = int.parse(c.group(2)!);
      if (hh <= 24 && mm <= 59) {
        h = hh == 24 ? 0 : hh;
        m = mm;
      }
    }
  }
  final noon = h == null ? cut(_noonRe) : null;
  final isNoon = noon != null;
  if (noon != null) {
    if (noon.group(1)!.toLowerCase() == 'mezzogiorno') {
      h = 12;
    } else {
      h = 23;
      m = 59;
    }
  }
  if (day == null && (x = cut(_ofMonthRe)) != null) {
    final d = int.parse(x!.group(1)!);
    if (d >= 1 && d <= 31) {
      day = DateTime(now.year, now.month, d);
      if (day.isBefore(_day(now))) day = DateTime(now.year, now.month + 1, d);
    }
  }
  if (day != null || h != null) {
    final p = cut(_partRe);
    if (p != null) part = p.group(1)!.toLowerCase();
  }
  if (part == 'mattino') part = 'mattina';
  if (h == null && part.isNotEmpty) {
    h = const {'mattina': 9, 'pomeriggio': 15, 'sera': 20, 'notte': 23}[part];
  } else if (h != null && !isNoon) {
    if ((part == 'sera' || part == 'pomeriggio') && h < 12) {
      h += 12;
    } else if (part.isEmpty && h >= 1 && h <= 6) {
      h += 12; // "alle 3" vuol dire del pomeriggio
    }
  }
  if (h != null && day == null) {
    // solo l'ora: la prossima volta che capita
    var at = DateTime(now.year, now.month, now.day, h, m);
    if (!at.isAfter(now) && part.isEmpty && h < 12) {
      final pm = at.add(const Duration(hours: 12));
      if (pm.isAfter(now)) at = pm;
    }
    if (!at.isAfter(now)) {
      at = DateTime(at.year, at.month, at.day + 1, at.hour, at.minute);
    }
    return When(cleanTitle(s), _day(at), hhmm(at.hour, at.minute),
        guessed: true);
  }
  final rest = (day != null || h != null) ? cleanTitle(s) : _tidy(s);
  return When(rest, day, h == null ? '' : hhmm(h, m));
}

final _art = _r(r"^(?:(?:anche|pure|il|lo|la|i|gli|le|uno|una|un(?!\s+(?:chil|litr|pacc|ett|mazz|barattol|bottigli))|del|dello|della|dei|degli|delle|po'\s+di)\s+|(?:dell|un|l)['’]\s*)+");

/// Senza articolo: "il latte" → "latte".
String bare(String s) => _tidy(s).replaceFirst(_art, '').trim();

/// "due birre, il latte e le uova" → ["2 birre", "latte", "uova"].
List<String> splitItems(String s) => s
    .split(_r(r'\s*,\s*(?:e\s+)?|\s+ed?\s+|\s+più\s+'))
    .map(bare)
    .where((e) => e.isNotEmpty)
    .map((e) {
      final i = e.indexOf(' ');
      final n = i > 0 ? _numbers[e.substring(0, i).toLowerCase()] : null;
      return n != null && n > 1 ? '$n${e.substring(i)}' : e;
    })
    .toList();

String _plain(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[àá]'), 'a')
    .replaceAll(RegExp('[èé]'), 'e')
    .replaceAll(RegExp('[ìí]'), 'i')
    .replaceAll(RegExp('[òó]'), 'o')
    .replaceAll(RegExp('[ùú]'), 'u');

const _small = {
  'il', 'lo', 'la', 'i', 'gli', 'le', 'l', 'un', 'uno', 'una', 'di', 'del',
  'dello', 'della', 'dell', 'dei', 'degli', 'delle', 'da', 'mio', 'mia',
  'miei', 'mie', 'nostro', 'nostra', 'e', 'a', 'al', 'alla', 'per', 'lista'
};

/// Le parole che contano, senza finale: "le chiavi" e "la chiave" → {chiav}.
Set<String> roots(String s) => _plain(s)
    .split(RegExp(r'[^a-z0-9]+'))
    .where((w) => w.isNotEmpty && !_small.contains(w))
    .map((w) => w.length > 3 ? w.replaceFirst(RegExp(r'h?[aeiou]$'), '') : w)
    .toSet();

/// Quanto due nomi si somigliano: 0 = per niente, 1 = uguali.
double likeness(String a, String b) {
  final x = roots(a), y = roots(b);
  if (x.isEmpty || y.isEmpty) return 0;
  final both = x.intersection(y).length;
  if (both == 0) return 0;
  final small = x.length < y.length ? x.length : y.length;
  final big = x.length > y.length ? x.length : y.length;
  return both < small ? 0.3 * both / big : 0.5 + 0.5 * both / big;
}

/// Id fisso di un oggetto: rimesso altrove, si aggiorna e non si duplica.
String thingKey(String s) => (roots(s).toList()..sort()).join('_');

const _prep = r"(?:nell['’]|sull['’]|all['’]|dall['’]|(?:nel|nello|nella|nei|"
    r'negli|nelle|in|su|sul|sullo|sulla|sui|sugli|sulle|sotto|sopra|dentro|'
    r'dietro|accanto|vicino|davanti|al|allo|alla|ai|alle|a|da|dal|dalla|fuori|'
    r'tra|fra)\s)';
final _storedRe = _r(r"^(?:l['’]\s*)?(?:(?:ho|abbiamo|ha)\s+)?(?:messo|messa|lasciato|lasciata|"
    r'appoggiato|spostato|nascosto|parcheggiato|riposto|conservato)\s+(.+?)\s+'
    '($_prep.+)\$');
final _isInRe = _r(r"^(.+?)\s+(?:è|sono|sta|stanno|si trova|si trovano)\s+" '($_prep.+)\$');
final _whereRe = _r(r"^(?:(?:sai|ricordi|ti ricordi|mi dici|dimmi)\s+)?dov(?:e\s+|['’]\s*|(?=è))"
    r"(?:(?:è|sono|stanno|sta|si trovano|si trova|(?:ho|abbiamo|hai|ha)\s+"
    r'(?:messo|lasciato|appoggiato|parcheggiato|nascosto|spostato))\s+)?(.+)$');

const _verb = r'(?:aggiungimi|aggiungi|mettimi|metti|scrivimi|scrivi|segnami|'
    r'segnati|segna|inserisci|aggiungere)';
final _addToRe = _r('^$_verb\\s+(.+?)\\s+(?:al|alla|nella|sulla|in|a|nel)\\s+'
    r"(?:mia\s+|nostra\s+)?(?:lista(?:\s+(?:dell['’]\s*|(?:del|della|dello|dei|delle|di|per la|per il|per)\s+)?(.+))?|(spesa))$");
final _addToFirstRe = _r('^$_verb\\s+(?:alla|nella|sulla)\\s+'
    r'(?:lista della spesa|spesa|lista)\s+(.+)$');
final _buyRe = _r(r'^(?:devo|dobbiamo|bisogna|da|compra|comprare)\s*(?:comprare|prendere al supermercato)?\s+(.+)$');
final _missRe = _r(r"^(?:manca|mancano|servono|serve|(?:è|sono)?\s*finit[oaie])\s+(.+)$");
final _remindRe = _r(r'^(?:ricordami|ricordaci|ricordati|ricorda|avvisami|avvisaci|'
    r'promemoria|mi ricordi)\s+(.+)$');
final _lead = _r(r"^(?:(?:(?:di|che|devo|dobbiamo|a|da|per|del|della|il|lo|la|"
    r"le|i|gli|un|una|uno|con)(?![\wàèéìòù])|l'|:)\s*)+");

Cmd parseMarcello(String raw, DateTime now) {
  var s = _tidy(raw.replaceAll(RegExp(r'[?!;"]'), ' ').replaceAll('’', "'"));
  if (_r(r'^buon ?giorno,? marcello').hasMatch(s)) return Cmd(Ask.agenda, when: findWhen('', now));
  s = s.replaceFirst(_r(r'^(?:oi|ehi|hey|ei|ok|oh|ciao)?\s*,?\s*marcello\s*,?\s*'), '');
  s = s.replaceFirst(_r(r'\s*(?:,?\s*(?:per favore|per piacere|grazie))?\s*\.?$'), '');
  if (s.isEmpty) return const Cmd(Ask.none);
  bool has(String p) => _r(p).hasMatch(s);

  if (has(r"^(?:annulla|cancella(?: l'ultim[oa]| tutto)?|torna indietro|no,? sbagliato)$")) {
    return const Cmd(Ask.undo);
  }
  if (has(r'^(?:niente|nulla|lascia stare|lascia perdere|stop|basta|chiudi|grazie|no|ok|a posto)$')) {
    return const Cmd(Ask.bye);
  }
  if (has(r'(?:cosa|che) (?:sai|puoi) fare|^aiuto$|^aiutami$|come funzioni|cosa posso (?:dirti|chiederti)')) {
    return const Cmd(Ask.help);
  }
  if (has(r'che (?:ore sono|ora è|giorno è)')) return const Cmd(Ask.clock);
  if (has(r'^(?:manda|invia|dai|fai|mandale|mandagli)\b.*abbraccio')) {
    return const Cmd(Ask.hug);
  }

  final wh = _whereRe.firstMatch(s);
  if (wh != null) return Cmd(Ask.where, text: _tidy(wh.group(1)!));

  // "ricordati che ho messo…" vale come "ho messo…"
  final told = s.replaceFirst(
      _r(r'^(?:ricordati|ricorda|segnati|segna|sappi)\s+che\s+'), '');
  final st = _storedRe.firstMatch(told) ??
      (has(r'^(?:cosa|che|chi|quando|quanto|come)\b') ? null : _isInRe.firstMatch(told));
  if (st != null && !_r(r'\blista\b|\bspesa$|calendario').hasMatch(st.group(2)!)) {
    return Cmd(Ask.stored, text: _tidy(st.group(1)!), place: _tidy(st.group(2)!));
  }

  // --- leggere una lista
  if (has(r"^(?:leggi|leggimi|dimmi|fammi (?:sentire|vedere)|che cosa|cosa|che)\b") &&
      has(r'\blista\b|\bspesa\b|\bcomprare\b|\bmanca\b')) {
    final l = _r(r"\blista\s+(?:dell'\s*|(?:del|della|dello|dei|delle|di|per la|per il|per)\s+)?(.+)$").firstMatch(s);
    return Cmd(Ask.listRead, list: l == null ? 'spesa' : _tidy(l.group(1)!));
  }
  // --- la giornata
  if (has(r'^buon ?giorno$') ||
      has(r"^(?:che cosa|cosa|che|quali|dimmi|leggimi|ho|abbiamo)\b.*(?:devo fare|dobbiamo fare|impegn|programm|da fare|calendario|attività|appuntament|c'è|abbiamo|succede)")) {
    return Cmd(Ask.agenda, when: findWhen(s, now));
  }

  final re = _remindRe.firstMatch(s);
  if (re != null) {
    final w = findWhen(re.group(1)!, now);
    return Cmd(Ask.remind,
        text: _tidy(w.rest.replaceFirst(_lead, '')),
        when: w,
        shared: has(r'^(?:ricordaci|avvisaci)'));
  }

  // --- liste
  final f = _addToFirstRe.firstMatch(s);
  if (f != null) {
    return Cmd(Ask.listAdd, items: splitItems(f.group(1)!), list: 'spesa');
  }
  final a = _addToRe.firstMatch(s);
  if (a != null) {
    return Cmd(Ask.listAdd,
        items: splitItems(a.group(1)!),
        list: a.group(3) != null ? 'spesa' : _tidy(a.group(2) ?? ''));
  }
  final note = _r(r"^(?:lascia|scrivi|metti|attacca|fai)\s+(?:un\s+|una\s+)?"
          r"(?:post[ -]?it|bigliettino|biglietto|nota)\s*(?:con scritto|che dice|:|,)?\s*(.+)$")
      .firstMatch(s);
  if (note != null) return Cmd(Ask.note, text: _tidy(note.group(1)!));

  final done = _r(r'^(?:(?:ho|abbiamo)\s+(?:fatto|finito|completato)\s+(?:di\s+)?|spunta\s+|completa\s+)(.+)$')
          .firstMatch(s) ??
      _r(r'^(?:segna|metti)\s+(.+?)\s+(?:come\s+)?(?:fatt[oaie]|completat[oaie])$').firstMatch(s);
  if (done != null) return Cmd(Ask.done, text: _tidy(done.group(1)!));

  final w = findWhen(s, now);
  final buy = (has(r'^(?:devo|dobbiamo|bisogna|da)\s+comprare|^(?:compra|comprare)\s')
          ? _buyRe.firstMatch(s)
          : null) ??
      _missRe.firstMatch(s);
  if (buy != null && !w.found) {
    return Cmd(Ask.listAdd, items: splitItems(buy.group(1)!), list: 'spesa');
  }

  if (w.found && w.rest.isEmpty) return Cmd(Ask.whenOnly, when: w);
  final verb = _r('^$_verb\\s+|^(?:crea|nuova|nuovo)\\s+').firstMatch(w.rest);
  final cal = _r(r'\s*(?:in|nel|sul)\s+calendario|(?:un\s+)?evento\s*:?\s*');
  final toCal = cal.hasMatch(w.rest);
  final toTask = _r(r"^(?:(?:un'|una|nuova|crea|\s)*)(?:attività|compito)(?![\wàèéìòù])\s*:?")
      .firstMatch(w.rest.substring(verb?.end ?? 0));
  var body = w.rest.substring(verb?.end ?? 0);
  if (toTask != null) body = body.substring(toTask.end);
  final must = _r(r'^(?:devo|dobbiamo|bisogna)\s+').firstMatch(body);
  if (must != null) body = body.substring(must.end);
  body = cleanTitle(body.replaceAll(cal, ' '));
  if (body.isEmpty) return const Cmd(Ask.unknown);
  if (toCal && w.day == null) return Cmd(Ask.event, text: body);
  if (toTask != null || must != null || (verb != null && w.day == null)) {
    return Cmd(Ask.task, text: body, when: w);
  }
  // "sabato cena dai miei": una data e poco altro va in calendario
  if (w.day != null) return Cmd(Ask.event, text: body, when: w);
  return const Cmd(Ask.unknown);
}
