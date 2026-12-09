// notifications_screen.dart
// In-app notifications list, opened from the Home bell icon.
// Phase 9: when the app is connected and a user is signed in, this
// shows their REAL notifications from Supabase (created server-side
// by database triggers: wallet funding, purchase results, referral
// rewards). Tapping one marks it read; "Mark all read" clears the
// unread state. In demo mode it falls back to the Phase 3 mock list.
import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../models/app_notification.dart';
import '../services/notification_service.dart';
import '../theme/app_colors.dart';
import '../utils/helpers.dart';
import '../widgets/empty_state.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final bool _live = NotificationService.instance.canUseLiveData;

  // Demo mode keeps a local copy so clearing doesn't mutate mock data.
  List<AppNotification> _items = [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_live) {
      _load();
    } else {
      _items = [...MockData.notifications];
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await NotificationService.instance.fetchNotifications();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load notifications.';
        _loading = false;
      });
    }
  }

  Future<void> _markAllRead() async {
    if (!_live) {
      setState(() => _items = []);
      return;
    }
    setState(() {
      _items = [for (final n in _items) n.copyWith(isRead: true)];
    });
    try {
      await NotificationService.instance.markAllAsRead();
    } catch (_) {
      // The next load will show the true state again.
    }
  }

  Future<void> _openItem(AppNotification item) async {
    if (!_live || item.isRead) return;
    setState(() {
      _items = [
        for (final n in _items)
          n.id == item.id ? n.copyWith(isRead: true) : n,
      ];
    });
    try {
      await NotificationService.instance.markAsRead(item.id);
    } catch (_) {
      // Ignore: state re-syncs on next load.
    }
  }

  IconData _iconFor(NotificationKind kind) {
    switch (kind) {
      case NotificationKind.transaction:
        return Icons.receipt_long_outlined;
      case NotificationKind.promo:
        return Icons.local_offer_outlined;
      case NotificationKind.security:
        return Icons.shield_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (_items.isNotEmpty)
            TextButton(
              onPressed: _markAllRead,
              child: Text(_live ? 'Mark all read' : 'Clear all'),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _load,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : _items.isEmpty
                  ? const EmptyState(
                      icon: Icons.notifications_off_outlined,
                      title: 'No notifications',
                      message:
                          'Transaction alerts and offers will appear here.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final item = _items[index];
                        return Card(
                          child: ListTile(
                            onTap: () => _openItem(item),
                            leading: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color:
                                    AppColors.blue.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _iconFor(item.kind),
                                color: AppColors.blue,
                                size: 20,
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.title,
                                    style: TextStyle(
                                      fontWeight: item.isRead
                                          ? FontWeight.w600
                                          : FontWeight.w800,
                                    ),
                                  ),
                                ),
                                if (!item.isRead)
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: const BoxDecoration(
                                      color: AppColors.teal,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: Text(
                              '${item.body}\n'
                              '${formatRelativeTime(item.dateTime)}',
                            ),
                            isThreeLine: true,
                          ),
                        );
                      },
                    ),
    );
  }
}
