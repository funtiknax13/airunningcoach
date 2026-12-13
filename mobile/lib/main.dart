import 'package:flutter/material.dart';

import 'dart:async';

import 'package:app_links/app_links.dart';

import 'state/native_attribution.dart';

import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'api/api_client.dart';
import 'state/app_settings.dart';
import 'state/auth_state.dart';
import 'state/coach_store.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';
import 'screens/pwa/auth_screen.dart';
import 'screens/pwa/profile_screen.dart';
import 'screens/pwa/pwa_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient();
  try {
    AppLinks().uriLinkStream.listen((uri) {
      NativeAttribution.instance.capture(uri);
      unawaited(NativeAttribution.instance.track(api));
    }, onError: (_) {});
  } catch (_) {
    /* Platforms without links still allow ordinary login. */
  }
  await initializeDateFormatting('ru');
  await initializeDateFormatting('en');
  final settings = AppSettings();
  await settings.load();
  runApp(AiRunningCoachApp(settings: settings, api: api));
}

class AiRunningCoachApp extends StatelessWidget {
  const AiRunningCoachApp({super.key, required this.settings, this.api});
  final AppSettings settings;
  final ApiClient? api;
  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider<AppSettings>.value(value: settings),
      Provider<ApiClient>(
        create: (_) => api ?? ApiClient(),
        dispose: (_, client) => client.close(),
      ),
      ChangeNotifierProvider<AuthState>(
        create: (context) => AuthState(context.read<ApiClient>())..restore(),
      ),
    ],
    child: const _Application(),
  );
}

class _Application extends StatelessWidget {
  const _Application();
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>(),
        settings = context.watch<AppSettings>();
    // Replacing the session also replaces Navigator and all user-specific caches.
    return ChangeNotifierProvider<CoachStore>(
      key: ValueKey(auth.user?.id),
      create: (context) => CoachStore(context.read<ApiClient>()),
      child: MaterialApp(
        title: 'AIRunningCoach',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(AppColors.light),
        darkTheme: buildAppTheme(AppColors.dark),
        themeMode: settings.mode,
        locale: Locale(settings.language),
        supportedLocales: const [Locale('ru'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: switch (auth.status) {
          AuthStatus.unknown => const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
          AuthStatus.signedOut => const AuthScreen(),
          AuthStatus.offline => Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_outlined, size: 40),
                      const SizedBox(height: 16),
                      const Text(
                        'Не удалось подключиться',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 20,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(auth.error ?? '', textAlign: TextAlign.center),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: auth.restore,
                        child: const Text('Повторить'),
                      ),
                      TextButton(
                        onPressed: auth.logout,
                        child: const Text('Войти в другой аккаунт'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AuthStatus.signedIn =>
            auth.user?.onboarded == true
                ? const PwaShell()
                : const ProfileScreen(onboarding: true),
        },
      ),
    );
  }
}
