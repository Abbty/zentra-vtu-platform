// main.dart
// Entry point of the Zentra admin dashboard (Flutter Web).
//
// Gate logic:
//   * No Supabase settings (--dart-define) -> a clear "not
//     configured" notice. Unlike the customer app there is no demo
//     mode here: an admin tool must never look real while showing
//     fake data.
//   * No session -> LoginScreen.
//   * Session but NO active admin_users row -> "not an admin" screen.
//   * Active admin -> AdminShell.
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/app_config.dart';
import 'screens/admin_shell.dart';
import 'screens/login_screen.dart';
import 'services/admin_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (AppConfig.isSupabaseConfigured) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
  }

  runApp(const ZentraAdminApp());
}

class ZentraAdminApp extends StatelessWidget {
  const ZentraAdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Zentra Admin',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.light,
      home: const _AuthGate(),
    );
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.isSupabaseConfigured) {
      return const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'This build was made without Supabase settings.\n'
              'Rebuild with --dart-define=SUPABASE_URL=... and '
              '--dart-define=SUPABASE_ANON_KEY=... to use the dashboard.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return StreamBuilder<AuthState>(
      stream: Supabase.instance.client.auth.onAuthStateChange,
      builder: (context, _) {
        final session = Supabase.instance.client.auth.currentSession;
        if (session == null) return const LoginScreen();
        return const _AdminCheck();
      },
    );
  }
}

/// Verifies the signed-in user is an ACTIVE admin before showing the
/// dashboard. The server re-checks this on every privileged action;
/// this check only decides what the UI shows.
class _AdminCheck extends StatefulWidget {
  const _AdminCheck();

  @override
  State<_AdminCheck> createState() => _AdminCheckState();
}

class _AdminCheckState extends State<_AdminCheck> {
  late final Future<Map<String, dynamic>?> _future =
      AdminService.instance.myAdminRecord();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final record = snapshot.data;
        if (record == null) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_outline, size: 40),
                    const SizedBox(height: 14),
                    const Text(
                      'This account is not an admin.',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Only accounts listed in admin_users can use '
                      'the dashboard.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: () => AdminService.instance.signOut(),
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return AdminShell(role: (record['role'] as String?) ?? 'admin');
      },
    );
  }
}
