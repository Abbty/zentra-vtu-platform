// overview_screen.dart
// The dashboard home: headline numbers (users, money held, sales),
// the ClubKonnect float, and the most recent transactions.
import 'package:material_ui/material_ui.dart';

import '../services/admin_service.dart';
import '../utils/format.dart';
import '../widgets/admin_widgets.dart';

class OverviewScreen extends StatefulWidget {
  const OverviewScreen({super.key});

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  bool _loading = true;
  String? _error;
  int _users = 0;
  num _floatHeld = 0;
  num _salesVolume = 0;
  int _txCount = 0;
  int _txFailed = 0;
  String? _providerBalance;
  List<Map<String, dynamic>> _recent = [];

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
      final users = await svc.userCount();
      final wallets = await svc.wallets();
      final txs = await svc.transactions(limit: 500);
      final provider = await svc.providerBalance();
      num floatHeld = 0;
      for (final w in wallets) {
        floatHeld += (w['balance'] as num?) ?? 0;
      }
      num volume = 0;
      var failed = 0;
      for (final t in txs) {
        if (t['status'] == 'successful') {
          volume += (t['amount'] as num?) ?? 0;
        }
        if (t['status'] == 'failed') failed++;
      }
      if (!mounted) return;
      setState(() {
        _users = users;
        _floatHeld = floatHeld;
        _salesVolume = volume;
        _txCount = txs.length;
        _txFailed = failed;
        _providerBalance = provider;
        _recent = txs.take(10).toList();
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
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return LoadState(error: _error, onRetry: _load);
    }
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            SizedBox(
              width: 240,
              child: StatCard(
                label: 'Registered users',
                value: '$_users',
                icon: Icons.people_outline,
              ),
            ),
            SizedBox(
              width: 240,
              child: StatCard(
                label: 'Customer wallet float',
                value: naira(_floatHeld),
                icon: Icons.account_balance_wallet_outlined,
                caption: 'Total held in user wallets',
              ),
            ),
            SizedBox(
              width: 240,
              child: StatCard(
                label: 'Successful sales volume',
                value: naira(_salesVolume),
                icon: Icons.trending_up,
                caption: 'Across the latest $_txCount transactions',
              ),
            ),
            SizedBox(
              width: 240,
              child: StatCard(
                label: 'Failed transactions',
                value: '$_txFailed',
                icon: Icons.error_outline,
                caption: 'In the latest $_txCount transactions',
              ),
            ),
            SizedBox(
              width: 240,
              child: StatCard(
                label: 'ClubKonnect float',
                value: _providerBalance == null
                    ? '—'
                    : naira(num.tryParse(_providerBalance!)),
                icon: Icons.cloud_outlined,
                caption: 'Provider wallet balance',
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        SectionTitle(
          text: 'Recent transactions',
          trailing: IconButton(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: _recent.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No transactions yet.'),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _recent.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final t = _recent[i];
                    return ListTile(
                      title: Text(
                        '${t['service_type']} • ${naira(t['amount'] as num?)}',
                      ),
                      subtitle: Text(
                        '${t['beneficiary'] ?? ''} • ${dateTime(t['created_at'])}',
                      ),
                      trailing: StatusChip(status: t['status'] as String?),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
