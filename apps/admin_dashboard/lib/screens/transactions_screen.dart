// transactions_screen.dart
// All platform transactions with status / service filters — the
// first place to look when a customer says "my purchase failed".
import 'package:material_ui/material_ui.dart';

import '../services/admin_service.dart';
import '../utils/format.dart';
import '../widgets/admin_widgets.dart';

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  bool _loading = true;
  bool _reconciling = false;
  String? _error;
  List<Map<String, dynamic>> _rows = [];
  String? _status;
  String? _service;

  /// Runs the server-side reconciliation sweep and shows its report:
  /// how many pending purchases were settled, and any mismatches
  /// between Zentra's records and the provider's that need a human.
  Future<void> _reconcile() async {
    setState(() => _reconciling = true);
    try {
      final report = await AdminService.instance.reconcile();
      if (!mounted) return;
      final mismatches = report['mismatches'];
      final mismatchCount = mismatches is List ? mismatches.length : 0;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Reconciliation report'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pending checked: ${report['checked_pending'] ?? 0}\n'
                  'Settled successful: ${report['settled_success'] ?? 0}\n'
                  'Settled failed (refunded): ${report['settled_failed'] ?? 0}\n'
                  'Still processing: ${report['still_processing'] ?? 0}\n'
                  'Settled orders re-checked: ${report['mismatches_checked'] ?? 0}\n'
                  'Mismatches needing review: $mismatchCount',
                ),
                if (mismatches is List)
                  for (final m in mismatches) ...[
                    const SizedBox(height: 12),
                    Text(
                      '${m['reference']}\n${m['issue']}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AdminService.friendlyError(e))),
      );
    } finally {
      if (mounted) setState(() => _reconciling = false);
    }
  }

  static const _statuses = [null, 'successful', 'failed', 'pending', 'reversed'];
  static const _services = [null, 'airtime', 'data', 'electricity', 'cable', 'exam', 'funding'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await AdminService.instance.transactions(
        limit: 300,
        status: _status,
        serviceType: _service,
      );
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = AdminService.friendlyError(e);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in _statuses)
                ChoiceChip(
                  label: Text(s ?? 'All statuses'),
                  selected: _status == s,
                  onSelected: (_) {
                    _status = s;
                    _load();
                  },
                ),
              const SizedBox(width: 16),
              for (final s in _services)
                ChoiceChip(
                  label: Text(s ?? 'All services'),
                  selected: _service == s,
                  onSelected: (_) {
                    _service = s;
                    _load();
                  },
                ),
              IconButton(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh',
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _reconciling ? null : _reconcile,
                icon: _reconciling
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.fact_check_outlined),
                label: const Text('Reconcile now'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? LoadState(error: _error, onRetry: _load)
                    : _rows.isEmpty
                        ? const LoadState(
                            emptyText: 'No transactions match these filters.',
                          )
                        : Card(
                            child: ListView.separated(
                              itemCount: _rows.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, i) {
                                final t = _rows[i];
                                return ListTile(
                                  title: Text(
                                    '${t['service_type']} • ${naira(t['amount'] as num?)} • ${t['network'] ?? ''}',
                                  ),
                                  subtitle: Text(
                                    '${t['description'] ?? ''}\n'
                                    '${t['reference']} • ${t['provider'] ?? '—'} • '
                                    '${dateTime(t['created_at'])}',
                                  ),
                                  isThreeLine: true,
                                  trailing: StatusChip(
                                    status: t['status'] as String?,
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
