// mock_data.dart
// =====================================================================
// DESIGN-PHASE MOCK DATA — NOT REAL.
// Everything in this file is placeholder content used ONLY so the
// Phase 3 UI can be reviewed. There is no backend yet:
//  - the "wallet balance" below is a display value, not real money;
//  - the "transactions" never happened;
//  - purchases in the app are demos and deliver nothing.
// Phase 4 replaces the user + wallet with Supabase, Phase 5 replaces
// transactions with the real ledger, Phase 7 replaces plans with
// live VTU provider data. When that happens, this file gets deleted.
// =====================================================================
import '../models/app_notification.dart';
import '../models/app_transaction.dart';
import '../models/data_plan.dart';

class MockData {
  // --- Demo user (Profile screen) ---
  static const String userName = 'Aver';
  static const String userEmail = 'aver@example.com';
  static const String userPhone = '0803 000 0000';

  // --- Demo wallet (display only — NOT a real balance) ---
  static const double walletBalance = 12500.00;

  // --- Demo transactions (mirror the brand mockup) ---
  static final List<AppTransaction> transactions = [
    AppTransaction(
      id: 'ZTR-20261124-001',
      type: TransactionType.data,
      title: 'Data Purchase',
      subtitle: 'MTN 1.5GB',
      amount: -1500,
      dateTime: DateTime.now().subtract(const Duration(minutes: 2)),
      status: TransactionStatus.successful,
    ),
    AppTransaction(
      id: 'ZTR-20261124-002',
      type: TransactionType.airtime,
      title: 'Airtime Purchase',
      subtitle: 'Airtel ₦500',
      amount: -500,
      dateTime: DateTime.now().subtract(const Duration(minutes: 5)),
      status: TransactionStatus.successful,
    ),
    AppTransaction(
      id: 'ZTR-20261123-014',
      type: TransactionType.walletFunding,
      title: 'Wallet Funding',
      subtitle: 'Bank Transfer',
      amount: 10000,
      dateTime: DateTime.now().subtract(const Duration(days: 1)),
      status: TransactionStatus.successful,
    ),
    AppTransaction(
      id: 'ZTR-20261123-009',
      type: TransactionType.data,
      title: 'Data Purchase',
      subtitle: 'Glo 3GB',
      amount: -2900,
      dateTime: DateTime.now().subtract(const Duration(days: 1, hours: 3)),
      status: TransactionStatus.pending,
    ),
    AppTransaction(
      id: 'ZTR-20261122-031',
      type: TransactionType.airtime,
      title: 'Airtime Purchase',
      subtitle: '9mobile ₦200',
      amount: -200,
      dateTime: DateTime.now().subtract(const Duration(days: 2)),
      status: TransactionStatus.failed,
    ),
    AppTransaction(
      id: 'ZTR-20261121-018',
      type: TransactionType.data,
      title: 'Data Purchase',
      subtitle: 'Airtel 5GB',
      amount: -4500,
      dateTime: DateTime.now().subtract(const Duration(days: 3)),
      status: TransactionStatus.successful,
    ),
  ];

  // --- Demo data plans, grouped by network name ---
  static const Map<String, List<DataPlan>> dataPlansByNetwork = {
    'MTN': [
      DataPlan(
        id: 'mtn-1',
        network: 'MTN',
        name: '1GB',
        planType: 'Corporate Gifting',
        price: 1000,
        validity: '30 days',
      ),
      DataPlan(
        id: 'mtn-2',
        network: 'MTN',
        name: '1.5GB',
        planType: 'Corporate Gifting',
        price: 1500,
        validity: '30 days',
      ),
      DataPlan(
        id: 'mtn-3',
        network: 'MTN',
        name: '3GB',
        planType: 'SME',
        price: 2900,
        validity: '30 days',
      ),
      DataPlan(
        id: 'mtn-4',
        network: 'MTN',
        name: '5GB',
        planType: 'SME',
        price: 4700,
        validity: '30 days',
      ),
    ],
    'Airtel': [
      DataPlan(
        id: 'air-1',
        network: 'Airtel',
        name: '1GB',
        planType: 'Corporate Gifting',
        price: 1100,
        validity: '30 days',
      ),
      DataPlan(
        id: 'air-2',
        network: 'Airtel',
        name: '2GB',
        planType: 'Corporate Gifting',
        price: 2100,
        validity: '30 days',
      ),
      DataPlan(
        id: 'air-3',
        network: 'Airtel',
        name: '5GB',
        planType: 'Direct',
        price: 4500,
        validity: '30 days',
      ),
    ],
    'Glo': [
      DataPlan(
        id: 'glo-1',
        network: 'Glo',
        name: '1.5GB',
        planType: 'Corporate Gifting',
        price: 1400,
        validity: '30 days',
      ),
      DataPlan(
        id: 'glo-2',
        network: 'Glo',
        name: '3GB',
        planType: 'Corporate Gifting',
        price: 2900,
        validity: '30 days',
      ),
      DataPlan(
        id: 'glo-3',
        network: 'Glo',
        name: '10GB',
        planType: 'Direct',
        price: 8800,
        validity: '30 days',
      ),
    ],
    '9mobile': [
      DataPlan(
        id: '9mo-1',
        network: '9mobile',
        name: '1GB',
        planType: 'Direct',
        price: 1200,
        validity: '30 days',
      ),
      DataPlan(
        id: '9mo-2',
        network: '9mobile',
        name: '2.5GB',
        planType: 'Direct',
        price: 2900,
        validity: '30 days',
      ),
      DataPlan(
        id: '9mo-3',
        network: '9mobile',
        name: '5GB',
        planType: 'Direct',
        price: 5500,
        validity: '30 days',
      ),
    ],
  };

  // --- Demo notifications ---
  static final List<AppNotification> notifications = [
    AppNotification(
      id: 'n1',
      title: 'Data purchase successful',
      body: 'You bought 1.5GB Data (MTN) for ₦1,500.',
      dateTime: DateTime.now().subtract(const Duration(minutes: 2)),
      kind: NotificationKind.transaction,
    ),
    AppNotification(
      id: 'n2',
      title: 'Wallet funded',
      body: '₦10,000 was added to your Zentra wallet.',
      dateTime: DateTime.now().subtract(const Duration(days: 1)),
      kind: NotificationKind.transaction,
      isRead: true,
    ),
    AppNotification(
      id: 'n3',
      title: 'Stay connected for less',
      body: 'Weekend data deals are live in the app. Check the Data tab.',
      dateTime: DateTime.now().subtract(const Duration(days: 2)),
      kind: NotificationKind.promo,
      isRead: true,
    ),
  ];

  // --- Support FAQs ---
  static const List<Map<String, String>> faqs = [
    {
      'q': 'How do I fund my wallet?',
      'a': 'Tap Fund Wallet on the Home or Wallet screen and pay by '
          'transfer or card. Your wallet is credited only after the '
          'payment is verified on our server.',
    },
    {
      'q': 'My purchase failed but I was debited. What happens?',
      'a': 'Failed purchases are automatically reversed to your wallet. '
          'If a reversal is delayed, contact Support with your '
          'transaction reference (ZTR-...).',
    },
    {
      'q': 'How long does data delivery take?',
      'a': 'Most airtime and data purchases arrive within a few seconds. '
          'During network congestion it can take a few minutes.',
    },
    {
      'q': 'Can I buy for another number?',
      'a': 'Yes. Enter the beneficiary phone number on the purchase '
          'screen — it does not have to be your own number.',
    },
  ];
}
