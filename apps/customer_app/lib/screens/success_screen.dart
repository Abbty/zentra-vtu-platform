// success_screen.dart
// The "Purchase Successful!" screen from the brand mockup, shown at
// the end of the demo airtime/data flows: big green check, amount,
// transaction ref, date & time, status pill, Back to Home.
// NOTE: in Phase 3 this confirms a DEMO only — nothing was bought.
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../utils/helpers.dart';
import '../widgets/gradient_button.dart';

class SuccessScreen extends StatelessWidget {
  final String description; // e.g. "You bought 1.5GB Data (MTN)"
  final double amount;
  final String reference; // e.g. ZTR-20261124-001
  final DateTime dateTime;

  const SuccessScreen({
    super.key,
    required this.description,
    required this.amount,
    required this.reference,
    required this.dateTime,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              // Big green check circle, as in the mockup.
              Container(
                width: 104,
                height: 104,
                decoration: const BoxDecoration(
                  color: AppColors.success,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_rounded,
                  color: Colors.white,
                  size: 58,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Purchase Successful!',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                description,
                style: const TextStyle(color: Colors.grey, fontSize: 15),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                '- ${formatNaira(amount)}',
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 28),
              // Receipt-style details card.
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _row('Transaction Ref', reference),
                      const Divider(height: 20),
                      _row('Date & Time', formatDateTime(dateTime)),
                      const Divider(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Status',
                            style: TextStyle(color: Colors.grey),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  AppColors.success.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Text(
                              'Successful',
                              style: TextStyle(
                                color: AppColors.success,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Demo transaction — no real purchase was made.',
                style: TextStyle(color: Colors.grey, fontSize: 12),
              ),
              const Spacer(),
              GradientButton(
                label: 'Back to Home',
                // Pop every pushed screen until we are back at the
                // main shell (the first route).
                onPressed: () => Navigator.of(context)
                    .popUntil((route) => route.isFirst),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.grey)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    );
  }
}
