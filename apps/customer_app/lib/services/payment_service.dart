// payment_service.dart
// Wallet funding via Paystack (Phase 6, sandbox first).
//
// The flow this service supports:
//   1. fundWallet(amount) asks the paystack-init Edge Function to
//      create a payment record and initialise a Paystack transaction.
//      It returns Paystack's own checkout URL — the app never builds
//      or guesses one.
//   2. The app opens that URL (url_launcher) so the customer pays on
//      Paystack's hosted page.
//   3. Paystack's servers call our paystack-webhook, which verifies
//      the signature and credits the wallet through the wallet
//      engine. ONLY that webhook credits — nothing in this app can.
//   4. watchFunding(reference) polls the customer's own
//      payment_records row (readable under RLS) until the webhook's
//      result lands, so the UI can report honestly: credited,
//      failed, or still processing.
//
// In demo mode (Supabase not configured / signed out) none of these
// methods are called — see [canUseLiveData], same rule as
// WalletService.
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';
import 'wallet_service.dart';

/// A started Paystack funding, as returned by paystack-init.
class FundingInit {
  /// Paystack's hosted checkout URL for this payment.
  final String authorizationUrl;

  /// Paystack access code for the initialised transaction.
  final String accessCode;

  /// Our payment reference (ZTR-FUND-...), also the ledger reference
  /// the webhook credit will carry when it lands.
  final String reference;

  const FundingInit({
    required this.authorizationUrl,
    required this.accessCode,
    required this.reference,
  });
}

/// Outcome of watching a funding payment record.
enum FundingWatchResult {
  /// The webhook verified the payment and credited the wallet.
  credited,

  /// The payment record ended failed/abandoned — no credit happened.
  failed,

  /// Still 'pending' after all polling attempts. The webhook may
  /// land a moment later; the UI should say "still processing".
  stillProcessing,

  /// No payment record was found for the reference.
  notFound,
}

class PaymentService {
  PaymentService._();

  /// Single shared instance: `PaymentService.instance.fundWallet(...)`.
  static final PaymentService instance = PaymentService._();

  /// True only when live payments can actually run: Supabase is
  /// configured AND a user is signed in (same rule as WalletService).
  bool get canUseLiveData => WalletService.instance.canUseLiveData;

  SupabaseClient get _client => Supabase.instance.client;

  /// Starts a wallet funding of [amount] naira via the paystack-init
  /// Edge Function. Throws with a readable message (see
  /// [friendlyError]) when the server or Paystack refuses — e.g.
  /// amount below the minimum, or payments not configured yet.
  Future<FundingInit> fundWallet(double amount) async {
    if (AuthService.instance.currentUser == null) {
      throw StateError('Cannot fund wallet: no signed-in user.');
    }
    final response = await _client.functions.invoke(
      'paystack-init',
      body: {'amount': amount},
    );
    final data = response.data;
    if (data is! Map<String, dynamic> ||
        data['authorization_url'] is! String ||
        data['reference'] is! String) {
      throw StateError('Payment server returned an unexpected response.');
    }
    return FundingInit(
      authorizationUrl: data['authorization_url'] as String,
      accessCode: (data['access_code'] as String?) ?? '',
      reference: data['reference'] as String,
    );
  }

  /// The status of one of the signed-in user's payment records
  /// ('pending', 'successful', 'failed', 'abandoned'), or null when
  /// no record exists for [reference]. RLS limits this to own rows.
  Future<String?> paymentStatus(String reference) async {
    final user = AuthService.instance.currentUser;
    if (user == null) return null;
    final row = await _client
        .from('payment_records')
        .select('status')
        .eq('user_id', user.id)
        .eq('reference', reference)
        .maybeSingle();
    return row?['status'] as String?;
  }

  /// Polls [paymentStatus] until the webhook settles the record or
  /// the attempts run out. The webhook usually lands within seconds
  /// of a completed checkout; 8 attempts x 3s covers ~24 seconds.
  Future<FundingWatchResult> watchFunding(
    String reference, {
    int attempts = 8,
    Duration delay = const Duration(seconds: 3),
  }) async {
    for (var attempt = 0; attempt < attempts; attempt++) {
      if (attempt > 0) await Future<void>.delayed(delay);
      final status = await paymentStatus(reference);
      switch (status) {
        case 'successful':
          return FundingWatchResult.credited;
        case 'failed':
        case 'abandoned':
          return FundingWatchResult.failed;
        case null:
          return FundingWatchResult.notFound;
        default:
          break; // 'pending' — keep watching.
      }
    }
    return FundingWatchResult.stillProcessing;
  }

  /// Turns payment errors into messages a person can act on,
  /// preferring the message our Edge Functions send back.
  static String friendlyError(Object error) {
    if (error is FunctionException) {
      final details = error.details;
      if (details is Map && details['message'] is String) {
        return details['message'] as String;
      }
      return 'The payment could not be started. Please try again.';
    }
    return WalletService.friendlyError(error);
  }
}
