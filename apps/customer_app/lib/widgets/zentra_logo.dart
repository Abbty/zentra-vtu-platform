// zentra_logo.dart
// The Zentra "Z" mark: a bold italic Z inside a gradient rounded box,
// drawn with widgets only (no image asset needed).
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

class ZentraLogo extends StatelessWidget {
  final double size;

  const ZentraLogo({super.key, this.size = 64});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: AppColors.brandGradient,
        borderRadius: BorderRadius.circular(size * 0.26),
        boxShadow: [
          BoxShadow(
            color: AppColors.blue.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Center(
        child: Text(
          'Z',
          style: TextStyle(
            color: Colors.white,
            fontSize: size * 0.58,
            fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic,
            height: 1,
          ),
        ),
      ),
    );
  }
}
