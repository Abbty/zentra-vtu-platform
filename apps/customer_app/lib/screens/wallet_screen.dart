// wallet_screen.dart
// The wallet page: balance card, a Fund Wallet button, and a
// ledger-style list of money in / money out.
//
// Phase 5: when the app is connected to Supabase AND a user is signed
// in, the balance and history are the REAL wallet_ledger from
// WalletService (with loading and error states). In demo mode the
// page keeps showing mock_data.dart, as in Phase 3.
//
// Phase 6: in live mode the Fund Wallet button starts a REAL Paystack
// funding (PaymentService -> paystack-init -> Paystack checkout in
// the browser). The wallet is credited only when Paystack's webhook
// reaches our server — this screen never credits anything itself; it
// watches the payment record and refreshes. In demo mode the button
// only explains that funding needs the live backend.
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/mock_data.dart';
import '../services/payment_service.dart';
import '../services/wallet_service.dart';
import '../utils/helpers.dart';
import '../widgets/app_dialogs.dart';
import '../widgets/empty_state.dart';
import '../widgets/gradient_button.dart';
import '../widgets/section_header.dart';
import '../widgets/transaction_tile.dart';
import '../widgets/wallet_card.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen>
    with WidgetsBindingObserver {
  /// Non-null only in live mode (configured + signed in).
  Future<WalletData>? _walletFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (WalletService.instance.canUseLiveData) {
      _walletFuture = WalletService.instance.fetchWalletData();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Returning from the Paystack browser checkout: quietly reload, so
  /// a credit the webhook already landed shows without a manual retry.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _walletFuture != null) {
      _retryWallet();
    }
  }

  void _retryWallet() {
    setState(() {
      _walletFuture = WalletService.instance.fetchWalletData();
    });
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  /// Demo mode: funding is explained, never simulated. There is no
  /// fake credit anywhere in this app.
  void _fundWalletDemo(BuildContext context) {
    showComingSoonDialog(
      context,
      service: 'Wallet funding (demo)',
      phaseNote: 'This demo build is not connected to the live '
          'backend, so funding is disabled here. In the live app you '
          'fund with Paystack, and your wallet is credited only after '
          'Paystack confirms the payment to our server.',
    );
  }

  /// Live mode: the real Paystack funding flow.
  ///
  /// amount sheet -> paystack-init -> Paystack checkout (browser) ->
  /// "I've completed payment" -> watch the payment record -> refresh.
  /// The credit itself comes from the server webhook, never from here.
  Future<void> _startFunding() async {
    final amount = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _FundingAmountSheet(),
    );
    if (amount == null || !mounted) return;

    showLoadingDialog(context, message: 'Contacting Paystack…');
    final FundingInit init;
    try {
      init = await PaymentService.instance.fundWallet(amount);
    } catch (error) {
      if (!mounted) return;
      Navigator.of(context).pop(); // close the loading dialog
      _showMessage(PaymentService.friendlyError(error));
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(); // close the loading dialog

    final launched = await launchUrl(
      Uri.parse(init.authorizationUrl),
      mode: LaunchMode.externalApplication,
    );
    if (!mounted) return;
    if (!launched) {
      _showMessage('Could not open the Paystack payment page.');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Complete your payment'),
        content: Text(
          'Finish paying ${formatNaira(amount)} on Paystack, then '
          'tap "I\'ve completed payment". Your wallet is credited '
          'only after Paystack confirms the payment to our server — '
          'this can take a few seconds.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Not yet'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text("I've completed payment"),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true) {
      // They may still complete it; the lifecycle refresh and manual
      // retry will pick the credit up when the webhook lands.
      _retryWallet();
      return;
    }

    showLoadingDialog(context, message: 'Confirming payment…');
    final result = await PaymentService.instance.watchFunding(
      init.reference,
    );
    if (!mounted) return;
    Navigator.of(context).pop(); // close the loading dialog
    _retryWallet();
    switch (result) {
      case FundingWatchResult.credited:
        _showMessage('Payment received — your wallet has been credited.');
      case FundingWatchResult.failed:
        _showMessage(
          'That payment did not complete, so your wallet was not credited.',
        );
      case FundingWatchResult.stillProcessing:
        _showMessage(
          'Still processing — if you paid, pull to refresh in a moment.',
        );
      case FundingWatchResult.notFound:
        _showMessage('We could not find that payment. Please contact support.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Wallet')),
      body: _walletFuture == null ? _demoBody(context) : _liveBody(context),
    );
  }

  /// Phase 3 demo content (unchanged behaviour in demo mode).
  Widget _demoBody(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        WalletCard(
          balance: MockData.walletBalance,
          onFundWallet: () => _fundWalletDemo(context),
        ),
        const SizedBox(height: 16),
        GradientButton(
          label: 'Fund Wallet',
          icon: Icons.add_card_rounded,
          onPressed: () => _fundWalletDemo(context),
        ),
        const SizedBox(height: 24),
        const SectionHeader(title: 'Wallet History'),
        const SizedBox(height: 4),
        // Ledger-style list: credits show +green, debits -dark.
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              children: [
                for (final tx in MockData.transactions)
                  TransactionTile(transaction: tx),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Center(
          child: Text(
            'Demo ledger — sign in with the live backend to see your wallet.',
            style: TextStyle(color: Colors.grey, fontSize: 11),
          ),
        ),
      ],
    );
  }

  /// Live content: real balance + real ledger, with states.
  Widget _liveBody(BuildContext context) {
    return FutureBuilder<WalletData>(
      future: _walletFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return EmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'Could not load your wallet',
            message: WalletService.friendlyError(
              snapshot.error ?? StateError('No wallet data'),
            ),
            actionLabel: 'Retry',
            onAction: _retryWallet,
          );
        }
        final data = snapshot.data!;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            WalletCard(
              balance: data.balance,
              onFundWallet: _startFunding,
            ),
            const SizedBox(height: 16),
            GradientButton(
              label: 'Fund Wallet',
              icon: Icons.add_card_rounded,
              onPressed: _startFunding,
            ),
            const SizedBox(height: 24),
            const SectionHeader(title: 'Wallet History'),
            const SizedBox(height: 4),
            if (data.ledgerEntries.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(
                    child: Text('No wallet activity yet.'),
                  ),
                ),
              )
            else
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    children: [
                      for (final tx in data.ledgerEntries)
                        TransactionTile(transaction: tx),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            const Center(
              child: Text(
                'Live ledger from the Zentra wallet engine.',
                style: TextStyle(color: Colors.grey, fontSize: 11),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Bottom sheet that collects the funding amount (Phase 6).
/// Pops with the chosen amount in naira, or null when dismissed.
/// Validation mirrors the server rules (₦100 minimum, ₦1,000,000
/// maximum) so obvious mistakes are caught before Paystack is called;
/// the Edge Function re-validates against the live setting anyway.
class _FundingAmountSheet extends StatefulWidget {
  const _FundingAmountSheet();

  @override
  State<_FundingAmountSheet> createState() => _FundingAmountSheetState();
}

class _FundingAmountSheetState extends State<_FundingAmountSheet> {
  static const _quickAmounts = [500.0, 1000.0, 2000.0, 5000.0];

  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _pickQuickAmount(double amount) {
    _controller.text = amount.toStringAsFixed(0);
    setState(() => _error = null);
  }

  void _continue() {
    final parsed = double.tryParse(
      _controller.text.trim().replaceAll(',', ''),
    );
    if (parsed == null || parsed <= 0) {
      setState(() => _error = 'Enter an amount, e.g. 1000.');
      return;
    }
    if (parsed < 100) {
      setState(() => _error = 'Minimum funding amount is ₦100.');
      return;
    }
    if (parsed > 1000000) {
      setState(() => _error = 'You can fund at most ₦1,000,000 at a time.');
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Lift the sheet above the on-screen keyboard.
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Fund wallet',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Minimum ₦100 • You will complete payment securely '
              'with Paystack.',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                prefixText: '₦ ',
                labelText: 'Amount',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _continue(),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final amount in _quickAmounts)
                  ChoiceChip(
                    label: Text(formatNaira(amount).split('.').first),
                    selected: false,
                    onSelected: (_) => _pickQuickAmount(amount),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            GradientButton(
              label: 'Continue to Paystack',
              icon: Icons.lock_rounded,
              onPressed: _continue,
            ),
          ],
        ),
      ),
    );
  }
}
