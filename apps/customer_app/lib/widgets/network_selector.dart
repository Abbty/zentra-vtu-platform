// network_selector.dart
// A horizontal row of selectable network chips (MTN, Airtel, Glo,
// 9mobile) used by both the Airtime and Data purchase screens.
import 'package:material_ui/material_ui.dart';

import '../models/network_service.dart';
import '../theme/app_colors.dart';

class NetworkSelector extends StatelessWidget {
  final String selected; // currently selected network name
  final ValueChanged<String> onChanged;

  const NetworkSelector({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      children: [
        for (final network in kNetworks)
          ChoiceChip(
            label: Text(network.name),
            selected: selected == network.name,
            selectedColor: AppColors.blue.withValues(alpha: 0.18),
            onSelected: (_) => onChanged(network.name),
          ),
      ],
    );
  }
}
