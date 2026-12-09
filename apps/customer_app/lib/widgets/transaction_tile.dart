// transaction_tile.dart
// One row in a transaction list: status icon, title, subtitle,
// amount and a coloured status pill. Used by Home, History, Wallet.
import 'package:material_ui/material_ui.dart';

import '../models/app_transaction.dart';
import '../theme/app_colors.dart';
import '../utils/helpers.dart';

class TransactionTile extends StatelessWidget {
  final AppTransaction transaction;

  const TransactionTile({super.key, required this.transaction});

  Color get _statusColor {
    switch (transaction.status) {
      case TransactionStatus.successful:
        return AppColors.success;
      case TransactionStatus.pending:
        return AppColors.warning;
      case TransactionStatus.failed:
        return AppColors.error;
      case TransactionStatus.reversed:
        return AppColors.pending;
    }
  }

  IconData get _statusIcon {
    switch (transaction.status) {
      case TransactionStatus.successful:
        return Icons.check;
      case TransactionStatus.pending:
        return Icons.schedule;
      case TransactionStatus.failed:
        return Icons.close;
      case TransactionStatus.reversed:
        return Icons.undo;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _statusColor;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          // Round status icon, like the green checks in the mockup.
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(_statusIcon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  transaction.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${transaction.subtitle} • '
                  '${formatRelativeTime(transaction.dateTime)}',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatNaira(transaction.amount, withSign: true),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color:
                      transaction.isCredit ? AppColors.success : null,
                ),
              ),
              const SizedBox(height: 4),
              // Status pill.
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  transactionStatusLabel(transaction.status),
                  style: TextStyle(
                    color: color,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
