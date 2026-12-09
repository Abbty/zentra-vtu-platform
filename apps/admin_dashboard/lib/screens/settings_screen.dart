// settings_screen.dart
// Platform settings from system_settings (key/value). Values are
// JSON: numbers stay numbers, text stays text. Editing is limited
// to admins by Row Level Security (Phase 8 migration).
import 'package:material_ui/material_ui.dart';

import '../services/admin_service.dart';
import '../utils/format.dart';
import '../widgets/admin_widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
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
      final rows = await AdminService.instance.settings();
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

  Future<void> _edit(Map<String, dynamic> row) async {
    final current = row['value'];
    final ctrl = TextEditingController(
      text: current is String ? current : current.toString(),
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(row['key'] as String),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(labelText: 'Value'),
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
    final raw = ctrl.text.trim();
    // Keep numbers numeric so server code reading e.g.
    // data_markup_percent keeps working.
    final Object value = num.tryParse(raw) ?? raw;
    try {
      await AdminService.instance.updateSetting(row['key'] as String, value);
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
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Card(
        child: _rows.isEmpty
            ? const LoadState(emptyText: 'No settings found.')
            : ListView.separated(
                itemCount: _rows.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final r = _rows[i];
                  return ListTile(
                    title: Text(r['key'] as String),
                    subtitle: Text(
                      'Updated ${dateTime(r['updated_at'])}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${r['value']}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _edit(r),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}
