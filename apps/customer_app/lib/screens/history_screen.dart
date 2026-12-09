// history_screen.dart
// The full transaction history with status filter chips
// (All / Successful / Pending / Failed / Reversed). When a filter
// matches nothing, the shared EmptyState widget is shown instead
// of a blank list.
import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../models/app_transaction.dart';
import '../widgets/empty_state.dart';
import '../widgets/transaction_tile.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  // null means "All".
  TransactionStatus? _filter;

  static const Map<String, TransactionStatus?> _filters = {
    'All': null,
    'Successful': TransactionStatus.successful,
    'Pending': TransactionStatus.pending,
    'Failed': TransactionStatus.failed,
    'Reversed': TransactionStatus.reversed,
  };

  @override
  Widget build(BuildContext context) {
    final visible = MockData.transactions
        .where((tx) => _filter == null || tx.status == _filter)
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: Column(
        children: [
          // Filter chips row.
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                for (final entry in _filters.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(entry.key),
                      selected: _filter == entry.value,
                      onSelected: (_) =>
                          setState(() => _filter = entry.value),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: visible.isEmpty
                ? const EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No transactions here',
                    message:
                        'Nothing matches this filter yet. Your purchases '
                        'and wallet activity will appear here.',
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Column(
                            children: [
                              for (final tx in visible)
                                TransactionTile(transaction: tx),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
