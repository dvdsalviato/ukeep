import 'repo.dart';

/// Che tipo di spazio condiviso è: cambia parole e funzioni dell'app.
enum SpaceType { couple, family, roommates, group }

SpaceType spaceTypeFrom(Object? v) {
  switch (v) {
    case 'family':
      return SpaceType.family;
    case 'roommates':
      return SpaceType.roommates;
    case 'group':
      return SpaceType.group;
  }
  // gli spazi creati prima dei gruppi non hanno il tipo: sono coppie
  return SpaceType.couple;
}

extension SpaceTypeText on SpaceType {
  String get id => switch (this) {
        SpaceType.couple => 'couple',
        SpaceType.family => 'family',
        SpaceType.roommates => 'roommates',
        SpaceType.group => 'group',
      };

  bool get isCouple => this == SpaceType.couple;

  /// Massimo di persone nello spazio (uguale alle regole Firestore).
  int get maxMembers => isCouple ? 2 : 12;

  String get label => switch (this) {
        SpaceType.couple => 'Coppia',
        SpaceType.family => 'Famiglia',
        SpaceType.roommates => 'Coinquilini',
        SpaceType.group => 'Amici e gruppi',
      };

  String get emoji => switch (this) {
        SpaceType.couple => '💑',
        SpaceType.family => '👨‍👩‍👧',
        SpaceType.roommates => '🏠',
        SpaceType.group => '👥',
      };

  String get pitch => switch (this) {
        SpaceType.couple => 'Voi due: attività, liste, spese e date importanti',
        SpaceType.family => 'Genitori, figli, nonni: la casa organizzata insieme',
        SpaceType.roommates => 'Turni, spesa comune e conti di casa senza litigi',
        SpaceType.group => 'Viaggi, squadre, amici: per qualsiasi gruppo',
      };

  /// Nome proposto quando si crea lo spazio.
  String get defaultName => switch (this) {
        SpaceType.couple => 'Noi due',
        SpaceType.family => 'Famiglia',
        SpaceType.roommates => 'Casa',
        SpaceType.group => 'Gruppo',
      };

  /// Una persona dello spazio quando non si sa il nome ("il partner").
  String get someone => switch (this) {
        SpaceType.couple => 'il partner',
        SpaceType.family => 'un familiare',
        SpaceType.roommates => 'un coinquilino',
        SpaceType.group => 'qualcuno del gruppo',
      };

  /// Gli altri, tutti insieme ("il partner", "la famiglia"…).
  String get others => switch (this) {
        SpaceType.couple => 'il partner',
        SpaceType.family => 'la famiglia',
        SpaceType.roommates => 'i coinquilini',
        SpaceType.group => 'il gruppo',
      };

  /// Chi invitare ("Invita il partner", "Invita i coinquilini").
  String get inviteWho => switch (this) {
        SpaceType.couple => 'il partner',
        SpaceType.family => 'la famiglia',
        SpaceType.roommates => 'i coinquilini',
        SpaceType.group => 'gli amici',
      };
}

/// Lo spazio aperto in questo momento. Serve ai testi scritti fuori dai
/// widget (notifiche, novità): lo aggiorna spaceInfoProvider.
class SpaceNow {
  SpaceNow._();
  static String id = '';
  static String name = '';
  static SpaceType type = SpaceType.couple;
  static int count = 1;

  static bool get couple => type.isCouple;

  /// "entrambi" se siete in due, "tutti" se di più.
  static String get all => count <= 2 ? 'entrambi' : 'tutti';
}

/// Nome dello spazio da mostrare ("Casa Rossi", oppure "Famiglia").
String spaceTitle(Map<String, dynamic>? doc) {
  final n = (doc?['name'] as String?)?.trim() ?? '';
  return n.isEmpty ? spaceTypeFrom(doc?['type']).defaultName : n;
}

String firstNameOf(String? full) =>
    (full ?? '').trim().isEmpty ? '' : full!.trim().split(' ').first;

/// Nome di un membro, oppure "il partner" / "un coinquilino"…
String nameOr(Item? m, {bool cap = false}) {
  final n = firstNameOf(m?.str('name'));
  if (n.isNotEmpty) return n;
  final s = SpaceNow.type.someone;
  return cap ? '${s[0].toUpperCase()}${s.substring(1)}' : s;
}
