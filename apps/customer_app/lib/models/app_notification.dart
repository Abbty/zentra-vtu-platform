// app_notification.dart
// One in-app notification (transaction alerts, promos, security).
// Phase 3: mock data only. Phase 9: real rows from the Supabase
// `notifications` table (created server-side by database triggers),
// mapped with [AppNotification.fromRow].

enum NotificationKind { transaction, promo, security }

class AppNotification {
  final String id;
  final String title;
  final String body;
  final DateTime dateTime;
  final NotificationKind kind;
  final bool isRead;

  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.dateTime,
    required this.kind,
    this.isRead = false,
  });

  /// Maps a `notifications` table row. The table's free-text `type`
  /// ('transaction' | 'funding' | 'promo' | 'security' | 'system')
  /// collapses onto the three display kinds.
  factory AppNotification.fromRow(Map<String, dynamic> row) {
    final type = (row['type'] as String?) ?? 'transaction';
    final kind = switch (type) {
      'promo' => NotificationKind.promo,
      'security' || 'system' => NotificationKind.security,
      _ => NotificationKind.transaction,
    };
    return AppNotification(
      id: row['id'] as String,
      title: (row['title'] as String?) ?? 'Notification',
      body: (row['body'] as String?) ?? '',
      dateTime:
          DateTime.tryParse((row['created_at'] as String?) ?? '') ??
              DateTime.now(),
      kind: kind,
      isRead: (row['is_read'] as bool?) ?? false,
    );
  }

  AppNotification copyWith({bool? isRead}) {
    return AppNotification(
      id: id,
      title: title,
      body: body,
      dateTime: dateTime,
      kind: kind,
      isRead: isRead ?? this.isRead,
    );
  }
}
