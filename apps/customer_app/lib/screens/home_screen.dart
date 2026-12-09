// home_screen.dart
// The main dashboard, following the brand mockup: header with bell,
// gradient wallet card, services grid, promo banner, and the first
// few recent transactions.
//
// Phase 5: when the app is connected to Supabase AND a user is signed
// in, the wallet card and recent transactions show REAL data from
// WalletService (with loading and error states). In demo mode they
// keep showing mock_data.dart, exactly as in Phase 3.
import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../services/notification_service.dart';
import '../services/wallet_service.dart';
import '../theme/app_colors.dart';
import '../widgets/app_dialogs.dart';
import '../widgets/promo_banner.dart';
import '../widgets/section_header.dart';
import '../widgets/service_tile.dart';
import '../widgets/transaction_tile.dart';
import '../widgets/wallet_card.dart';
import '../widgets/zentra_logo.dart';
import 'airtime_screen.dart';
import 'data_screen.dart';
import 'notifications_screen.dart';
import 'wallet_screen.dart';

class HomeScreen extends StatefulWidget {
  /// Called when the user taps "See All" on Recent Transactions —
  /// the main shell switches to the History tab.
  final VoidCallback onSeeAllTransactions;

  const HomeScreen({super.key, required this.onSeeAllTransactions});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// Non-null only in live mode (configured + signed in).
  Future<WalletData>? _walletFuture;

  /// Unread notification count for the bell badge (live mode only).
  Future<int>? _unreadFuture;

  @override
  void initState() {
    super.initState();
    if (WalletService.instance.canUseLiveData) {
      _walletFuture = WalletService.instance.fetchWalletData();
      _unreadFuture = NotificationService.instance.unreadCount();
    }
  }

