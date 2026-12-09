// validators.dart
// Client-side form validation shared by the auth and purchase screens.
// These checks only guide the user — in Phase 4/5 the server will
// re-validate everything (never trust the client alone).

class Validators {
  /// Returns an error message, or null when the email looks valid.
  static String? email(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Email is required';
    final pattern = RegExp(r'^[\w.\-+]+@[\w\-]+\.[\w.\-]+$');
    if (!pattern.hasMatch(v)) return 'Enter a valid email address';
    return null;
  }

  /// Passwords must be at least 6 characters (Supabase default policy).
  static String? password(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'Password is required';
    if (v.length < 6) return 'Password must be at least 6 characters';
    return null;
  }

  /// Builds a confirm-password validator. [currentPassword] is a
  /// function so the validator reads the password field's value at
  /// validation time (not when the widget was built).
  static String? Function(String?) confirmPassword(
    String Function() currentPassword,
  ) {
    return (String? value) {
      if ((value ?? '').isEmpty) return 'Please repeat your password';
      if (value != currentPassword()) return 'Passwords do not match';
      return null;
    };
  }

  /// Nigerian phone numbers: 0803... (11 digits) or +234 803...
  static String? phone(String? value) {
    final v = (value ?? '').replaceAll(RegExp(r'[\s\-]'), '');
    if (v.isEmpty) return 'Phone number is required';
    final local = RegExp(r'^0[789][01]\d{8}$');
    final intl = RegExp(r'^\+234[789][01]\d{8}$');
    if (!local.hasMatch(v) && !intl.hasMatch(v)) {
      return 'Enter a valid Nigerian phone number';
    }
    return null;
  }

  /// Referral code is OPTIONAL: empty is fine. When given, it should
  /// look like the codes Zentra generates ('ZTR' + 6 characters),
  /// but we accept any short alphanumeric code — the database only
  /// links a referrer when the code actually matches a profile.
  static String? referralCode(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return null;
    if (!RegExp(r'^[A-Za-z0-9]{4,12}$').hasMatch(v)) {
      return 'Enter a valid referral code';
    }
    return null;
  }

  static String? fullName(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Full name is required';
    if (v.length < 3) return 'Enter your full name';
    return null;
  }

  /// Airtime amount: a whole number between ₦50 and ₦50,000.
  static String? airtimeAmount(String? value) {
    final v = (value ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (v.isEmpty) return 'Amount is required';
    final amount = int.tryParse(v);
    if (amount == null) return 'Enter a valid amount';
    if (amount < 50) return 'Minimum airtime is ₦50';
    if (amount > 50000) return 'Maximum airtime is ₦50,000';
    return null;
  }
}
