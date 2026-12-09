// profile_service.dart
// The signed-in user's own profile (name, email, phone) from the
// profiles table — the row the handle_new_user() trigger created
// when the account was registered. RLS scopes the read to the
// user's own row. Screens use this instead of mock data whenever
// the app is connected to Supabase and a session exists.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import 'auth_service.dart';

class ProfileInfo {
  final String fullName;
  final String email;
  final String phone;

  const ProfileInfo({
    required this.fullName,
    required this.email,
    required this.phone,
  });
}

class ProfileService {
  ProfileService._();

  static final ProfileService instance = ProfileService._();

  bool get isConfigured => AppConfig.isSupabaseConfigured;

  bool get canUseLiveData =>
      isConfigured && AuthService.instance.isSignedIn;

  SupabaseClient get _client => Supabase.instance.client;

  /// Best available identity straight from the auth session — no
  /// network needed, so the profile header can render instantly and
  /// never has to flash demo data while the profile row loads.
  ProfileInfo fromAuthUser() {
    final user = AuthService.instance.currentUser;
    final meta = user?.userMetadata ?? const <String, dynamic>{};
    return ProfileInfo(
      fullName: (meta['full_name'] as String?) ?? '',
      email: user?.email ?? '',
      phone: (meta['phone'] as String?) ?? '',
    );
  }

  /// The profiles row (source of truth for name/phone), merged over
  /// the auth-session values for any field the row leaves empty.
  Future<ProfileInfo> fetchMyProfile() async {
    final user = AuthService.instance.currentUser!;
    final base = fromAuthUser();
    final row = await _client
        .from('profiles')
        .select('full_name, email, phone')
        .eq('id', user.id)
        .maybeSingle();
    if (row == null) return base;
    String pick(String key, String fallback) {
      final value = (row[key] as String?)?.trim() ?? '';
      return value.isNotEmpty ? value : fallback;
    }

    return ProfileInfo(
      fullName: pick('full_name', base.fullName),
      email: pick('email', base.email),
      phone: pick('phone', base.phone),
    );
  }
}
