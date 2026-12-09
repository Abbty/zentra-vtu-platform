// app_transaction.dart
// A single wallet/service transaction, as shown in History and Home.
// In Phase 5 this will be filled from the Supabase `transactions` table;
// for Phase 3 it is only built from mock_data.dart.

/// The lifecycle of a transaction (mirrors the Phase 1 design).
enum TransactionStatus { successful, pending, failed, reversed }

/// What kind of service a transaction belongs to.
enum TransactionType { airtime, data, walletFunding, electricity, cableTv }

class AppTransaction {
  final String id; // e.g. ZTR-20261124-001
  final TransactionType type;
  final String title; // e.g. "Data Purchase"
  final String subtitle; // e.g. "MTN 1.5GB"
  final double amount; // negative = money out, positive = money in
  final DateTime dateTime;
  final TransactionStatus status;

  const AppTransaction({
    required this.id,
    required this.type,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.dateTime,
    required this.status,
  });

  /// True when money entered the wallet (funding, refunds).
  bool get isCredit => amount >= 0;
}

/// Human-readable label for a status, used by the status pills.
String transactionStatusLabel(TransactionStatus status) {
  switch (status) {
    case TransactionStatus.successful:
      return 'Successful';
    case TransactionStatus.pending:
      return 'Pending';
    case TransactionStatus.failed:
      return 'Failed';
    case TransactionStatus.reversed:
      return 'Reversed';
  }
}
