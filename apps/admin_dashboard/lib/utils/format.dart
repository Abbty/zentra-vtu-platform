// format.dart
// Small display helpers shared by the admin screens: naira amounts
// and timestamps, kept in one place so every table formats the same.

/// 1234567.8 -> "₦1,234,567.80"
String naira(num? value) {
  if (value == null) return '₦0.00';
  final fixed = value.toDouble().toStringAsFixed(2);
  final parts = fixed.split('.');
  final whole = parts[0];
  final buf = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) buf.write(',');
    buf.write(whole[i]);
  }
  return '₦$buf.${parts[1]}';
}

/// ISO timestamp -> "28 Nov 2026, 17:27" (local time).
String dateTime(Object? raw) {
  if (raw == null) return '—';
  final parsed = DateTime.tryParse(raw.toString());
  if (parsed == null) return raw.toString();
  final local = parsed.toLocal();
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '${local.day} ${months[local.month - 1]} ${local.year}, $hh:$mm';
}

/// "successful" -> green, "failed" -> red, everything else -> grey.
int statusColorKey(String? status) {
  switch (status) {
    case 'successful':
    case 'completed':
      return 1;
    case 'failed':
    case 'reversed':
      return -1;
    default:
      return 0;
  }
}
