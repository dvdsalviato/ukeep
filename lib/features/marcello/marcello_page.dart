import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';

/// Comandi verso la parte Android di Marcello (MainActivity.kt).
class Marcello {
  Marcello._();
  static const _ch = MethodChannel('ukeep/marcello_ctl');
  static final ValueNotifier<int> progress = ValueNotifier<int>(-1);

  /// Solo nell'app Android.
  static bool get available => !kIsWeb;

  static Future<void> open() async {
    try {
      await _ch.invokeMethod('open');
    } catch (e) {
      debugPrint('Marcello: $e');
    }
  }

  static Future<bool> wakeOn() async =>
      await _ch.invokeMethod<bool>('wakeOn') ?? false;

  static Future<void> wakeStop() => _ch.invokeMethod('wakeStop');

  /// Cosa sta facendo l'ascolto (per la prova nella pagina).
  static Future<Map<String, dynamic>?> wakeStatus() async {
    try {
      final m = await _ch.invokeMethod<Map>('wakeStatus');
      return m?.cast<String, dynamic>();
    } catch (_) {
      return null;
    }
  }
  static Future<void> assistSettings() => _ch.invokeMethod('assistSettings');

  /// Mette il widget nella Home del telefono (chiede conferma Android).
  static Future<bool> pinWidget() async {
    try {
      return await _ch.invokeMethod<bool>('pinWidget') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Scarica il modello italiano la prima volta, poi si mette in ascolto.
  static Future<bool> wakeStart() async {
    _ch.setMethodCallHandler((c) async {
      if (c.method == 'progress') progress.value = c.arguments as int;
    });
    progress.value = 0;
    try {
      return await _ch.invokeMethod<bool>('wakeStart') ?? false;
    } catch (_) {
      return false;
    } finally {
      progress.value = -1;
    }
  }
}

class MarcelloPage extends StatefulWidget {
  const MarcelloPage({super.key});

  @override
  State<MarcelloPage> createState() => _MarcelloPageState();
}

class _MarcelloPageState extends State<MarcelloPage> {
  bool _on = false;
  bool _busy = false;
  Map<String, dynamic>? _st;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    Marcello.wakeOn().then((v) {
      if (mounted) setState(() => _on = v);
    }).catchError((_) {});
    _poll = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      if (!_on) return;
      final st = await Marcello.wakeStatus();
      if (mounted) setState(() => _st = st);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  String _ago(int ms) {
    if (ms <= 0) return '';
    final s = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(ms))
        .inSeconds;
    if (s < 60) return '$s s fa';
    if (s < 3600) return '${s ~/ 60} min fa';
    return '${s ~/ 3600} h fa';
  }

  /// Prova dell'ascolto: stato, livello della voce, ultima cosa capita.
  Widget _probe() {
    final st = _st;
    if (st == null) return const SizedBox.shrink();
    final running = st['running'] == true;
    final level = ((st['level'] as num?) ?? 0).toDouble();
    final bars = (level / 120).clamp(0, 10).round();
    final heard = '${st['heard'] ?? ''}';
    final woke = (st['wokeAt'] as num?)?.toInt() ?? 0;
    final muted = TextStyle(color: UColors.muted, fontSize: 13.5);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Prova: di\' "Oi Marcello" e guarda qui',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          if (!running) ...[
            Text('Marcello non è in ascolto adesso.', style: muted),
            TextButton(
                onPressed: () => _set(true), child: const Text('Riavvia')),
          ] else ...[
            Text('Stato: ${st['status']}', style: muted),
            const SizedBox(height: 4),
            Row(children: [
              Text('Voce ', style: muted),
              for (var i = 0; i < 10; i++)
                Container(
                  width: 14,
                  height: 10,
                  margin: const EdgeInsets.only(right: 3),
                  decoration: BoxDecoration(
                    color: i < bars
                        ? UColors.accent
                        : UColors.muted.withAlpha(50),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ]),
            const SizedBox(height: 4),
            Text(
                heard.isEmpty
                    ? 'Non ho ancora capito nessuna parola.'
                    : 'Ultima cosa capita: «$heard» '
                        '(${_ago((st['heardAt'] as num?)?.toInt() ?? 0)})',
                style: muted),
            if (woke > 0)
              Text('Ultima attivazione: ${_ago(woke)}', style: muted),
            if (st['overlay'] != true)
              Text('Manca "Mostra sopra altre app": senza, la sfera può non '
                  'comparire.',
                  style: TextStyle(color: UColors.danger, fontSize: 13.5)),
          ],
        ],
      ),
    );
  }

