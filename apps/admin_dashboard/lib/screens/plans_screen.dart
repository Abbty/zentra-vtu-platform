// plans_screen.dart
// The data-plan catalogue: what each plan costs Zentra, what it
// sells for, and whether customers can buy it. Admins can toggle a
// plan on/off, adjust its selling price, and re-sync the catalogue
// from ClubKonnect (which resets prices to cost + markup).
import 'package:material_ui/material_ui.dart';

import '../services/admin_service.dart';
import '../utils/format.dart';
import '../widgets/admin_widgets.dart';

class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key});

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  bool _loading = true;
  bool _syncing = false;
  String? _error;
  List<Map<String, dynamic>> _plans = [];
  String? _network;

  static const _networks = [null, 'MTN', 'AIRTEL', 'GLO', '9MOBILE'];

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
      final plans = await AdminService.instance.plans();
      if (!mounted) return;
      setState(() {
        _plans = plans;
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

  Future<void> _sync() async {
    setState(() => _syncing = true);
    try {
      final result = await AdminService.instance.syncPlans();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result['ok'] == true
                ? 'Synced ${result['plans_synced']} plans from ClubKonnect.'
                : 'Sync failed: ${result['error'] ?? 'unknown error'}',
          ),
        ),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AdminService.friendlyError(e))),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _editPrice(Map<String, dynamic> plan) async {
    final ctrl = TextEditingController(
      text: (plan['price'] as num?)?.toStringAsFixed(0) ?? '',
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(plan['name'] ?? 'Plan'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Cost price: ${naira(plan['cost_price'] as num?)}'),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Selling price (₦)',
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Note: a catalogue sync resets prices to cost + markup.',
              style: TextStyle(fontSize: 12),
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
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final price = num.tryParse(ctrl.text.trim());
    if (price == null || price <= 0) return;
    try {
      await AdminService.instance.setPlanPrice(plan['id'] as String, price);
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
    final plans = _network == null
        ? _plans
        : _plans.where((p) => p['network'] == _network).toList();
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final n in _networks)
                      ChoiceChip(
                        label: Text(n ?? 'All networks'),
                        selected: _network == n,
                        onSelected: (_) => setState(() => _network = n),
                      ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _syncing ? null : _sync,
                icon: _syncing
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.sync),
                label: const Text('Sync from ClubKonnect'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? LoadState(error: _error, onRetry: _load)
                    : plans.isEmpty
                        ? const LoadState(emptyText: 'No plans found.')
                        : Card(
                            child: ListView.separated(
                              itemCount: plans.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, i) {
                                final p = plans[i];
                                final active = p['is_active'] == true;
                                return ListTile(
                                  title: Text(
                                    '${p['network']} • ${p['name']}',
                                  ),
                                  subtitle: Text(
                                    'Cost ${naira(p['cost_price'] as num?)} • '
                                    'Type ${p['plan_type'] ?? '—'} • '
                                    'Code ${p['provider_plan_code'] ?? '—'}',
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        naira(p['price'] as num?),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.edit_outlined),
                                        tooltip: 'Edit selling price',
                                        onPressed: () => _editPrice(p),
                                      ),
                                      Switch(
                                        value: active,
                                        onChanged: (v) async {
                                          try {
                                            await AdminService.instance
                                                .setPlanActive(
                                              p['id'] as String,
                                              v,
                                            );
                                            _load();
                                          } catch (e) {
                                            if (!context.mounted) return;
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  AdminService.friendlyError(e),
                                                ),
                                              ),
                                            );
                                          }
                                        },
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
