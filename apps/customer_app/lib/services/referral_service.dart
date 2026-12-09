// referral_service.dart
// The signed-in user's referral picture (Phase 9): their own code,
// how many friends joined with it, and how much they have earned.
// Rewards are paid server-side when a referred friend makes their
// first purchase — this service only reads (RLS-scoped to the user).
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import 'auth_service.dart';

class ReferralInfo {
  /// The user's own referral code, e.g. ZTR25B4FC.
  final String code;

  /// Friends who signed up with this user's code.
  final int friendsJoined;

  /// Total referral rewards paid to this user, in naira.
  final double totalEarned;

  const ReferralInfo({
    required this.code,
    required this.friendsJoined,
    required this.totalEarned,
  });
}

class ReferralService {
  ReferralService._();

  static final ReferralService instance = ReferralService._();

  bool get isConfigured => AppConfig.isSupabaseConfigured;

  bool get canUseLiveData =>
      isConfigured && AuthService.instance.isSignedIn;

  SupabaseClient get _client => Supabase.instance.client;

  Future<ReferralInfo> fetchMyReferralInfo() async {
    final user = AuthService.instance.currentUser!;
    final profile = await _client
        .from('profiles')
        .select('referral_code')
        .eq('id', user.id)
        .maybeSingle();

    final joined = await _client
        .from('referrals')
        .count()
        .eq('referrer_id', user.id);

    final rewards = await _client
        .from('referral_rewards')
        .select('amount')
        .eq('user_id', user.id)
        .eq('status', 'paid');
    var earned = 0.0;
    for (final row in rewards) {
      earned += ((row['amount'] as num?) ?? 0).toDouble();
    }

    return ReferralInfo(
      code: (profile?['referral_code'] as String?) ?? '—',
      friendsJoined: joined,
      totalEarned: earned,
    );
  }
}
