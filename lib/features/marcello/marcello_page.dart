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

  @override
  void initState() {
    super.initState();
    Marcello.wakeOn().then((v) {
      if (mounted) setState(() => _on = v);
    }).catchError((_) {});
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