  void _say(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _set(bool on) async {
    if (!on) {
      await Marcello.wakeStop();
      if (mounted) setState(() => _on = false);
      return;
    }
    if (!await Permission.microphone.request().isGranted) {
      _say('Serve il permesso per il microfono');
      return;
    }
    await Permission.notification.request();
    if (!await Permission.systemAlertWindow.isGranted) {
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: const Text(
              'Per far comparire Marcello sopra le altre app, nella prossima '
              'schermata attiva Ukeep in "Mostra sopra altre app".'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Non ora')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Vai')),
          ],
        ),
      );
      if (ok != true) return;
      if (!await Permission.systemAlertWindow.request().isGranted) {
        _say('Senza quel permesso Marcello non può comparire da solo');
        return;
      }
    }
    if (!mounted) return;
    setState(() => _busy = true);
    final ok = await Marcello.wakeStart();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _on = ok;
    });
    if (!ok) _say('Non riuscito. Controlla internet e riprova.');
  }

  @override
  Widget build(BuildContext context) {
    final sub = TextStyle(color: UColors.muted);
    const phrases = [
      ['🛒', 'Aggiungi il latte alla lista della spesa'],
      ['🔑', 'Ho messo le chiavi nel cassetto'],
      ['🔎', 'Dove sono le chiavi?'],
      ['⏰', 'Ricordami domani alle 9 di chiamare Luca'],
      ['📅', 'Sabato cena dai miei'],
      ['☀️', 'Cosa devo fare oggi?'],
      ['↩️', 'Annulla'],
    ];
    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + bottomInset(context)),
        children: [
          Text('Oi Marcello', style: serif(36)),
          const SizedBox(height: 6),
          Text('Parlagli: scrive in Ukeep e ti risponde a voce.', style: sub),
          const SizedBox(height: 18),
          FilledButton.icon(
            style: pillStyle,
            onPressed: Marcello.open,
            icon: const Icon(Icons.graphic_eq),
            label: const Text('Parla con Marcello'),
          ),
          const SizedBox(height: 18),
          UCard(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Column(
              children: [
                ValueListenableBuilder<int>(
                  valueListenable: Marcello.progress,
                  builder: (context, p, _) => SwitchListTile(
                    secondary: const Icon(Icons.hearing),
                    title: const Text('Rispondi a "Oi Marcello"'),
                    subtitle: Text(_busy
                        ? (p > 0
                            ? 'Scarico la voce italiana: $p%'
                            : 'Preparo…')
                        : 'Ascolta sul telefono, solo a schermo acceso. '
                            'Usa un po\' di batteria. La prima volta scarica '
                            'circa 50 MB.'),
                    value: _on,
                    activeThumbColor: UColors.dark,
                    onChanged: _busy ? null : _set,
                  ),
                ),
                if (_on && !_busy) _probe(),
                Divider(height: 1, color: UColors.muted.withAlpha(40)),
                ListTile(
                  leading: const Icon(Icons.widgets_outlined),
                  title: const Text('Aggiungi il widget alla Home'),
                  subtitle: const Text(
                      'Tocchi la sfera e Marcello ti ascolta subito'),
                  onTap: () async {
                    if (!await Marcello.pinWidget()) {
                      _say('Tieni premuto sulla Home del telefono, poi '
                          'Widget › Ukeep › Oi Marcello');
                    }
                  },
                ),
                Divider(height: 1, color: UColors.muted.withAlpha(40)),
                ListTile(
                  leading: const Icon(Icons.assistant_outlined),
                  title: const Text('Usalo come assistente del telefono'),
                  subtitle: const Text(
                      'Scegli Ukeep come assistente digitale e lo apri dal '
                      'gesto o dal tasto laterale, senza usare batteria'),
                  onTap: Marcello.assistSettings,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text('Cosa puoi dirgli', style: serif(24)),
          const SizedBox(height: 8),
          UCard(
            child: Column(
              children: [
                for (final p in phrases)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Text(p[0], style: const TextStyle(fontSize: 20)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(p[1],
                              style: const TextStyle(fontSize: 15.5))),
                    ]),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
              'Dove hai messo gli oggetti lo vede tutto lo spazio. Le liste '
              'segrete Marcello non le legge. Dopo un riavvio del telefono '
              'apri Ukeep una volta per riattivare l\'ascolto.',
              style: sub.copyWith(fontSize: 13)),
        ],
      ),
    );
  }
}

void openMarcello(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute(builder: (_) => const MarcelloPage()));
