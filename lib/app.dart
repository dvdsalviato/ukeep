import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/app_lock.dart';
import 'core/theme.dart';
import 'core/ui.dart';
import 'core/update.dart';
import 'data/providers.dart';
import 'features/auth/login_page.dart';
import 'features/couple/onboarding_page.dart';
import 'features/shell/home_shell.dart';

class UkeepApp extends StatelessWidget {
  const UkeepApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: ThemeCtl.dark,
      builder: (context, dark, _) => MaterialApp(
        // cambiando tema si ricostruisce tutto con i nuovi colori
        key: ValueKey(dark),
        title: 'Ukeep',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: const Locale('it', 'IT'),
        supportedLocales: const [Locale('it', 'IT')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          final sys = mq.textScaler.scale(1.0);
          Widget app(MediaQueryData data) => AnnotatedRegion<SystemUiOverlayStyle>(
                value: systemBars,
                child: MediaQuery(
                  data: data.copyWith(textScaler: TextScaler.linear(sys * 0.9)),
                  child: GradientBg(
                      child: AppLock(child: child ?? const SizedBox.shrink())),
                ),
              );
          // Sul computer l'app si mostra come un telefono al centro dello schermo.
          if (!kIsWeb || mq.size.width < 700) return app(mq);
          final h = math.min(mq.size.height - 48, 920.0);
          const w = 430.0;
          return GradientBg(
            child: Center(
              child: Container(
                width: w,
                height: h,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(34),
                  boxShadow: const [
                    BoxShadow(color: Color(0x33000000), blurRadius: 40, offset: Offset(0, 18)),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(34),
                  child: app(mq.copyWith(size: Size(w, h), padding: EdgeInsets.zero, viewPadding: EdgeInsets.zero)),
                ),
              ),
            ),
          );
        },
        home: const AuthGate(),
      ),
    );
  }
}

class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authStateProvider);
    return auth.when(
      loading: () => const _Splash(),
      error: (e, _) => Scaffold(body: Center(child: Text('Errore: $e'))),
      data: (user) {
        if (user == null) return const LoginPage();
        final couple = ref.watch(coupleIdProvider);
        return couple.when(
          loading: () => const _Splash(),
          error: (e, _) => Scaffold(body: Center(child: Text('Errore: $e'))),
          data: (id) {
            // nessuno spazio aperto, oppure non ne faccio più parte
            if (id == null || ref.watch(coupleDocProvider).hasError) {
              return const OnboardingPage();
            }
            return UpdateGate(
                key: ValueKey(id),
                coupleId: id,
                child: HomeShell(key: ValueKey('shell-$id'), coupleId: id));
          },
        );
      },
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Image.asset('assets/logo.png', width: 120, height: 120),
        ),
      );
}
