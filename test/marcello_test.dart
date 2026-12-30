import 'package:flutter_test/flutter_test.dart';
import 'package:ukeep/features/marcello/marcello_parse.dart';

void main() {
  // giovedì 24 dicembre 2026, 10:00
  final now = DateTime(2026, 12, 24, 10);
  Cmd p(String s) => parseMarcello(s, now);

  test('lista della spesa', () {
    for (final s in [
      'Oi Marcello, aggiungi il latte alla lista della spesa',
      'metti il latte nella spesa',
      'aggiungi alla lista della spesa il latte',
      'manca il latte',
      'devo comprare il latte',
      'compra il latte',
    ]) {
      final c = p(s);
      expect(c.ask, Ask.listAdd, reason: s);
      expect(c.items, ['latte'], reason: s);
      expect(c.list, 'spesa', reason: s);
    }
    expect(p('aggiungi il latte alla lista').list, '');
    expect(p('aggiungi due birre, il pane e le uova alla lista').items,
        ['2 birre', 'pane', 'uova']);
    final v = p('metti il costume nella lista delle vacanze');
    expect([v.ask, v.list], [Ask.listAdd, 'vacanze']);
    expect(p("cosa c'è nella lista della spesa").ask, Ask.listRead);
    expect(p('cosa devo comprare').ask, Ask.listRead);
    expect(p('leggimi la lista delle vacanze').list, 'vacanze');
  });

  test('oggetti', () {
    var c = p("Oi Marcello, ho messo l'accendino nel cassetto della cucina");
    expect([c.ask, c.text, c.place],
        [Ask.stored, "l'accendino", 'nel cassetto della cucina']);
    c = p('ho lasciato le chiavi della macchina sul mobile');
    expect([c.ask, c.text, c.place],
        [Ask.stored, 'le chiavi della macchina', 'sul mobile']);
    expect(p('le chiavi sono nel giubbotto').ask, Ask.stored);
    expect(p('ricordati che ho messo il passaporto in camera').ask, Ask.stored);
    for (final s in [
      "dov'è l'accendino?",
      "Dov’è l’accendino",
      "dove ho messo l'accendino",
      "sai dov'è l'accendino",
    ]) {
      expect([p(s).ask, p(s).text], [Ask.where, "l'accendino"], reason: s);
    }
    expect(p('dove sono le chiavi').text, 'le chiavi');
    expect(thingKey('la chiave'), thingKey('le chiavi'));
    expect(likeness('le chiavi', 'le chiavi della macchina') > .5, true);
    expect(likeness('accendino', 'chiavi'), 0);
  });

  test('promemoria', () {
    var c = p('ricordami domani che devo fare la revisione');
    expect([c.ask, c.text, c.when.day, c.when.time],
        [Ask.remind, 'fare la revisione', DateTime(2026, 12, 25), '']);
    c = p('ricordami di chiamare Mario domani alle 7 e mezza di sera');
    expect([c.text, c.when.day, c.when.time],
        ['chiamare Mario', DateTime(2026, 12, 25), '19:30']);
    c = p('ricordami tra dieci minuti di spegnere il forno');
    expect([c.text, c.when.day, c.when.time],
        ['spegnere il forno', DateTime(2026, 12, 24), '10:10']);
    c = p('ricordami di buttare la pasta');
    expect([c.ask, c.when.found], [Ask.remind, false]);
    expect(p('ricordaci di pagare le bollette lunedì').shared, true);
    expect(p('domani alle 9').ask, Ask.whenOnly);
  });

  test('promemoria: data e ora fuori dal titolo', () {
    for (final s in [
      'ricordami per il 15 febbraio alle 14:30 con la visita medica della palestra',
      'Oi Marcello ricordami il 15 febbraio ore 14:30 la visita medica della palestra',
      'ricordami la visita medica della palestra il 15 febbraio alle 14 e 30',
      'ricordami visita medica della palestra per il 15 di febbraio alle 14.30',
      'ricordami lunedì 15 febbraio alle 14:30 visita medica della palestra',
      'ricordami 15 febbraio 14:30 visita medica della palestra',
    ]) {
      final c = p(s);
      expect([c.ask, c.text, c.when.day, c.when.time],
          [Ask.remind, 'visita medica della palestra', DateTime(2027, 2, 15), '14:30'],
          reason: s);
    }
    var c = p('ricordami alle 18.15 di chiamare la mamma');
    expect([c.text, c.when.time], ['chiamare la mamma', '18:15']);
    c = p('ricordami esame del sangue domani');
    expect([c.text, c.when.day], ['esame del sangue', DateTime(2026, 12, 25)]);
    c = p('ricordami il dentista il 3 marzo');
    expect([c.text, c.when.day], ['dentista', DateTime(2027, 3, 3)]);
    expect(findWhen('ore 11:05', now).time, '11:05');
    expect(findWhen('alle 18', now).guessed, true);
    expect(findWhen('domani alle 18', now).guessed, false);
    expect(findWhen('tra dieci minuti', now).guessed, false);
  });

  test('date e ore', () {
    When w(String s) => findWhen(s, now);
    expect(w('sabato').day, DateTime(2026, 12, 26));
    expect(w('giovedì').day, DateTime(2026, 12, 31));
    expect(w('il 6 gennaio').day, DateTime(2027, 1, 6));
    expect(w('il 28').day, DateTime(2026, 12, 28));
    expect(w('alle 8').time, '20:00');
    expect(w('alle 9 di mattina').day, DateTime(2026, 12, 25));
    expect(w('domani alle 15:30').time, '15:30');
    expect(w('domani alle otto meno un quarto').time, '07:45');
    expect(w("domani all'una").time, '13:00');
    expect(w('stasera').time, '20:00');
    expect(w("tra un'ora").time, '11:00');
    expect(w("tra mezz'ora").time, '10:30');
    expect(w('dopodomani a mezzogiorno').time, '12:00');
    expect(w('tra due settimane').day, DateTime(2027, 1, 7));
  });

  test('calendario, attività e resto', () {
    var c = p('sabato cena dai miei');
    expect([c.ask, c.text, c.when.day],
        [Ask.event, 'cena dai miei', DateTime(2026, 12, 26)]);
    c = p('segna dentista in calendario giovedì alle 10');
    expect([c.ask, c.text, c.when.time], [Ask.event, 'dentista', '10:00']);
    c = p("aggiungi un'attività pulire il garage");
    expect([c.ask, c.text], [Ask.task, 'pulire il garage']);
    c = p('devo lavare la macchina domani');
    expect([c.ask, c.text], [Ask.task, 'lavare la macchina']);
    expect(p('ho fatto la lavatrice').ask, Ask.done);
    expect(p('segna la lavatrice come fatta').text, 'la lavatrice');
    expect(p('cosa devo fare oggi').ask, Ask.agenda);
    expect(p('che impegni ho domani').when.day, DateTime(2026, 12, 25));
    expect(p('Buongiorno Marcello').ask, Ask.agenda);
    expect(p('manda un abbraccio').ask, Ask.hug);
    expect(p('lascia un post-it ti amo').text, 'ti amo');
    expect(p('annulla').ask, Ask.undo);
    expect(p('Oi Marcello').ask, Ask.none);
    expect(p('che ore sono').ask, Ask.clock);
    expect(p('blu banana volante').ask, Ask.unknown);
  });
}
