// app_dialogs.dart
// Shared pop-up dialogs: "coming soon" for services not built yet,
// and a simple message dialog. Centralised so every screen explains
// unfinished features the same, honest way.
import 'package:material_ui/material_ui.dart';

/// Tells the user a service is planned but not built in this phase.
Future<void> showComingSoonDialog(
  BuildContext context, {
  required String service,
  required String phaseNote,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: const Icon(Icons.rocket_launch_rounded, size: 36),
      title: Text('$service is coming soon'),
      content: Text(phaseNote),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

/// Shows the brief "processing" spinner during a demo purchase.
void showLoadingDialog(BuildContext context, {String message = 'Processing…'}) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(
        children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 16),
          Text(message),
        ],
      ),
    ),
  );
}

/// Asks for the 4-digit transaction PIN. Returns the PIN, or null
/// when the user cancels. The PIN is sent to the purchase Edge
/// Function, which verifies it server-side against the stored hash —
/// the app itself never checks it.
Future<String?> showPinDialog(BuildContext context) async {
  final controller = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Enter transaction PIN'),
      content: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        obscureText: true,
        maxLength: 4,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: '4-digit PIN',
          counterText: '',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final pin = controller.text.trim();
            if (RegExp(r'^[0-9]{4}$').hasMatch(pin)) {
              Navigator.of(dialogContext).pop(pin);
            }
          },
          child: const Text('Continue'),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

/// A row of label/value inside the purchase confirmation dialog.
class DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const DetailRow({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.grey),
          ),
          Flexible(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w700),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }
}
