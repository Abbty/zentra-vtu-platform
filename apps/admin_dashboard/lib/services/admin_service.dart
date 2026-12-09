// admin_service.dart
// The admin dashboard's data layer — the ONLY place that talks to
// Supabase, so screens stay simple.
//
// How access works (Phase 4 + 8):
//   * The signed-in admin's JWT drives everything. Row Level Security
//     lets active admins READ all profiles, wallets, ledger entries,
//     transactions, payments and plans, and UPDATE data_plans and
//     system_settings. Nothing here uses a service-role key — that key
//     never belongs in an app.
//   * Money movement stays server-side: manual wallet credits call
//     the wallet-admin Edge Function (engine + audit log), and plan
//     sync calls provider-sync. Both re-check admin status on the
//     server, so this UI is a convenience, never the security gate.
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminService {
  AdminService._();
  static final AdminService instance = AdminService._();

  SupabaseClient get _db => Supabase.instance.client;

  User? get currentUser => _db.auth.currentUser;

  Future<void> signIn(String email, String pwd) {
    return _db.auth.signInWithPassword(email: email.trim(), password: pwd);
  }

  Future<void> signOut() => _db.auth.signOut();

  /// The caller's admin row, or null when they are not an active
  /// admin. RLS lets a user read their own admin_users row.
  Future<Map<String, dynamic>?> myAdminRecord() async {
    final user = currentUser;
    if (user == null) return null;
    final row = await _db
        .from('admin_users')
        .select('user_id, role, is_active')
        .eq('user_id', user.id)
        .eq('is_active', true)
        .maybeSingle();
    return row;
  }

  // --- Overview ------------------------------------------------------

  Future<int> userCount() => _db.from('profiles').count();

  /// All customer wallet balances (admins may read every wallet).
  Future<List<Map<String, dynamic>>> wallets() async {
    final rows = await _db
        .from('user_wallets')
        .select('user_id, balance, updated_at')
        .order('balance', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Latest transactions, newest first. [status] filters when given.
  Future<List<Map<String, dynamic>>> transactions({
    int limit = 200,
    String? status,
    String? serviceType,
  }) async {
    var query = _db
        .from('transactions')
        .select(
          'id, reference, user_id, service_type, amount, status, '
          'beneficiary, network, provider, description, created_at',
        );
    if (status != null) query = query.eq('status', status);
    if (serviceType != null) query = query.eq('service_type', serviceType);
    final rows = await query.order('created_at', ascending: false).limit(limit);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// ClubKonnect float, via the ck-check Edge Function (the provider
  /// credentials live server-side only).
  Future<String?> providerBalance() async {
    try {
      final res = await _db.functions.invoke('ck-check');
      final data = res.data;
      if (data is Map && data['provider_balance'] != null) {
        return data['provider_balance'].toString();
      }
    } catch (_) {
      // The overview treats this as optional information.
    }
    return null;
  }

  // --- Users ---------------------------------------------------------

  Future<List<Map<String, dynamic>>> users() async {
    final rows = await _db
        .from('profiles')
        .select('id, full_name, phone, email, referral_code, created_at')
        .order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Manual wallet credit through the wallet-admin Edge Function.
  /// [reference] makes the credit idempotent: re-sending the same
  /// reference never pays twice. Returns the function payload.
  Future<Map<String, dynamic>> creditWallet({
    required String userId,
    required num amount,
    required String reason,
    required String reference,
  }) async {
    final res = await _db.functions.invoke(
      'wallet-admin',
      body: {
        'user_id': userId,
        'amount': amount,
        'reason': reason,
        'reference': reference,
      },
    );
    final data = res.data;
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return {'ok': true};
  }

  // --- Plans ---------------------------------------------------------

  Future<List<Map<String, dynamic>>> plans() async {
    final rows = await _db
        .from('data_plans')
        .select(
          'id, network, name, plan_type, size_mb, cost_price, price, '
          'validity_days, is_active, provider_plan_code',
        )
        .order('network')
        .order('price');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> setPlanActive(String planId, bool active) {
    return _db
        .from('data_plans')
        .update({'is_active': active}).eq('id', planId);
  }

  Future<void> setPlanPrice(String planId, num price) {
    return _db.from('data_plans').update({'price': price}).eq('id', planId);
  }

  /// Re-pull the catalogue from ClubKonnect (admin-only on the server).
  Future<Map<String, dynamic>> syncPlans() async {
    final res = await _db.functions.invoke('provider-sync', method: HttpMethod.post);
    final data = res.data;
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return {'ok': false};
  }

  /// Runs the purchase reconciliation sweep on the server: settles
  /// pending purchases from the provider's answers and reports any
  /// settled/provider mismatches for manual review.
  Future<Map<String, dynamic>> reconcile() async {
    final res = await _db.functions.invoke(
      'reconcile',
      method: HttpMethod.post,
    );
    final data = res.data;
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return {'ok': false};
  }

  // --- Settings & audit ----------------------------------------------

  Future<List<Map<String, dynamic>>> settings() async {
    final rows = await _db
        .from('system_settings')
        .select('key, value, updated_at')
        .order('key');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<void> updateSetting(String key, Object value) {
    return _db
        .from('system_settings')
        .update({'value': value}).eq('key', key);
  }

  Future<List<Map<String, dynamic>>> activity({int limit = 100}) async {
    final rows = await _db
        .from('admin_activity_logs')
        .select('id, admin_id, action, entity, entity_id, details, created_at')
        .order('created_at', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(rows);
  }

  static String friendlyError(Object error) {
    if (error is AuthException) return error.message;
    if (error is FunctionException) {
      final details = error.details;
      if (details is Map && details['message'] != null) {
        return details['message'].toString();
      }
      return 'The server rejected the request (${error.status}).';
    }
    if (error is PostgrestException) return error.message;
    return 'Something went wrong. Check your connection and try again.';
  }
}
