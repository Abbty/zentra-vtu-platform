// section_header.dart
// A row with a bold section title on the left and an optional
// action ("See All →") on the right.
import 'package:material_ui/material_ui.dart';

class SectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        if (actionLabel != null)
          TextButton(
            onPressed: onAction,
            child: Text('$actionLabel →'),
          ),
      ],
    );
  }
}
