// data_screen.dart
// Buy Data flow:
//  1. Pick a network (plans update to match).
//  2. Pick a plan — in live mode the plans are the real ClubKonnect
//     catalogue synced into data_plans (Phase 7); demo mode uses the
//     mock plans.
//  3. Enter the beneficiary phone number.
//  4. Review dialog → transaction PIN → the purchase Edge Function
//     debits and delivers (live), or the simulated flow (demo).
import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../models/data_plan.dart';
import '../services/purchase_service.dart';
import '../theme/app_colors.dart';
import '../utils/helpers.dart';
import '../utils/validators.dart';
import '../widgets/app_dialogs.dart';
import '../widgets/gradient_button.dart';
import '../widgets/network_selector.dart';
import 'success_screen.dart';

class DataScreen extends StatefulWidget {
  const DataScreen({super.key});

  @override
  State<DataScreen> createState() => _DataScreenState();
}

class _DataScreenState extends State<DataScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  String _selectedNetwork = 'MTN';
  DataPlan? _selectedPlan;

  // Live catalogue (Phase 7): real plans from data_plans.
  Map<String, List<DataPlan>> _livePlans = const {};
  bool _loadingPlans = false;

  bool get _live => PurchaseService.instance.canUseLiveData;

  List<DataPlan> get _plans => _live
      ? (_livePlans[_selectedNetwork] ?? const [])
      : (MockData.dataPlansByNetwork[_selectedNetwork] ?? const []);

  @override
  void initState() {
    super.initState();
    if (_live) _loadPlans();
  }

  Future<void> _loadPlans() async {
    setState(() => _loadingPlans = true);
    try {
      final plans = await PurchaseService.instance.fetchDataPlans();
      if (!mounted) return;
      setState(() {
        _livePlans = plans;
        _loadingPlans = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingPlans = false);
    }
  }

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _reviewAndBuy() async {
    if (!_formKey.currentState!.validate()) return;
    final plan = _selectedPlan;
    if (plan == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a data plan.')),
      );
      return;
    }
    if (!_live && plan.price > MockData.walletBalance) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Insufficient wallet balance (demo).'),
        ),
      );
      return;
    }

    final phone = _phoneController.text.trim();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirm Purchase'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DetailRow(
              label: 'Plan',
              value: '${plan.name} (${plan.network})',
            ),
            DetailRow(label: 'Phone Number', value: phone),
            DetailRow(label: 'Validity', value: plan.validity),
            DetailRow(label: 'Amount', value: formatNaira(plan.price)),
            if (!_live) ...[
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

    if (!_live) {
      showLoadingDialog(context, message: 'Processing purchase…');
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      if (!mounted) return;
      Navigator.of(context).pop(); // close the loading dialog
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SuccessScreen(
            description: 'You bought ${plan.name} Data (${plan.network})',
            amount: plan.price,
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
      final outcome = await PurchaseService.instance.buyData(
        planId: plan.id,
        phone: phone,
        pin: pin,
      );
      if (!mounted) return;
      Navigator.of(context).pop(); // close the loading dialog
      if (outcome.isSuccess) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SuccessScreen(
              description: 'You bought ${plan.name} Data (${plan.network})',
              amount: plan.price,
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
      appBar: AppBar(title: const Text('Buy Data')),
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
                onChanged: (name) => setState(() {
                  _selectedNetwork = name;
                  _selectedPlan = null; // plans differ per network
                }),
              ),
              const SizedBox(height: 20),
              const Text(
                'Select Plan',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              // Plan cards for the selected network.
              if (_live && _loadingPlans)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_live && _plans.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No plans available for this network right now.',
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
              for (final plan in _plans)
                Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: _selectedPlan?.id == plan.id
                          ? AppColors.blue
                          : AppColors.border,
                      width: _selectedPlan?.id == plan.id ? 1.6 : 1,
                    ),
                  ),
                  child: ListTile(
                    title: Text(
                      plan.planType.isEmpty
                          ? plan.name
                          : '${plan.name} — ${plan.planType}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: plan.validity.isEmpty
                        ? null
                        : Text('Valid for ${plan.validity}'),
                    trailing: Text(
                      formatNaira(plan.price),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    selected: _selectedPlan?.id == plan.id,
                    onTap: () => setState(() => _selectedPlan = plan),
                  ),
                ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Beneficiary Phone Number',
                  hintText: '0803 000 0000',
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
                validator: Validators.phone,
              ),
              const SizedBox(height: 28),
              GradientButton(label: 'Buy Data', onPressed: _reviewAndBuy),
              const SizedBox(height: 10),
              Center(
                child: Text(
                  _live
                      ? 'Live plans, delivered via ClubKonnect.'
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
