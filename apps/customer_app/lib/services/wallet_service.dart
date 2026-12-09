// wallet_service.dart
// Reads the signed-in user's REAL wallet from Supabase (Phase 5).
//
// Reads go through the normal Supabase client with the user's own
// session: Row Level Security guarantees a user can only ever read
// their own wallet, ledger and transactions. This service never writes
// money — credits/debits happen server-side in the wallet engine
// (PostgreSQL functions called by Edge Functions). The only write
// here is the transaction PIN, via the set_transaction_pin RPC, which
// only ever touches the caller's own profile and stores a hash.
//
// When Supabase is not configured (demo mode) or nobody is signed in,
// screens keep using mock_data.dart instead — see [canUseLiveData].
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../models/app_transaction.dart';
import 'auth_service.dart';

/// Everything the wallet UI needs, in one fetch.
class WalletData {
  /// Current wallet balance in naira (0 when no wallet row exists yet).
  final double balance;

  /// Wallet currency code, e.g. 'NGN'.
  final String currency;

  /// Newest first: the permanent money in/out record (wallet_ledger).
  final List<AppTransaction> ledgerEntries;

  /// Newest first: purchases and funding attempts (transactions).
  final List<AppTransaction> transactions;

  const WalletData({
    required this.balance,
    required this.currency,
    required this.ledgerEntries,
    required this.transactions,
  });
}

class WalletService {
  WalletService._();

  /// Single shared instance: `WalletService.instance.fetchWalletData()`.
  static final WalletService instance = WalletService._();

  /// True when the app was built/run with Supabase settings.
  bool get isConfigured => AppConfig.isSupabaseConfigured;

  /// True only when live wallet data can actually be loaded: Supabase
  /// is configured AND a user is signed in. Screens use this to choose
  /// between live data and the Phase 3 demo data.
  bool get canUseLiveData =>
      isConfigured && AuthService.instance.isSignedIn;

  SupabaseClient get _client => Supabase.instance.client;

  /// Loads the wallet row, the last 20 ledger entries and the last 20
  /// transactions for the signed-in user. Throws when signed out.
  Future<WalletData> fetchWalletData() async {
    final user = AuthService.instance.currentUser;
    if (user == null) {
      throw StateError('Cannot load wallet data: no signed-in user.');
    }

    final walletRow = await _client
        .from('user_wallets')
        .select('balance, currency')
        .eq('user_id', user.id)
        .maybeSingle();

    final ledgerRows = await _client
        .from('wallet_ledger')
        .select(
          'type, amount, reference, source, description, created_at',
        )
        .eq('user_id', user.id)
        .order('created_at', ascending: false)
        .limit(20);

    final transactionRows = await _client
        .from('transactions')
        .select(
          'reference, service_type, amount, status, beneficiary, '
          'network, description, created_at',
        )
        .eq('user_id', user.id)
        .order('created_at', ascending: false)
        .limit(20);

    return WalletData(
      balance: walletRow == null
          ? 0
          : (walletRow['balance'] as num).toDouble(),
      currency: (walletRow?['currency'] as String?) ?? 'NGN',
      ledgerEntries: [
        for (final row in ledgerRows) _ledgerEntryFromRow(row),
      ],
      transactions: [
        for (final row in transactionRows) _transactionFromRow(row),
      ],
    );
  }

  /// Sets (or replaces) the signed-in user's 4-digit transaction PIN.
  /// The PIN is hashed in the database (bcrypt via pgcrypto) — it is
  /// never stored or logged in plain text. Throws PostgrestException
  /// with a readable message when the PIN format is rejected.
  Future<void> setTransactionPin(String pin) async {
    await _client.rpc('set_transaction_pin', params: {'p_pin': pin});
  }

  /// True when the signed-in user has set a transaction PIN.
  Future<bool> hasTransactionPin() async {
    final result = await _client.rpc('has_transaction_pin');
    return result == true;
  }

  /// Turns an error from Supabase into a message a person can act on.
  static String friendlyError(Object error) {
    if (error is PostgrestException) return error.message;
    if (error is AuthException) return error.message;
    return 'Something went wrong. Check your connection and try again.';
  }

