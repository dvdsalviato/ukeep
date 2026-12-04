import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../data/couple_service.dart';
import '../../data/providers.dart';
import '../../data/space.dart';
import 'onboarding_page.dart';

/// Testo da mandare per invitare qualcuno nello spazio.
String inviteMessage(String code, SpaceType type, String name) {
  final where = type.isCouple ? 'il nostro spazio' : '«$name»';
  return 'Entra in $where su Ukeep: ${inviteLink(code)}\n'
      '(oppure apri Ukeep e scrivi il codice $code)';
}

/// Codice invito con copia e condivisione su WhatsApp.
class InviteCard extends StatelessWidget {
  const InviteCard(
      {super.key,
      required this.code,
      required this.type,
      required this.name,
      this.text});
  final String code;
  final SpaceType type;
  final String name;
  final String? text;

  @override
  Widget build(BuildContext context) {
    final msg = inviteMessage(code, type, name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (text != null) ...[
          Text(text!, style: TextStyle(color: UColors.muted)),
          const SizedBox(height: 10),
        ],
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: UColors.bgMid,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              Expanded(
                child: SelectableText(code,
                    style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 6)),
              ),
              IconButton(
                tooltip: 'Copia il codice',
                icon: const Icon(Icons.copy),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: code));
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Codice copiato')));
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ActionChip(
              avatar: const Text('💬'),
              label: const Text('Manda su WhatsApp'),
              onPressed: () => launchUrl(
                  Uri.parse(
                      'https://wa.me/?text=${Uri.encodeComponent(msg)}'),
                  mode: LaunchMode.externalApplication),
            ),
            ActionChip(
              avatar: const Icon(Icons.link, size: 18),
              label: const Text('Copia il link'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: msg));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Invito copiato: incollalo dove vuoi')));
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// Scelta dello spazio: elenco dei miei spazi, nuovo spazio, entra con codice.
Future<void> showSpacesSheet(BuildContext context) =>
    showUSheet(context, const _SpacesSheet());

class _SpacesSheet extends ConsumerWidget {
  const _SpacesSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spaces = ref.watch(mySpacesProvider).value ?? const <SpaceRef>[];
    final active = ref.watch(coupleIdProvider).value;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('I tuoi spazi', style: serif(28)),
        const SizedBox(height: 4),
        Text('Ogni spazio ha le sue attività, liste, spese e calendario.',
            style: TextStyle(color: UColors.muted)),
        const SizedBox(height: 12),
        for (final s in spaces)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: UColors.bgMid,
              child: Text(s.type.emoji, style: const TextStyle(fontSize: 20)),
            ),
            title: Text(s.title,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(
                '${s.type.label} · ${s.count} ${s.count == 1 ? 'persona' : 'persone'}'),
            trailing: s.id == active
                ? Icon(Icons.check_circle, color: UColors.accent)
                : const Icon(Icons.chevron_right),
            onTap: () async {
              Navigator.pop(context);
              if (s.id == active || uid == null) return;
              await ref.read(coupleServiceProvider).switchTo(uid, s.id);
            },
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: pillStyle,
          onPressed: () {
            Navigator.pop(context);
            openNewSpace(context);
          },
          icon: const Icon(Icons.add),
          label: const Text('Nuovo spazio'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(vertical: 16),
            side: BorderSide(color: UColors.dark),
            foregroundColor: UColors.dark,
          ),
          onPressed: () {
            Navigator.pop(context);
            openNewSpace(context, join: true);
          },
          icon: const Icon(Icons.vpn_key_outlined),
          label: const Text('Entra con un codice'),
        ),
      ],
    );
  }
}

/// Crea un altro spazio (o entra in uno) senza lasciare quello aperto.
void openNewSpace(BuildContext context, {bool join = false, String? code}) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) =>
        OnboardingPage(additional: true, startJoin: join, code: code),
  ));
}

/// Pillola con il nome dello spazio aperto: toccandola si cambia spazio.
class SpaceSwitcherChip extends ConsumerWidget {
  const SpaceSwitcherChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(spaceInfoProvider);
    final n = ref.watch(mySpacesProvider).value?.length ?? 1;
    return InkWell(
      borderRadius: BorderRadius.circular(30),
      onTap: () => showSpacesSheet(context),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: UColors.card,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: UColors.muted.withAlpha(60)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(info.type.emoji, style: const TextStyle(fontSize: 16)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(info.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 14.5)),
            ),
            Icon(n > 1 ? Icons.unfold_more : Icons.expand_more,
                size: 18, color: UColors.muted),
          ],
        ),
      ),
    );
  }
}

/// Messaggio fissato in Home (al posto della data della coppia).
Future<void> editPinned(
    BuildContext context, WidgetRef ref, String coupleId, String current) async {
  final t = await askText(context, 'Messaggio fissato', current);
  if (t == null) return;
  await ref.read(coupleServiceProvider).updateSpace(coupleId, {
    'pinned': t.isEmpty
        ? null
        : {'t': t, 'by': FirebaseAuth.instance.currentUser?.uid},
  });
}

String pinnedText(Map<String, dynamic>? doc) {
  final p = doc?['pinned'];
  if (p is Map) return '${p['t'] ?? ''}'.trim();
  return '';
}

/// Cambia nome e tipo dello spazio.
Future<void> editSpace(BuildContext context, WidgetRef ref) =>
    showUSheet(context, const _EditSpace());

class _EditSpace extends ConsumerStatefulWidget {
  const _EditSpace();

  @override
  ConsumerState<_EditSpace> createState() => _EditSpaceState();
}

class _EditSpaceState extends ConsumerState<_EditSpace> {
  late final SpaceInfo _info = ref.read(spaceInfoProvider);
  late final _name = TextEditingController(
      text: (_info.doc['name'] as String?) ?? '');
  late SpaceType _type = _info.type;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    await ref.read(coupleServiceProvider).updateSpace(_info.id, {
      'name': name,
      'type': _type.id,
    });
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Lo spazio', style: serif(28)),
        const SizedBox(height: 14),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          decoration: fieldDeco('Nome', hint: _type.defaultName),
        ),
        const SizedBox(height: 14),
        const Text('Che tipo di spazio è',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final t in SpaceType.values)
              ChoiceChip(
                avatar: Text(t.emoji),
                label: Text(t.label),
                selected: _type == t,
                // una coppia è di due persone
                onSelected: (t.isCouple && _info.count > 2)
                    ? null
                    : (_) => setState(() => _type = t),
              ),
          ],
        ),
        if (_info.count > 2)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Siete in ${_info.count}: non può diventare una coppia.',
                style: TextStyle(color: UColors.muted, fontSize: 12.5)),
          ),
        if (_type.isCouple && !_info.couple)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
                'In coppia tornano abbracci, umore e "insieme da…".',
                style: TextStyle(color: UColors.muted, fontSize: 12.5)),
          ),
        const SizedBox(height: 18),
        FilledButton(
            style: pillStyle, onPressed: _save, child: const Text('Salva')),
      ],
    );
  }
}
