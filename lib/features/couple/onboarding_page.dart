import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/couple_service.dart';
import '../../data/providers.dart';
import '../../data/space.dart';
import 'spaces.dart';

/// Primo avvio (o nuovo spazio): nome → per chi è → nome dello spazio →
/// invita. Oppure: entra con un codice.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage(
      {super.key, this.additional = false, this.startJoin = false, this.code});

  /// true se si crea un altro spazio da dentro l'app (pagina aperta sopra).
  final bool additional;
  final bool startJoin;
  final String? code;

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

enum _Step { pick, name, type, space, invite, join }

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _user = FirebaseAuth.instance.currentUser!;
  late final _myName =
      TextEditingController(text: (_user.displayName ?? '').trim());
  final _spaceName = TextEditingController();
  final _code = TextEditingController();
  late _Step _step;
  SpaceType _type = SpaceType.family;
  DateTime? _since;
  bool _busy = false;
  ({String id, String code})? _created;
  Map<String, dynamic>? _invite;

  @override
  void initState() {
    super.initState();
    final c = widget.code ?? (widget.additional ? null : pendingInvite);
    if (c != null) _code.text = c;
    if (widget.startJoin || c != null) {
      _step = _Step.join;
      if (c != null) _lookup();
    } else if (widget.additional) {
      _step = _Step.type;
    } else {
      _step = _Step.pick;
    }
  }

  @override
  void dispose() {
    _myName.dispose();
    _spaceName.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _go(_Step s) => setState(() => _step = s);

  Future<void> _saveName() async {
    final n = _myName.text.trim();
    if (n.isEmpty) return;
    if (n != (_user.displayName ?? '').trim()) {
      await _user.updateDisplayName(n);
    }
    await FirebaseFirestore.instance
        .collection('users')
        .doc(_user.uid)
        .set({'name': n}, SetOptions(merge: true));
  }

  Future<void> _create() async {
    final svc = ref.read(coupleServiceProvider);
    final name = _spaceName.text.trim().isEmpty
        ? _type.defaultName
        : _spaceName.text.trim();
    // non si apre subito: prima la pagina per invitare
    final r = await svc.createSpace(FirebaseAuth.instance.currentUser!,
        type: _type, name: name, open: false);
    if (_type.isCouple && _since != null) {
      await FirebaseFirestore.instance
          .collection('couples')
          .doc(r.id)
          .update({'since': Timestamp.fromDate(_since!)});
    }
    _created = r;
    _go(_Step.invite);
  }

  Future<void> _open(String id) async {
    pendingInvite = null;
    if (widget.additional && mounted) Navigator.of(context).pop();
    await ref.read(coupleServiceProvider).switchTo(_user.uid, id);
  }

  Future<void> _lookup() async {
    final d = await ref.read(coupleServiceProvider).lookupInvite(_code.text);
    if (mounted) setState(() => _invite = d);
  }

  Future<void> _join() async {
    // joinSpace apre anche lo spazio
    await ref
        .read(coupleServiceProvider)
        .joinSpace(FirebaseAuth.instance.currentUser!, _code.text);
    pendingInvite = null;
    if (widget.additional && mounted) Navigator.of(context).pop();
  }

  // ------------------------------------------------------------ passaggi

  Widget _title(String t, [String? sub]) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t, textAlign: TextAlign.center, style: serif(34)),
          if (sub != null) ...[
            const SizedBox(height: 10),
            Text(sub,
                textAlign: TextAlign.center,
                style: TextStyle(color: UColors.muted, fontSize: 16)),
          ],
          const SizedBox(height: 24),
        ],
      );

  Widget _pick() {
    final spaces = ref.watch(mySpacesProvider).value ?? const <SpaceRef>[];
    final first = (_user.displayName ?? '').split(' ').first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: Image.asset('assets/logo.png', width: 110)),
        const SizedBox(height: 12),
        _title('Ciao${first.isEmpty ? '' : ', $first'}',
            spaces.isEmpty
                ? 'Ukeep è il posto per le cose da fare insieme: in coppia, '
                    'in famiglia o tra coinquilini.'
                : 'Scegli quale spazio aprire, oppure creane uno nuovo.'),
        for (final s in spaces)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: UCard(
              onTap: _busy ? null : () => _run(() => _open(s.id)),
              child: Row(
                children: [
                  Text(s.type.emoji, style: const TextStyle(fontSize: 28)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.title, style: serif(22)),
                        Text(
                            '${s.type.label} · ${s.count} ${s.count == 1 ? 'persona' : 'persone'}',
                            style: TextStyle(color: UColors.muted)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        if (spaces.isNotEmpty) const SizedBox(height: 10),
        FilledButton(
          style: pillStyle,
          onPressed: () => _go(_Step.name),
          child: Text(spaces.isEmpty ? 'Iniziamo' : 'Crea un nuovo spazio'),
        ),
        const SizedBox(height: 10),
        _outlined('Ho un codice invito', () => _go(_Step.join)),
      ],
    );
  }

  Widget _outlined(String label, VoidCallback? onTap) => OutlinedButton(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(vertical: 16),
          side: BorderSide(color: UColors.dark),
          foregroundColor: UColors.dark,
        ),
        onPressed: onTap,
        child: Text(label),
      );

  Widget _nameStep() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title('Come ti chiami?',
              'Così gli altri sapranno chi ha fatto cosa.'),
          TextField(
            controller: _myName,
            autofocus: _myName.text.isEmpty,
            textCapitalization: TextCapitalization.words,
            decoration: fieldDeco('Il tuo nome'),
          ),
          const SizedBox(height: 20),
          FilledButton(
            style: pillStyle,
            onPressed: _busy
                ? null
                : () => _run(() async {
                      await _saveName();
                      _go(_Step.type);
                    }),
            child: const Text('Avanti'),
          ),
        ],
      );

  Widget _typeStep() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title('Per chi è questo spazio?',
              'Potrai crearne altri quando vuoi e passare dall\'uno all\'altro.'),
          for (final t in SpaceType.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: UCard(
                onTap: () {
                  _type = t;
                  _spaceName.text = t.isCouple ? '' : t.defaultName;
                  _go(_Step.space);
                },
                child: Row(
                  children: [
                    Text(t.emoji, style: const TextStyle(fontSize: 30)),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.label, style: serif(22)),
                          Text(t.pitch,
                              style: TextStyle(color: UColors.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
          _outlined('Ho un codice invito', () => _go(_Step.join)),
        ],
      );

  Widget _spaceStep() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title('${_type.emoji} Come lo chiamate?',
              _type.isCouple
                  ? 'Facoltativo: lo vedete solo voi due.'
                  : 'Es. "Casa Rossi", "Via Roma 12", "Calcetto del giovedì".'),
          TextField(
            controller: _spaceName,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: fieldDeco('Nome dello spazio', hint: _type.defaultName),
          ),
          if (_type.isCouple) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: const Text('💛'),
                label: Text(_since == null
                    ? 'Da quando state insieme? (facoltativo)'
                    : 'Insieme dal ${fmtDay(_since!)} ${_since!.year}'),
                onPressed: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _since ?? now,
                    firstDate: DateTime(1980),
                    lastDate: now,
                    helpText: 'Da quando state insieme?',
                  );
                  if (d != null) setState(() => _since = d);
                },
              ),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            style: pillStyle,
            onPressed: _busy ? null : () => _run(_create),
            child: const Text('Crea lo spazio'),
          ),
        ],
      );

  Widget _inviteStep() {
    final c = _created!;
    final name = _spaceName.text.trim().isEmpty
        ? _type.defaultName
        : _spaceName.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('Invita ${_type.inviteWho}',
            _type.isCouple
                ? 'Manda il link o il codice al partner: entrando, vedrete '
                    'tutto insieme.'
                : 'Manda il link o il codice: chi entra vede attività, liste, '
                    'spese e calendario dello spazio. Potete essere fino a '
                    '${_type.maxMembers}.'),
        UCard(child: InviteCard(code: c.code, type: _type, name: name)),
        const SizedBox(height: 10),
        Text('Puoi invitare anche più tardi, dal Profilo.',
            textAlign: TextAlign.center,
            style: TextStyle(color: UColors.muted, fontSize: 13)),
        const SizedBox(height: 20),
        FilledButton(
          style: pillStyle,
          onPressed: _busy ? null : () => _run(() => _open(c.id)),
          child: const Text('Entra in Ukeep'),
        ),
      ],
    );
  }

  Widget _joinStep() {
    final inv = _invite;
    final t = spaceTypeFrom(inv?['type']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title('Entra con il codice',
            'Te l\'ha mandato chi ha creato lo spazio (6 lettere o numeri, '
                'oppure il link).'),
        TextField(
          controller: _code,
          autofocus: _code.text.isEmpty,
          textCapitalization: TextCapitalization.characters,
          decoration: fieldDeco('Codice invito'),
          onChanged: (v) {
            if (CoupleService.cleanCode(v).length >= 6) {
              _lookup();
            } else if (_invite != null) {
              setState(() => _invite = null);
            }
          },
        ),
        if (inv != null) ...[
          const SizedBox(height: 12),
          UCard(
            child: Row(
              children: [
                Text(t.emoji, style: const TextStyle(fontSize: 28)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                      inv['name'] == null
                          ? 'Spazio trovato'
                          : '${spaceTitle(inv)} · ${t.label}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 16)),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
        FilledButton(
          style: pillStyle,
          onPressed: _busy
              ? null
              : () => _run(() async {
                    if (!widget.additional) await _saveName();
                    await _join();
                  }),
          child: const Text('Entra'),
        ),
      ],
    );
  }

  _Step? get _back => switch (_step) {
        _Step.pick => null,
        _Step.name => _Step.pick,
        _Step.type => widget.additional ? null : _Step.name,
        _Step.space => _Step.type,
        _Step.invite => null,
        _Step.join =>
          widget.additional ? (widget.startJoin ? null : _Step.type) : _Step.pick,
      };

  @override
  Widget build(BuildContext context) {
    final body = switch (_step) {
      _Step.pick => _pick(),
      _Step.name => _nameStep(),
      _Step.type => _typeStep(),
      _Step.space => _spaceStep(),
      _Step.invite => _inviteStep(),
      _Step.join => _joinStep(),
    };
    final back = _back;
    return PopScope(
      canPop: back == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && back != null) _go(back);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: back != null
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => _go(back))
              : (widget.additional ? const CloseButton() : null),
          actions: [
            if (!widget.additional)
              TextButton(
                onPressed: () => ref.read(authServiceProvider).signOut(),
                child: const Text('Esci'),
              ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            children: [body],
          ),
        ),
      ),
    );
  }
}
