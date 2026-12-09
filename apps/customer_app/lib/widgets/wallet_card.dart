// wallet_card.dart
// The blue gradient wallet balance card on Home and Wallet screens.
// [balance] is passed in by the screen — in Phase 3 it comes from
// mock_data.dart; in Phase 5 it will come from the real wallet ledger.
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../utils/helpers.dart';

class WalletCard extends StatelessWidget {
  final double balance;
  final VoidCallback onFundWallet;

  const WalletCard({
    super.key,
    required this.balance,
    required this.onFundWallet,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.brandGradient,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.blue.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Wallet Balance',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              Icon(
                Icons.account_balance_wallet_rounded,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            formatNaira(balance),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          // The white "Fund Wallet" pill from the brand mockup.
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppColors.blue,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                textStyle: const TextStyle(fontWeight: FontWeight.w700),
              ),
              onPressed: onFundWallet,
              child: const Text('Fund Wallet'),
            ),
          ),
        ],
      ),
    );
  }
}
