import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'firebase_options.dart';
import 'core/app_lock.dart';
import 'core/push.dart';
import 'core/theme.dart';
import 'core/widget_sync.dart';
import 'core/update.dart';
import 'data/couple_service.dart';
import 'features/marcello/marcello_brain.dart';

/// Avviato da MarcelloActivity (Android) quando si parla con Marcello.
@pragma('vm:entry-point')
Future<void> marcelloMain() => runMarcelloBrain();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('it_IT');
  // link d'invito: https://ukeepapp.web.app/join/CODICE
  if (kIsWeb) {
    final path = Uri.base.path;
    if (path.startsWith('/join/')) {
      final c = CoupleService.cleanCode(path);
      if (c.isNotEmpty) pendingInvite = c;
    }
  }
  await Firebase.initializeApp(options: kIsWeb ? webFirebaseOptions : null);
  if (!kIsWeb) await GoogleSignIn.instance.initialize();
  await ThemeCtl.load();
  await AppVersion.load();
  await LockCtl.load();
  if (!kIsWeb) {
    FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
    try {
      HomeWidget.registerInteractivityCallback(widgetBackgroundCallback);
    } catch (_) {}
  }
  runApp(const ProviderScope(child: UkeepApp()));
}
