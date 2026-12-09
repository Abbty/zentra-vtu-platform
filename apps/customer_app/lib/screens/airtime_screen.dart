// airtime_screen.dart
// Buy Airtime flow:
//  1. Pick a network, or let the app detect it from the phone prefix.
//  2. Enter phone number + amount (or tap a quick-amount chip).
//  3. Review the confirmation dialog.
//  4. Live mode: enter the transaction PIN — the purchase Edge
//     Function debits the wallet and delivers via ClubKonnect
//     (Phase 7). Demo mode keeps the Phase 3 simulated flow.
import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../models/network_service.dart';
import '../services/purchase_service.dart';
import '../utils/helpers.dart';
import '../utils/validators.dart';
import '../widgets/app_dialogs.dart';
import '../widgets/gradient_button.dart';
import '../widgets/network_selector.dart';
import 'success_screen.dart';

class AirtimeScreen extends StatefulWidget {
  const AirtimeScreen({super.key});

  @override
  State<AirtimeScreen> createState() => _AirtimeScreenState();
}

class _AirtimeScreenState extends State<AirtimeScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  final _amountController = TextEditingController();
  String _selectedNetwork = 'MTN';

  static const List<int> _quickAmounts = [100, 200, 500, 1000, 2000, 5000];

  @override
  void dispose() {
    _phoneController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  // Auto-detect: as the user types, guess the network from the prefix.
  void _onPhoneChanged(String value) {
    final detected = detectNetwork(value);
    if (detected != null && detected != _selectedNetwork) {
      setState(() => _selectedNetwork = detected);
    }
  }

  Future<void> _reviewAndBuy() async {
    if (!_formKey.currentState!.validate()) return;

    final phone = _phoneController.text.trim();
    final amount = double.parse(_amountController.text.trim());
    final live = PurchaseService.instance.canUseLiveData;

    // Demo balance check against the mock wallet balance (demo only —
    // in live mode the server enforces the real balance).
    if (!live && amount > MockData.walletBalance) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Insufficient wallet balance (demo).'),
        ),
      );
      return;
    }

    // Step 3: confirmation dialog.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirm Purchase'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DetailRow(label: 'Service', value: '$_selectedNetwork Airtime'),
            DetailRow(label: 'Phone Number', value: phone),
            DetailRow(label: 'Amount', value: formatNaira(amount)),
            if (!live) ...[
              const SizedBox(height: 8),
              const Text(
                'Demo only — no real purchase will be made.',
                style: TextStyle(color: Colors.grey, fontSize: 12),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    if (!live) {
      // Demo: brief processing spinner, then the success screen.
      showLoadingDialog(context, message: 'Processing purchase…');
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      if (!mounted) return;
      Navigator.of(context).pop(); // close the loading dialog
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SuccessScreen(
            description: 'You bought ${formatNaira(amount)} Airtime '
                '($_selectedNetwork) for $phone',
            amount: amount,
            reference: generateTransactionRef(),
            dateTime: DateTime.now(),
          ),
        ),
      );
      return;
    }

    // Live: transaction PIN, then the purchase Edge Function.
    final pin = await showPinDialog(context);
    if (pin == null || !mounted) return;

    showLoadingDialog(context, message: 'Processing purchase…');
    try {
      final outcome = await PurchaseService.instance.buyAirtime(
        network: _selectedNetwork,
        amount: amount,
        phone: phone,
        pin: pin,
      );
      if (!mounted) return;
      Navigator.of(context).pop(); // close the loading dialog
      if (outcome.isSuccess) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SuccessScreen(
              description: 'You bought ${formatNaira(amount)} Airtime '
                  '($_selectedNetwork) for $phone',
              amount: amount,
              reference: outcome.reference,
              dateTime: DateTime.now(),
            ),
          ),
        );
      } else if (outcome.isProcessing) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            icon: const Icon(Icons.hourglass_top_rounded, size: 36),
            title: const Text('Order processing'),
            content: Text(
              outcome.message ??
                  'Your order is being delivered. Its final status '
                      'will appear in History.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      } else {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            icon: const Icon(Icons.error_outline_rounded, size: 36),
            title: const Text('Purchase failed'),
            content: Text(
              outcome.message ??
                  'Delivery failed. Your wallet was refunded in full.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    } on PurchaseException catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop(); // close the loading dialog
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (_) {
      if (!mounted) return;
      Navigator.of(context).pop(); // close the loading dialog
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Something went wrong. Please try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Buy Airtime')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Select Network',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              NetworkSelector(
                selected: _selectedNetwork,
                onChanged: (name) =>
                    setState(() => _selectedNetwork = name),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                onChanged: _onPhoneChanged,
                decoration: const InputDecoration(
                  labelText: 'Phone Number',
                  hintText: '0803 000 0000',
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
                validator: Validators.phone,
              ),
              const SizedBox(height: 6),
              const Text(
                'Network is detected automatically from the number.',
                style: TextStyle(color: Colors.grey, fontSize: 12),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _amountController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Amount (₦)',
                  hintText: '500',
                  prefixIcon: Icon(Icons.payments_outlined),
                ),
                validator: Validators.airtimeAmount,
              ),
              const SizedBox(height: 12),
              // Quick amount chips.
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final amount in _quickAmounts)
                    ActionChip(
                      label: Text('₦$amount'),
                      onPressed: () => setState(
                        () => _amountController.text = '$amount',
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 28),
              GradientButton(
                label: 'Buy Airtime',
                onPressed: _reviewAndBuy,
              ),
              const SizedBox(height: 10),
              Center(
                child: Text(
                  PurchaseService.instance.canUseLiveData
                      ? 'Delivered instantly via ClubKonnect.'
                      : 'Demo flow — sign in to buy for real.',
                  style: const TextStyle(color: Colors.grey, fontSize: 11),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
