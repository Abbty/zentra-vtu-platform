// profile_screen.dart
// Account page: the signed-in user's real profile header (name,
// email, phone read from Supabase via ProfileService; mock data
// only in true demo mode), settings shortcuts, a WORKING
// dark-mode switch (flips the app theme via themeModeNotifier),
// and logout back to the Welcome screen. Phase 4: logout now ends
// the real Supabase session when one exists. Phase 5: the
// Transaction PIN tile opens a real PIN setup dialog when the app
// is connected to Supabase (the PIN is stored hashed, server-side);
// in demo mode it explains that a live connection is needed.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../services/auth_service.dart';
import '../services/profile_service.dart';
import '../services/referral_service.dart';
import '../services/wallet_service.dart';
import '../utils/helpers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_dialogs.dart';
import 'notifications_screen.dart';
import 'welcome_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  void _logout(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You will return to the welcome screen.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              // End the real session first (no-op in demo mode),
              // then return to Welcome with a clean back stack.
              final navigator = Navigator.of(context);
              await AuthService.instance.signOut();
              navigator.pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const WelcomeScreen()),
                (route) => false,
              );
            },
            child: const Text('Log out'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _ProfileHeader(),
          const SizedBox(height: 16),
          const _ReferralCard(),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: const Text('Edit profile'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showComingSoonDialog(
                    context,
                    service: 'Profile editing',
                    phaseNote: 'Your details are saved securely in '
                        'Zentra — editing them here is coming in an '
                        'update.',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.pin_outlined),
                  title: const Text('Transaction PIN'),
                  subtitle: const Text('Protect purchases with a PIN'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    if (AuthService.instance.isConfigured) {
                      showPinSetupDialog(context);
                    } else {
                      showComingSoonDialog(
                        context,
                        service: 'Transaction PIN',
                        phaseNote: 'Setting a transaction PIN needs '
                            'the app connected to the live Zentra '
                            'backend. PINs are stored hashed in the '
                            'database, never in plain text.',
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: const Text('Notifications'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const NotificationsScreen(),
                    ),
                  ),
                ),
                const Divider(height: 1),
                // Dark mode switch — this one really works.
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: themeModeNotifier,
                  builder: (context, mode, _) {
                    final isDark = mode == ThemeMode.dark ||
                        (mode == ThemeMode.system &&
                            MediaQuery.platformBrightnessOf(context) ==
                                Brightness.dark);
                    return SwitchListTile(
                      secondary: const Icon(Icons.dark_mode_outlined),
                      title: const Text('Dark mode'),
                      value: isDark,
                      onChanged: (value) => themeModeNotifier.value =
                          value ? ThemeMode.dark : ThemeMode.light,
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red,
              side: const BorderSide(color: Colors.red),
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Log out'),
            onPressed: () => _logout(context),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              AuthService.instance.isConfigured
                  ? 'Zentra v1.0.0'
                  : 'Zentra v1.0.0 — demo mode',
              style: const TextStyle(color: Colors.grey, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }
}

/// Profile header: avatar initial + name, email, phone. In live
/// mode it shows the signed-in user's real details — first from the
/// auth session (instant, no network), then refined by the profiles
/// row. Mock data appears only in true demo mode.
class _ProfileHeader extends StatefulWidget {
  const _ProfileHeader();

  @override
  State<_ProfileHeader> createState() => _ProfileHeaderState();
}

class _ProfileHeaderState extends State<_ProfileHeader> {
  ProfileInfo? _info;

  bool get _live => ProfileService.instance.canUseLiveData;

  @override
  void initState() {
    super.initState();
    if (_live) {
      _info = ProfileService.instance.fromAuthUser();
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final info = await ProfileService.instance.fetchMyProfile();
      if (!mounted) return;
      setState(() => _info = info);
    } catch (_) {
      // Keep the auth-session values already on screen.
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = _live;
    final name = live ? (_info?.fullName ?? '') : MockData.userName;
    final email = live ? (_info?.email ?? '') : MockData.userEmail;
    final phone = live ? (_info?.phone ?? '') : MockData.userPhone;
    final displayName = name.isNotEmpty ? name : email;
    final initial =
        displayName.isNotEmpty ? displayName.trim()[0].toUpperCase() : '?';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 30,
              backgroundColor: Theme.of(context).colorScheme.primary,
              child: Text(
                initial,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayName,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (email.isNotEmpty)
                    Text(email, style: const TextStyle(color: Colors.grey)),
                  if (phone.isNotEmpty)
                    Text(phone, style: const TextStyle(color: Colors.grey)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Referral card (Phase 9): the user's own code with a copy button,
/// plus how many friends joined and how much they have earned.
/// Rewards land automatically when a referred friend makes their
/// first purchase. In demo mode it shows the explainer only.
class _ReferralCard extends StatefulWidget {
  const _ReferralCard();

  @override
  State<_ReferralCard> createState() => _ReferralCardState();
}

class _ReferralCardState extends State<_ReferralCard> {
  ReferralInfo? _info;
  bool _loading = ReferralService.instance.canUseLiveData;

  @override
  void initState() {
    super.initState();
    if (_loading) _load();
  }

  Future<void> _load() async {
    try {
      final info = await ReferralService.instance.fetchMyReferralInfo();
      if (!mounted) return;
      setState(() {
        _info = info;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.group_add_outlined, size: 20),
                SizedBox(width: 8),
                Text(
                  'Invite & earn',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Earn ₦100 when a friend signs up with your code and '
              'makes their first purchase.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 10),
                  Text('Loading your code…'),
                ],
              )
            else if (info == null)
              const Text(
                'Sign in with the live app to get your referral code.',
                style: TextStyle(color: Colors.grey),
              )
            else ...[
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade300),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      info.code,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Copy'),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(
                          text:
                              'Join me on Zentra — everything digital, '
                              'one place. Use my referral code '
                              '${info.code} when you sign up!',
                        ),
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Referral invite copied.'),
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Friends joined: ${info.friendsJoined} • '
                'Earned: ${formatNaira(info.totalEarned)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Opens the transaction PIN setup dialog (live mode only).
Future<void> showPinSetupDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _PinSetupDialog(),
  );
}

/// PIN setup: enter a 4-digit PIN, confirm it, save. The PIN goes to
/// the set_transaction_pin RPC, which stores only a bcrypt hash.
class _PinSetupDialog extends StatefulWidget {
  const _PinSetupDialog();

  @override
  State<_PinSetupDialog> createState() => _PinSetupDialogState();
}

class _PinSetupDialogState extends State<_PinSetupDialog> {
  final _pinController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _pinController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final pin = _pinController.text.trim();
    final confirm = _confirmController.text.trim();
    if (!RegExp(r'^[0-9]{4}$').hasMatch(pin)) {
      setState(() => _error = 'PIN must be exactly 4 digits.');
      return;
    }
    if (pin != confirm) {
      setState(() => _error = 'PINs do not match. Enter the same PIN twice.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await WalletService.instance.setTransactionPin(pin);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transaction PIN set successfully.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = WalletService.friendlyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Set transaction PIN'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'You will enter this 4-digit PIN to confirm purchases. '
            'It is stored hashed — never in plain text.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _pinController,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 4,
            decoration: const InputDecoration(
              labelText: 'New PIN',
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _confirmController,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 4,
            decoration: const InputDecoration(
              labelText: 'Confirm PIN',
              counterText: '',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save PIN'),
        ),
      ],
    );
  }
}
