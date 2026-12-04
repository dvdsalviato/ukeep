import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_service.dart';
import 'couple_service.dart';
import 'repo.dart';
import 'space.dart';

final authServiceProvider = Provider((ref) => AuthService());
final coupleServiceProvider = Provider((ref) => CoupleService());

final authStateProvider = StreamProvider<User?>(
  (ref) => FirebaseAuth.instance.authStateChanges(),
);

/// Il mio documento users/{uid}.
final userDocProvider = StreamProvider<Map<String, dynamic>?>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(null);
  return ref.watch(coupleServiceProvider).watchUser(user.uid);
});

/// Lo spazio aperto ora (coppia, famiglia, coinquilini…).
final coupleIdProvider = StreamProvider<String?>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(null);
  return ref
      .watch(coupleServiceProvider)
      .watchUser(user.uid)
      .map((d) => d?['coupleId'] as String?);
});

/// Uno spazio di cui faccio parte: id e documento.
class SpaceRef {
  SpaceRef(this.id, this.data);
  final String id;
  final Map<String, dynamic> data;

  SpaceType get type => spaceTypeFrom(data['type']);
  String get title => spaceTitle(data);
  int get count => (data['members'] as List?)?.length ?? 1;
}

/// Tutti i miei spazi, in ordine di nome.
final mySpacesProvider = StreamProvider<List<SpaceRef>>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(<SpaceRef>[]);
  return ref.watch(coupleServiceProvider).watchMySpaces(user.uid).map((l) =>
      [for (final s in l) SpaceRef(s.$1, s.$2)]
        ..sort((a, b) =>
            a.title.toLowerCase().compareTo(b.title.toLowerCase())));
});

final repoProvider = Provider<Repo?>((ref) {
  final id = ref.watch(coupleIdProvider).value;
  return id == null ? null : Repo(id);
});

StreamProvider<List<Item>> _collection(String name) =>
    StreamProvider<List<Item>>((ref) {
      final repo = ref.watch(repoProvider);
      if (repo == null) return Stream.value(<Item>[]);
      return repo.watch(name);
    });

final tasksProvider = _collection('tasks');
final listsProvider = _collection('lists');
final wishesProvider = _collection('wishes');
final eventsProvider = _collection('events');
final projectsProvider = _collection('projects');
final expensesProvider = _collection('expenses');
final pollsProvider = _collection('polls');
final memoriesProvider = _collection('memories');

/// Una collezione di uno spazio qualsiasi, con il campo _space.
final spaceCollectionProvider =
    StreamProvider.family<List<Item>, (String, String)>((ref, k) =>
        Repo(k.$1).watch(k.$2).map((l) => [
              for (final i in l) Item(i.id, {...i.data, '_space': k.$1})
            ]));

/// La stessa collezione da tutti i miei spazi messi insieme.
List<Item> _fromAll(Ref ref, String col) {
  final spaces = ref.watch(mySpacesProvider).value ?? const <SpaceRef>[];
  return [
    for (final s in spaces)
      ...?ref.watch(spaceCollectionProvider((s.id, col))).value,
  ];
}

final allTasksProvider = Provider<List<Item>>((ref) => _fromAll(ref, 'tasks'));
final allEventsProvider =
    Provider<List<Item>>((ref) => _fromAll(ref, 'events'));
final allProjectsProvider =
    Provider<List<Item>>((ref) => _fromAll(ref, 'projects'));

/// Nome dello spazio di una voce (per la vista "Tutti gli spazi").
final spaceNamesProvider = Provider<Map<String, String>>((ref) {
  final spaces = ref.watch(mySpacesProvider).value ?? const <SpaceRef>[];
  return {for (final s in spaces) s.id: s.title};
});

/// L'ultimo abbraccio mandato (da uno dei due).
final lastHugProvider = StreamProvider<Item?>((ref) {
  final repo = ref.watch(repoProvider);
  if (repo == null) return Stream.value(null);
  return repo
      .col('hugs')
      .orderBy('at', descending: true)
      .limit(1)
      .snapshots()
      .map((s) => s.docs.isEmpty
          ? null
          : Item(s.docs.first.id, s.docs.first.data()));
});

/// Il documento couples/{id} (tipo, nome, inviteCode, since, members...).
final coupleDocProvider = StreamProvider<Map<String, dynamic>?>((ref) {
  final id = ref.watch(coupleIdProvider).value;
  if (id == null) return Stream.value(null);
  return ref.watch(coupleServiceProvider).watchCouple(id);
});

/// Gli uid dello spazio aperto, uniti in una stringa (così i profili si
/// ricaricano solo quando cambia davvero chi c'è).
final _memberIdsProvider = Provider<String>((ref) {
  final doc = ref.watch(coupleDocProvider).value;
  return ((doc?['members'] as List?) ?? const []).join(',');
});

/// I profili (nome, foto) delle persone dello spazio aperto.
final membersProvider = StreamProvider<List<Item>>((ref) {
  final repo = ref.watch(repoProvider);
  if (repo == null) return Stream.value(<Item>[]);
  final ids = ref.watch(_memberIdsProvider);
  return repo
      .watchMembers(ids.isEmpty ? const [] : ids.split(','));
});

/// Tipo, nome e numero di persone dello spazio aperto. Tiene aggiornato
/// anche SpaceNow (usato da notifiche e novità).
class SpaceInfo {
  const SpaceInfo(this.id, this.type, this.name, this.count, this.doc);
  final String id;
  final SpaceType type;
  final String name;
  final int count;
  final Map<String, dynamic> doc;

  bool get couple => type.isCouple;
  String get all => count <= 2 ? 'entrambi' : 'tutti';
}

final spaceInfoProvider = Provider<SpaceInfo>((ref) {
  final id = ref.watch(coupleIdProvider).value ?? '';
  final doc = ref.watch(coupleDocProvider).value ?? const <String, dynamic>{};
  final type = spaceTypeFrom(doc['type']);
  final count = (doc['members'] as List?)?.length ?? 1;
  final name = spaceTitle(doc);
  SpaceNow.id = id;
  SpaceNow.type = type;
  SpaceNow.name = name;
  SpaceNow.count = count;
  return SpaceInfo(id, type, name, count, doc);
});
