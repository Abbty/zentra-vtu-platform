// users_screen.dart
// Every registered customer with their wallet balance, plus the
// manual credit action (the "customer paid by bank transfer" path).
// Credits go through the wallet-admin Edge Function: engine credit,
// idempotent reference, and an audit-log entry — never a direct
// balance edit.
import 'package:material_ui/material_ui.dart';

import '../services/admin_service.dart';
import '../theme/app_colors.dart';
import '../utils/format.dart';
import '../widgets/admin_widgets.dart';

class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _users = [];
  Map<String, num> _balances = {};
  String _search = '';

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
      final svc = AdminService.instance;
      final users = await svc.users();
      final wallets = await svc.wallets();
      if (!mounted) return;
      setState(() {
        _users = users;
        _balances = {
          for (final w in wallets)
            w['user_id'] as String: (w['balance'] as num?) ?? 0,
        };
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

  List<Map<String, dynamic>> get _filtered {
    if (_search.isEmpty) return _users;
    final q = _search.toLowerCase();
    return _users.where((u) {
      return (u['full_name'] ?? '').toString().toLowerCase().contains(q) ||
          (u['email'] ?? '').toString().toLowerCase().contains(q) ||
          (u['phone'] ?? '').toString().contains(q);
    }).toList();
  }

  Future<void> _credit(Map<String, dynamic> user) async {
    final amountCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Credit ${user['full_name'] ?? 'user'}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Current balance: ${naira(_balances[user['id']])}. '
              'Use this only for money actually received (e.g. a '
              'verified bank transfer). The credit is recorded in the '
              'audit log.',
              style: const TextStyle(color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount (₦)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Reason (required for audit)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Credit wallet'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final amount = num.tryParse(amountCtrl.text.trim());
    final reason = reasonCtrl.text.trim();
    if (amount == null || amount <= 0 || reason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid amount and a reason.'),
        ),
      );
      return;
    }
    try {
      final result = await AdminService.instance.creditWallet(
        userId: user['id'] as String,
        amount: amount,
        reason: reason,
        // Idempotency reference: unique per dialog confirmation.
        reference:
            'ADM-${DateTime.now().millisecondsSinceEpoch}-${user['id'].toString().substring(0, 8)}',
      );
      if (!mounted) return;
      final newBalance = result['balance_after'] ?? result['balance'];
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            newBalance != null
                ? 'Credited. New balance: ${naira(num.tryParse(newBalance.toString()))}'
                : 'Wallet credited.',
          ),
        ),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AdminService.friendlyError(e))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return LoadState(error: _error, onRetry: _load);
    final users = _filtered;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _search = v),
                  decoration: const InputDecoration(
                    labelText: 'Search name, email or phone',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              IconButton(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh',
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: users.isEmpty
                ? const LoadState(emptyText: 'No users match.')
                : Card(
                    child: ListView.separated(
                      itemCount: users.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final u = users[i];
                        return ListTile(
                          leading: CircleAvatar(
                            child: Text(
                              (u['full_name'] ?? '?')
                                  .toString()
                                  .characters
                                  .first
                                  .toUpperCase(),
                            ),
                          ),
                          title: Text(u['full_name'] ?? 'Unnamed'),
                          subtitle: Text(
                            '${u['email'] ?? ''} • ${u['phone'] ?? ''}\n'
                            'Joined ${dateTime(u['created_at'])} • '
                            'Referral ${u['referral_code'] ?? '—'}',
                          ),
                          isThreeLine: true,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                naira(_balances[u['id']]),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 12),
                              FilledButton.tonal(
                                onPressed: () => _credit(u),
                                child: const Text('Credit'),
                              ),
                            ],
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
