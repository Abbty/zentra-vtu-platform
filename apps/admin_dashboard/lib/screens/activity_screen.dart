// activity_screen.dart
// The admin audit trail: who did what, and when. Written by the
// server (e.g. wallet-admin writes a row for every manual credit);
// this screen is read-only.
import 'package:material_ui/material_ui.dart';

import '../services/admin_service.dart';
import '../utils/format.dart';
import '../widgets/admin_widgets.dart';

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _rows = [];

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
      final rows = await AdminService.instance.activity();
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
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return LoadState(error: _error, onRetry: _load);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Card(
        child: _rows.isEmpty
            ? const LoadState(emptyText: 'No admin actions recorded yet.')
            : ListView.separated(
                itemCount: _rows.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final r = _rows[i];
                  final details = r['details'];
                  return ListTile(
                    leading: const Icon(Icons.history),
                    title: Text(r['action'] ?? 'action'),
                    subtitle: Text(
                      '${r['entity'] ?? ''} ${r['entity_id'] ?? ''}\n'
                      '${details is Map ? details.toString() : ''}\n'
                      '${dateTime(r['created_at'])}',
                    ),
                    isThreeLine: true,
                  );
                },
              ),
      ),
    );
  }
}
