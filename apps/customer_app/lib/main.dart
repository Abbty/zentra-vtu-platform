// main.dart
// The entry point of the Zentra customer app.
// It wires the brand theme (light + dark) into MaterialApp and shows
// the Splash screen first. Everything else lives in screens/,
// widgets/, theme/, models/, data/, utils/, config/ and services/.
//
// Phase 4: if Supabase settings were passed in with --dart-define
// (see config/app_config.dart), we connect to Supabase before the
// first screen. Without them the app simply runs in UI demo mode.
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/app_config.dart';
import 'screens/splash_screen.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  // Needed because we do async work (Supabase setup) before runApp.
  WidgetsFlutterBinding.ensureInitialized();

  if (AppConfig.isSupabaseConfigured) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      // The current SDK calls the anon key the "publishable key".
      publishableKey: AppConfig.supabaseAnonKey,
    );
  }

  runApp(const ZentraApp());
}

class ZentraApp extends StatelessWidget {
  const ZentraApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Listen to the theme-mode switch (Profile screen toggles it).
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: 'Zentra',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: themeMode,
          home: const SplashScreen(),
        );
      },
    );
  }
}
