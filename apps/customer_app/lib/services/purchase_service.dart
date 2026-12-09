// purchase_service.dart
// Live airtime + data purchases (Phase 7, ClubKonnect delivery).
//
// The app never debits anything itself. It calls the `purchase` Edge
// Function, which verifies the transaction PIN on the server, debits
// the wallet through the Phase 5 engine, orders from the VTU
// provider, and settles (or auto-refunds) — the result returned here
// is that settled outcome:
//   successful — delivered; wallet debited.
//   processing — order placed, delivery still confirming; the final
//                status lands in History (provider callback settles).
//   failed     — delivery failed; the wallet was refunded in full.
//
// Data plans come from public.data_plans (synced from the provider by
// the provider-sync function); the server re-prices every data order
// from that table, so prices shown here are display-only.
//
// In demo mode (Supabase not configured / signed out) the screens
// keep using the Phase 3 mock flow — see [canUseLiveData].
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/data_plan.dart';
import 'auth_service.dart';
import 'wallet_service.dart';

/// The settled outcome of one purchase call.
class PurchaseOutcome {
  /// 'successful' | 'processing' | 'failed'
  final String status;
  final String reference;
  final String? message;
  final double? balanceAfter;

  const PurchaseOutcome({
    required this.status,
    required this.reference,
    this.message,
    this.balanceAfter,
  });

  bool get isSuccess => status == 'successful';
  bool get isProcessing => status == 'processing';
}

/// A purchase was refused before/without delivery; [code] is the
/// server's machine-readable reason (PIN_INVALID, INSUFFICIENT_FUNDS,
/// PIN_NOT_SET, ...) and [message] its human-readable text.
class PurchaseException implements Exception {
  final String code;
  final String message;
  const PurchaseException(this.code, this.message);

  @override
  String toString() => message;
}

class PurchaseService {
  PurchaseService._();

  static final PurchaseService instance = PurchaseService._();

  bool get canUseLiveData => WalletService.instance.canUseLiveData;

  SupabaseClient get _client => Supabase.instance.client;

  /// Display name (MTN/Airtel/Glo/9mobile) -> server code.
  static String serverNetworkCode(String displayName) {
    switch (displayName) {
      case 'Airtel':
        return 'AIRTEL';
      case 'Glo':
        return 'GLO';
      case '9mobile':
        return '9MOBILE';
      default:
        return 'MTN';
    }
  }

  /// Server code -> display name.
  static String displayNetworkName(String serverCode) {
    switch (serverCode) {
      case 'AIRTEL':
        return 'Airtel';
      case 'GLO':
        return 'Glo';
      case '9MOBILE':
        return '9mobile';
      default:
        return 'MTN';
    }
  }

  String _newIdempotencyKey() {
    final random = Random.secure().nextInt(1 << 32).toRadixString(16);
    return '${DateTime.now().microsecondsSinceEpoch}-$random';
  }

  Future<PurchaseOutcome> _buy(Map<String, dynamic> body) async {
    if (AuthService.instance.currentUser == null) {
      throw StateError('Cannot purchase: no signed-in user.');
    }
    try {
      final response = await _client.functions.invoke('purchase', body: body);
      final data = response.data;
      if (data is Map<String, dynamic> && data['reference'] is String) {
        return PurchaseOutcome(
          status: (data['status'] as String?) ?? 'processing',
          reference: data['reference'] as String,
          message: data['message'] as String?,
          balanceAfter: (data['balance'] as num?)?.toDouble(),
        );
      }
      throw const PurchaseException(
        'UNEXPECTED_RESPONSE',
        'The purchase server returned an unexpected response.',
      );
    } on FunctionException catch (e) {
      final details = e.details;
      if (details is Map) {
        throw PurchaseException(
          (details['error'] as String?) ?? 'PURCHASE_FAILED',
          (details['message'] as String?) ??
              'The purchase could not be completed.',
        );
      }
      throw const PurchaseException(
        'PURCHASE_FAILED',
        'The purchase could not be completed. Please try again.',
      );
    }
  }

  /// Buys [amount] naira of airtime for [phone] on [network]
  /// (display name). [pin] is the user's transaction PIN.
  Future<PurchaseOutcome> buyAirtime({
    required String network,
    required double amount,
    required String phone,
    required String pin,
  }) {
    return _buy({
      'service_type': 'airtime',
      'network': serverNetworkCode(network),
      'amount': amount,
      'beneficiary': phone,
      'pin': pin,
      'idempotency_key': _newIdempotencyKey(),
    });
  }

  /// Buys the data plan [planId] (a data_plans row id) for [phone].
  /// The server sets the price from the plan — the app never sends
  /// an amount for data.
  Future<PurchaseOutcome> buyData({
    required String planId,
    required String phone,
    required String pin,
  }) {
    return _buy({
      'service_type': 'data',
      'plan_id': planId,
      'beneficiary': phone,
      'pin': pin,
      'idempotency_key': _newIdempotencyKey(),
    });
  }

  /// All active data plans, grouped by display network name and
  /// sorted by price. Reads public.data_plans under RLS.
  Future<Map<String, List<DataPlan>>> fetchDataPlans() async {
    final rows = await _client
        .from('data_plans')
        .select('id, network, name, plan_type, price, validity_days')
        .eq('is_active', true)
        .order('price', ascending: true);
    final grouped = <String, List<DataPlan>>{};
    for (final row in rows) {
      final display = displayNetworkName(row['network'] as String);
      final days = row['validity_days'] as int?;
      grouped.putIfAbsent(display, () => []).add(
            DataPlan(
              id: row['id'] as String,
              network: display,
              name: row['name'] as String,
              planType: (row['plan_type'] as String?) ?? '',
              price: (row['price'] as num).toDouble(),
              validity: days == null
                  ? ''
                  : days == 1
                      ? '1 day'
                      : '$days days',
            ),
          );
    }
    return grouped;
  }
}
