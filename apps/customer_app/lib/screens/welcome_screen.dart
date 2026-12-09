// welcome_screen.dart
// The dark navy landing screen from the brand mockup: logo, then
// "Create Account" (gradient), "Login" (outlined) and
// "Continue as Guest". Create Account / Login use real Supabase
// accounts when the app is configured (Phase 4); Guest always enters
// in demo mode so the UI can be reviewed without an account.
import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../theme/app_colors.dart';
import '../widgets/gradient_button.dart';
import '../widgets/zentra_logo.dart';
import 'login_screen.dart';
import 'main_shell.dart';
import 'register_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  void _enterApp(BuildContext context) {
    // Replace Welcome so Back doesn't return here after "logging in".
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const MainShell()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy900,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            children: [
              const Spacer(),
              const ZentraLogo(size: 104),
              const SizedBox(height: 20),
              const Text(
                'Zentra',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Everything digital. One place.',
                style: TextStyle(color: Colors.white70, fontSize: 15),
              ),
              // Small honest label when no backend is connected.
              if (!AppConfig.isSupabaseConfigured) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white38),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'Demo mode',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
              ],
              const Spacer(),
              GradientButton(
                label: 'Create Account',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const RegisterScreen()),
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                ),
                child: const Text('Login'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => _enterApp(context),
                child: const Text(
                  'Continue as Guest  →',
                  style: TextStyle(color: AppColors.teal, fontSize: 15),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
