// app_colors.dart
// The Zentra colour palette, taken from the approved brand image.
// Every screen uses these constants instead of hard-coding colours,
// so the whole app can be re-branded from this one file.
import 'package:material_ui/material_ui.dart';

class AppColors {
  // Deep navy — primary brand background (splash, headers).
  static const Color navy900 = Color(0xFF071A38);
  static const Color navy800 = Color(0xFF0A2148);
  static const Color navy700 = Color(0xFF0E2C5C);

  // Brand blues / teals — used for the logo, buttons and wallet card.
  static const Color blue = Color(0xFF1B6FE0);
  static const Color cyan = Color(0xFF00C2C8);
  static const Color teal = Color(0xFF14D3C4);

  // The signature Zentra gradient (logo, primary buttons, wallet card).
  static const LinearGradient brandGradient = LinearGradient(
    colors: [blue, cyan, teal],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Status colours.
  static const Color success = Color(0xFF22B573);
  static const Color error = Color(0xFFE5484D);
  static const Color warning = Color(0xFFF5A623);
  static const Color pending = Color(0xFF8A94A6);

  // Light theme surfaces and text.
  static const Color lightBackground = Color(0xFFF6F8FB);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color textDark = Color(0xFF0B1B33);
  static const Color textMuted = Color(0xFF6B7A90);
  static const Color border = Color(0xFFE3E9F2);

  // Dark theme surfaces and text.
  static const Color darkBackground = Color(0xFF050F22);
  static const Color darkSurface = Color(0xFF0C2247);
  static const Color textLight = Color(0xFFF2F6FC);
}
