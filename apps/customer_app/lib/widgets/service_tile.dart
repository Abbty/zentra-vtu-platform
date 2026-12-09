// service_tile.dart
// One square shortcut in the Home services grid (Airtime, Data, ...).
// An icon in a soft tinted box with a label underneath.
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

class ServiceTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const ServiceTile({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: color, size: 26),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// Small helper to keep the grid code tidy: the app's service colours.
class ServiceColors {
  static const Color airtime = AppColors.blue;
  static const Color data = AppColors.cyan;
  static const Color electricity = AppColors.warning;
  static const Color cableTv = Color(0xFF7C5CD6);
  static const Color examPin = Color(0xFFE05B9B);
  static const Color wallet = AppColors.teal;
  static const Color rewards = Color(0xFFF07D3C);
  static const Color more = AppColors.pending;
}
