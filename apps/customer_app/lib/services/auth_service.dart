// auth_service.dart
// A small, friendly wrapper around Supabase Auth.
//
// Screens call AuthService instead of talking to Supabase directly,
// so the "how" of authentication lives in exactly one place. When
// Supabase is not configured (no --dart-define values), screens keep
// using the Phase 3 demo behaviour and never call these methods —
// every method here assumes a configured client.
//
// How sign-up connects to the database: the metadata we send below
// (full_name, phone, referral_code) is read by the handle_new_user()
// database trigger, which creates the profiles row, a unique referral
// code for the new user, the referral link, and an empty wallet.
// See docs/database-guide.md.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';

class AuthService {
  AuthService._();

  /// Single shared instance: `AuthService.instance.signIn(...)`.
  static final AuthService instance = AuthService._();

  /// True when the app was built/run with Supabase settings.
  bool get isConfigured => AppConfig.isSupabaseConfigured;

  SupabaseClient get _client => Supabase.instance.client;

  /// The signed-in user, or null when signed out / not configured.
  User? get currentUser => isConfigured ? _client.auth.currentUser : null;

  /// The current session (contains the access token), or null.
  Session? get currentSession =>
      isConfigured ? _client.auth.currentSession : null;

  /// True when there is a live signed-in session.
  bool get isSignedIn => currentSession != null;

  /// Emits an event on sign-in, sign-out, token refresh, etc.
  /// Only listen to this when [isConfigured] is true.
  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  /// Creates a new account. Supabase sends a verification email; the
  /// returned response has a null session until the email is confirmed
  /// (when email confirmation is switched on in the Supabase dashboard).
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String fullName,
    required String phone,
    String? referralCode,
  }) {
    return _client.auth.signUp(
      email: email.trim(),
      password: password,
      data: {
        'full_name': fullName.trim(),
        'phone': phone.trim(),
        // Only send a referral code when one was actually entered.
        if (referralCode != null && referralCode.trim().isNotEmpty)
          'referral_code': referralCode.trim().toUpperCase(),
      },
    );
  }

  /// Signs in with email + password. Throws AuthException with a
  /// readable message when the credentials are wrong.
  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) {
    return _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  /// Signs the current user out on this device.
  Future<void> signOut() async {
    if (!isConfigured) return;
    await _client.auth.signOut();
  }

  /// Sends a password-reset email with a recovery link.
  Future<void> sendPasswordReset(String email) {
    return _client.auth.resetPasswordForEmail(email.trim());
  }

  /// Turns an error from Supabase into a message a person can act on.
  static String friendlyError(Object error) {
    if (error is AuthException) return error.message;
    return 'Something went wrong. Check your connection and try again.';
  }
}
