import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/app_lock.dart';
import '../../core/photo.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/update.dart';
import '../../data/providers.dart';
import '../../data/space.dart';
import '../couple/spaces.dart';
import '../tasks/tasks_page.dart';

class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key, required this.coupleId});
  final String coupleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = FirebaseAuth.instance.currentUser!;
    final couple = ref.watch(coupleDocProvider).value;
    final members = ref.watch(membersProvider).value ?? [];
    final repo = ref.watch(repoProvider);
    final info = ref.watch(spaceInfoProvider);
    final spaces = ref.watch(mySpacesProvider).value ?? const <SpaceRef>[];
    final others = spaces.where((s) => s.id != coupleId).toList();
    final meItem = memberById(members, user.uid);
    final pinned = pinnedText(couple);
    DateTime? since;
    final rawSince = couple?['since'];
    if (rawSince is Timestamp) since = rawSince.toDate();
    final code = couple?['inviteCode'] as String? ?? '…';
    final count = (couple?['members'] as List?)?.length ?? 1;
    final full = count >= info.type.maxMembers;

    return ListView(
      padding: EdgeInsets.only(bottom: 20 + bottomInset(context)),
      children: [
        const PageHeader(title: 'Profilo'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: UCard(
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => changeProfilePhoto(context),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      UAvatar(
                          name: user.displayName,
                          photo: user.photoURL,
                          b64: meItem?.str('photoB64'),
                          size: 72),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                              color: UColors.dark, shape: BoxShape.circle),
                          child: Icon(Icons.photo_camera,
                              size: 14, color: UColors.onDark),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(user.displayName ?? '', style: serif(24)),
                      const SizedBox(height: 2),
                      Text(user.email ?? '',
                          style: TextStyle(color: UColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: UCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(info.type.emoji, style: const TextStyle(fontSize: 24)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(info.name, style: serif(24))),
                    IconButton(
                      tooltip: 'Nome e tipo',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => editSpace(context, ref),
                    ),
                  ],
                ),
                Text(
                    '${info.type.label} · $count ${count == 1 ? 'persona' : 'persone'}',
                    style: TextStyle(color: UColors.muted)),
                const SizedBox(height: 12),
                for (final m in members)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        UAvatar.member(m, size: 36),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                              m.id == user.uid
                                  ? '${firstName(m.str('name')).isEmpty ? 'Tu' : firstName(m.str('name'))} (tu)'
                                  : (m.str('name').isEmpty
                                      ? nameOr(m, cap: true)
                                      : m.str('name')),
                              style: const TextStyle(fontSize: 15.5)),
                        ),
                      ],
                    ),
                  ),
                if (count >= 2 && full)
                  Text(
                      info.couple
                          ? 'Siete in due: tutto è sincronizzato.'
                          : 'Lo spazio è al completo (${info.type.maxMembers} persone).',
                      style: TextStyle(color: UColors.muted)),
                if (!full) ...[
                  const SizedBox(height: 6),
                  InviteCard(
                    code: code,
                    type: info.type,
                    name: info.name,
                    text: count < 2
                        ? (info.couple
                            ? 'Manca ancora il tuo partner. Mandagli il link o il codice:'
                            : 'Invita ${info.type.inviteWho}: manda il link o il codice.')
                        : 'Invita qualcun altro con il link o il codice:',
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: UCard(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Column(
              children: [
                if (!info.couple)
                  ListTile(
                    leading: const Icon(Icons.push_pin_outlined),
                    title: const Text('Messaggio fissato in Home'),
                    subtitle: Text(pinned.isEmpty ? 'Nessuno' : pinned,
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                    trailing: Text(pinned.isEmpty ? 'Scrivi' : 'Cambia',
                        style: TextStyle(
                            color: UColors.accent,
                            fontWeight: FontWeight.w700)),
                    onTap: () => editPinned(context, ref, coupleId, pinned),
                  ),
                if (info.couple)
                ListTile(
                  leading: const Icon(Icons.favorite_border),
                  title: const Text('Data di inizio della coppia'),
                  subtitle: Text(since == null
                      ? 'Non ancora impostata'
                      : '${DateFormat('d MMMM y', 'it_IT').format(since)} · ${togetherText(since).replaceFirst('Insieme da ', '')}'),
                  trailing: Text(since == null ? 'Imposta' : 'Cambia',
                      style: TextStyle(
                          color: UColors.accent, fontWeight: FontWeight.w700)),
                  onTap: repo == null
                      ? null
                      : () async {
                          final now = DateTime.now();
                          final d = await showDatePicker(
                            context: context,
                            initialDate: since ?? now,
                            firstDate: DateTime(1980),
                            lastDate: now,
                            helpText: 'Da quando state insieme?',
                          );
                          if (d != null) repo.setSince(d);
                        },
                ),
                Divider(height: 1, color: UColors.muted.withAlpha(40)),
                ValueListenableBuilder<bool>(
                  valueListenable: LockCtl.enabled,
                  builder: (context, on, _) => SwitchListTile(
                    secondary: const Icon(Icons.fingerprint),
                    title: const Text('Blocco con impronta'),
                    subtitle: const Text(
                        'Facoltativo, solo su questo telefono'),
                    value: on,
                    activeThumbColor: UColors.dark,
                    onChanged: (v) async {
                      final ok = await LockCtl.set(v);
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text(
                                    'Non riuscito: imposta un\'impronta o un blocco schermo nel telefono')));
                      }
                    },
                  ),
                ),
                Divider(height: 1, color: UColors.muted.withAlpha(40)),
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text('Esci (disconnetti)'),
                  onTap: () => ref.read(authServiceProvider).signOut(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 28),
        Center(
          child: Column(
            children: [
              Image.asset('assets/logo.png', width: 56),
              const SizedBox(height: 6),
              Text(
                  AppVersion.build > 0
                      ? 'Ukeep · build ${AppVersion.build}'
                      : 'Ukeep',
                  style: TextStyle(color: UColors.muted, fontSize: 13)),
            ],
          ),
        ),
        // molto in basso, piccoli e lontani da tutto il resto
        const SizedBox(height: 260),
        Center(
          child: Wrap(
            spacing: 18,
            children: [
              TextButton(
                style: TextButton.styleFrom(
                    foregroundColor: UColors.muted,
                    textStyle: const TextStyle(fontSize: 12.5)),
                onPressed: () async {
                  final ok = await _sure(
                      context,
                      info.couple
                          ? 'Lasciare la coppia?'
                          : 'Lasciare «${info.name}»?',
                      'Non vedrai più liste, attività e ricordi condivisi. '
                          '${info.couple ? 'Il partner li conserva' : 'Gli altri li conservano'}. '
                          '${others.isEmpty ? 'Potrai creare o unirti a un altro spazio.' : 'Si aprirà «${others.first.title}».'}',
                      'Lascia');
                  if (!ok) return;
                  final svc = ref.read(coupleServiceProvider);
                  if (context.mounted) Navigator.of(context).maybePop();
                  await svc.leaveCouple(
                      user.uid, coupleId,
                      openNext: others.isEmpty ? null : others.first.id);
                },
                child: Text(info.couple ? 'Lascia la coppia' : 'Lascia lo spazio'),
              ),
              TextButton(
                style: TextButton.styleFrom(
                    foregroundColor: UColors.muted,
                    textStyle: const TextStyle(fontSize: 12.5)),
                onPressed: () async {
                  final ok = await _sure(
                      context,
                      'Eliminare l\'account?',
                      'Il tuo profilo e il tuo accesso vengono cancellati '
                          'per sempre. Esci da tutti i tuoi spazi: i dati condivisi '
                          'restano agli altri.',
                      'Elimina');
                  if (!ok) return;
                  try {
                    await ref
                        .read(authServiceProvider)
                        .deleteAccount([
                      coupleId,
                      for (final s in others) s.id,
                    ]);
                    if (context.mounted) Navigator.of(context).maybePop();
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Non riuscito: $e')));
                    }
                  }
                },
                child: const Text('Elimina account'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }
}

Future<bool> _sure(
    BuildContext context, String title, String text, String action) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annulla')),
        TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action, style: TextStyle(color: UColors.danger))),
      ],
    ),
  );
  return r ?? false;
}
