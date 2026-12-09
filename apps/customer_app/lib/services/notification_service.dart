// notification_service.dart
// Reads the signed-in user's REAL notifications from Supabase
// (Phase 9). Notifications are created server-side by database
// triggers (wallet credits, purchase outcomes, referral rewards,
// welcome) — this service only reads them and marks them read,
// which Row Level Security restricts to the owner's own rows.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../models/app_notification.dart';
import 'auth_service.dart';

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  bool get isConfigured => AppConfig.isSupabaseConfigured;

  bool get canUseLiveData =>
      isConfigured && AuthService.instance.isSignedIn;

  SupabaseClient get _client => Supabase.instance.client;

  String get _userId => AuthService.instance.currentUser!.id;

  /// Latest notifications, newest first.
  Future<List<AppNotification>> fetchNotifications({int limit = 50}) async {
    final rows = await _client
        .from('notifications')
        .select('id, title, body, type, is_read, created_at')
        .eq('user_id', _userId)
        .order('created_at', ascending: false)
        .limit(limit);
    return rows
        .map((r) => AppNotification.fromRow(Map<String, dynamic>.from(r)))
        .toList();
  }

  /// Number of unread notifications (for the Home bell badge).
  Future<int> unreadCount() async {
    return _client
        .from('notifications')
        .count()
        .eq('user_id', _userId)
        .eq('is_read', false);
  }

  Future<void> markAsRead(String id) async {
    await _client
        .from('notifications')
        .update({'is_read': true})
        .eq('id', id)
        .eq('user_id', _userId);
  }

  Future<void> markAllAsRead() async {
    await _client
        .from('notifications')
        .update({'is_read': true})
        .eq('user_id', _userId)
        .eq('is_read', false);
  }
}
