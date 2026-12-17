import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/router.dart';
import 'core/session.dart';
import 'core/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final tokenStore = SecureTokenStore();
  final initialToken = await preloadSecureToken(prefs, tokenStore);
  runApp(
    ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        tokenStoreProvider.overrideWithValue(tokenStore),
        initialTokenProvider.overrideWithValue(initialToken),
      ],
      child: const SafarApp(),
    ),
  );
}

class SafarApp extends ConsumerWidget {
  const SafarApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preset = ref.watch(themePresetProvider);
    final mode = ref.watch(themeModeProvider);
    return MaterialApp.router(
      title: 'SAFAR',
      debugShowCheckedModeBanner: false,
      theme: SafarTheme.build(preset, Brightness.light),
      darkTheme: SafarTheme.build(preset, Brightness.dark),
      themeMode: mode,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
