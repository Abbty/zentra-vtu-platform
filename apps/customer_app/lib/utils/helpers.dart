// helpers.dart
// Small formatting helpers shared by screens (money, dates, refs).
// Written by hand so the app needs no extra packages for this.

/// Formats a naira amount: 12500 -> "₦12,500.00".
String formatNaira(double amount, {bool withSign = false}) {
  final sign = amount < 0 ? '-' : (withSign ? '+' : '');
  final absolute = amount.abs();
  final whole = absolute.truncate().toString();
  final cents = ((absolute - absolute.truncate()) * 100)
      .round()
      .toString()
      .padLeft(2, '0');

  // Insert a comma every 3 digits from the right.
  final buffer = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    buffer.write(whole[i]);
    final remaining = whole.length - i - 1;
    if (remaining > 0 && remaining % 3 == 0) buffer.write(',');
  }
  return '$sign₦$buffer.$cents';
}

const List<String> _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Formats a date/time like the brand mockup: "24 Nov 2026, 09:45 AM".
String formatDateTime(DateTime dt) {
  final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final minute = dt.minute.toString().padLeft(2, '0');
  final period = dt.hour >= 12 ? 'PM' : 'AM';
  final hour = hour12.toString().padLeft(2, '0');
  return '${dt.day} ${_months[dt.month - 1]} ${dt.year}, $hour:$minute $period';
}

/// Short relative label for lists: "2 mins ago", "Yesterday", etc.
String formatRelativeTime(DateTime dt) {
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} mins ago';
  if (diff.inHours < 24) return '${diff.inHours} hrs ago';
  if (diff.inDays == 1) return 'Yesterday';
  if (diff.inDays < 7) return '${diff.inDays} days ago';
  return formatDateTime(dt);
}

/// Builds a transaction reference in the brand format: ZTR-20261124-001.
/// Phase 5 will generate refs on the server; this is for UI demos only.
String generateTransactionRef() {
  final now = DateTime.now();
  final date = '${now.year}'
      '${now.month.toString().padLeft(2, '0')}'
      '${now.day.toString().padLeft(2, '0')}';
  final suffix = (now.millisecond % 900 + 100).toString();
  return 'ZTR-$date-$suffix';
}