  Future<void> _openNotifications() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const NotificationsScreen()),
    );
    // Refresh the badge when coming back (items may have been read).
    if (mounted && NotificationService.instance.canUseLiveData) {
      setState(() {
        _unreadFuture = NotificationService.instance.unreadCount();
      });
    }
  }

  /// The header bell, with an unread-count badge in live mode.
  Widget _bellButton() {
    final future = _unreadFuture;
    if (future == null) {
      return IconButton(
        icon: const Icon(Icons.notifications_outlined),
        onPressed: _openNotifications,
      );
    }
    return FutureBuilder<int>(
      future: future,
      builder: (context, snapshot) {
        final count = snapshot.data ?? 0;
        return IconButton(
          icon: Badge(
            isLabelVisible: count > 0,
            label: Text('$count'),
            child: const Icon(Icons.notifications_outlined),
          ),
          onPressed: _openNotifications,
        );
      },
    );
  }

  void _retryWallet() {
    setState(() {
      _walletFuture = WalletService.instance.fetchWalletData();
    });
  }

  void _comingSoon(BuildContext context, String service, String note) {
    showComingSoonDialog(context, service: service, phaseNote: note);
  }

  void _fundWallet(BuildContext context) {
    showComingSoonDialog(
      context,
      service: 'Wallet funding',
      phaseNote: 'Real wallet funding arrives with Paystack in '
          'Phase 6. Wallets are only credited after a payment is '
          'verified on the server — never from this app.',
    );
  }

  /// The wallet card area: live balance, a loading card, an error
  /// card with retry — or the demo card when not in live mode.
  Widget _walletCardArea(BuildContext context) {
    final future = _walletFuture;
    if (future == null) {
      return WalletCard(
        balance: MockData.walletBalance,
        onFundWallet: () => _fundWallet(context),
      );
    }
    return FutureBuilder<WalletData>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Row(
                children: [
                  CircularProgressIndicator(),
                  SizedBox(width: 16),
                  Text('Loading your wallet…'),
                ],
              ),
            ),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_rounded,
                      color: AppColors.error),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text('Could not load your wallet.'),
                  ),
                  TextButton(
                    onPressed: _retryWallet,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        }
        return WalletCard(
          balance: snapshot.data!.balance,
          onFundWallet: () => _fundWallet(context),
        );
      },
    );
  }

  /// The recent transactions area: live transactions in live mode,
  /// demo transactions otherwise.
  List<Widget> _recentTransactionsArea(BuildContext context) {
    final future = _walletFuture;
    if (future == null) {
      final recent = MockData.transactions.take(3).toList();
      return [
        SectionHeader(
          title: 'Recent Transactions',
          actionLabel: 'See All',
          onAction: widget.onSeeAllTransactions,
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              children: [
                for (final tx in recent) TransactionTile(transaction: tx),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Center(
          child: Text(
            'Demo data — sign in with the live backend to see your wallet.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 11),
          ),
        ),
      ];
    }
    return [
      SectionHeader(
        title: 'Recent Transactions',
        actionLabel: 'See All',
        onAction: widget.onSeeAllTransactions,
      ),
      FutureBuilder<WalletData>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: Text('Could not load recent transactions.'),
              ),
            );
          }
          final recent = snapshot.data!.transactions.take(3).toList();
          if (recent.isEmpty) {
            return const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Center(
                  child: Text('No transactions yet — fund your wallet '
                      'to get started.'),
                ),
              ),
            );
          }
          return Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  for (final tx in recent)
                    TransactionTile(transaction: tx),
                ],
              ),
            ),
          );
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Header: mini logo + name, notifications bell.
            Row(
              children: [
                const ZentraLogo(size: 38),
                const SizedBox(width: 10),
                const Text(
                  'Zentra',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const Spacer(),
                _bellButton(),
              ],
            ),
            const SizedBox(height: 16),
            _walletCardArea(context),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Services'),
            const SizedBox(height: 8),
            // 8 service shortcuts, 4 per row.
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 14,
              children: [
                ServiceTile(
                  icon: Icons.phone_iphone_rounded,
                  label: 'Airtime',
                  color: ServiceColors.airtime,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AirtimeScreen()),
                  ),
                ),
                ServiceTile(
                  icon: Icons.wifi_rounded,
                  label: 'Data',
                  color: ServiceColors.data,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const DataScreen()),
                  ),
                ),
                ServiceTile(
                  icon: Icons.bolt_rounded,
                  label: 'Electricity',
                  color: ServiceColors.electricity,
                  onTap: () => _comingSoon(
                    context,
                    'Electricity bills',
                    'Electricity payments are a later-phase service '
                        '(Phase 7 extension). The tile is here so the '
                        'layout is ready.',
                  ),
                ),
                ServiceTile(
                  icon: Icons.tv_rounded,
                  label: 'Cable TV',
                  color: ServiceColors.cableTv,
                  onTap: () => _comingSoon(
                    context,
                    'Cable TV',
                    'Cable TV subscriptions are a later-phase service. '
                        'The tile is here so the layout is ready.',
                  ),
                ),
                ServiceTile(
                  icon: Icons.school_rounded,
                  label: 'Exam PIN',
                  color: ServiceColors.examPin,
                  onTap: () => _comingSoon(
                    context,
                    'Exam PINs',
                    'Exam / education PINs are a later-phase service. '
                        'The tile is here so the layout is ready.',
                  ),
                ),
                ServiceTile(
                  icon: Icons.account_balance_wallet_rounded,
                  label: 'Wallet',
                  color: ServiceColors.wallet,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const WalletScreen()),
                  ),
                ),
                ServiceTile(
                  icon: Icons.card_giftcard_rounded,
                  label: 'Rewards',
                  color: ServiceColors.rewards,
                  onTap: () => _comingSoon(
                    context,
                    'Rewards & referrals',
                    'Referral rewards arrive in Phase 9, together with '
                        'notifications.',
                  ),
                ),
                ServiceTile(
                  icon: Icons.grid_view_rounded,
                  label: 'More',
                  color: ServiceColors.more,
                  onTap: () => _comingSoon(
                    context,
                    'More services',
                    'International airtime and more services are '
                        'planned after launch.',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const PromoBanner(),
            const SizedBox(height: 20),
            ..._recentTransactionsArea(context),
          ],
        ),
      ),
    );
  }
}