  // --- Row mapping ---------------------------------------------------

  /// wallet_ledger row -> display transaction. Ledger entries are
  /// final money movements, so their display status is 'successful';
  /// the sign comes from the entry type (amount is stored positive).
  AppTransaction _ledgerEntryFromRow(Map<String, dynamic> row) {
    final isCredit = row['type'] == 'credit';
    final amount = (row['amount'] as num).toDouble();
    final source = row['source'] as String?;
    final description = row['description'] as String?;
    return AppTransaction(
      id: row['reference'] as String,
      type: _typeForSource(source),
      title: (description != null && description.isNotEmpty)
          ? description
          : _titleForSource(source, isCredit),
      subtitle: row['reference'] as String,
      amount: isCredit ? amount : -amount,
      dateTime: DateTime.parse(row['created_at'] as String),
      status: TransactionStatus.successful,
    );
  }

  /// transactions row -> display transaction. Purchases are money
  /// out (negative); funding is money in (positive).
  AppTransaction _transactionFromRow(Map<String, dynamic> row) {
    final serviceType = row['service_type'] as String;
    final amount = (row['amount'] as num).toDouble();
    final isFunding = serviceType == 'funding';
    final description = row['description'] as String?;
    final network = row['network'] as String?;
    final beneficiary = row['beneficiary'] as String?;
    final subtitleParts = [
      if (network != null && network.isNotEmpty) network,
      if (beneficiary != null && beneficiary.isNotEmpty) beneficiary,
    ];
    return AppTransaction(
      id: row['reference'] as String,
      type: _typeForService(serviceType),
      title: (description != null && description.isNotEmpty)
          ? description
          : _titleForService(serviceType),
      subtitle: subtitleParts.isEmpty
          ? (row['reference'] as String)
          : subtitleParts.join(' • '),
      amount: isFunding ? amount : -amount,
      dateTime: DateTime.parse(row['created_at'] as String),
      status: _statusFromString(row['status'] as String),
    );
  }

  TransactionType _typeForSource(String? source) {
    switch (source) {
      case 'airtime_purchase':
        return TransactionType.airtime;
      case 'data_purchase':
        return TransactionType.data;
      default:
        // funding, refund, referral_reward, admin_adjustment and any
        // future credit/debit source display as wallet activity.
        return TransactionType.walletFunding;
    }
  }

  TransactionType _typeForService(String serviceType) {
    switch (serviceType) {
      case 'airtime':
        return TransactionType.airtime;
      case 'data':
        return TransactionType.data;
      case 'electricity':
        return TransactionType.electricity;
      case 'cable':
        return TransactionType.cableTv;
      default:
        // 'funding', plus 'exam'/'other' which the display model has
        // no dedicated kind for yet.
        return TransactionType.walletFunding;
    }
  }

  String _titleForSource(String? source, bool isCredit) {
    switch (source) {
      case 'funding':
        return 'Wallet Funding';
      case 'refund':
        return 'Refund';
      case 'referral_reward':
        return 'Referral Reward';
      case 'admin_adjustment':
        return 'Wallet Credit';
      case 'airtime_purchase':
        return 'Airtime Purchase';
      case 'data_purchase':
        return 'Data Purchase';
      default:
        return isCredit ? 'Wallet Credit' : 'Wallet Debit';
    }
  }

  String _titleForService(String serviceType) {
    switch (serviceType) {
      case 'airtime':
        return 'Airtime Purchase';
      case 'data':
        return 'Data Purchase';
      case 'electricity':
        return 'Electricity Payment';
      case 'cable':
        return 'Cable TV Subscription';
      case 'exam':
        return 'Exam PIN Purchase';
      case 'funding':
        return 'Wallet Funding';
      default:
        return 'Transaction';
    }
  }

  TransactionStatus _statusFromString(String status) {
    switch (status) {
      case 'successful':
        return TransactionStatus.successful;
      case 'failed':
        return TransactionStatus.failed;
      case 'reversed':
        return TransactionStatus.reversed;
      default:
        return TransactionStatus.pending;
    }
  }
}
