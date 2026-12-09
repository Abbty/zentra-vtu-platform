// admin_shell.dart
// The dashboard frame: brand sidebar on the left, the selected page
// on the right, and the signed-in admin's identity + sign-out in the
// sidebar footer.
import 'package:material_ui/material_ui.dart';

import '../services/admin_service.dart';
import '../theme/app_colors.dart';
import 'activity_screen.dart';
import 'overview_screen.dart';
import 'plans_screen.dart';
import 'settings_screen.dart';
import 'transactions_screen.dart';
import 'users_screen.dart';

class AdminShell extends StatefulWidget {
  const AdminShell({super.key, required this.role});

  final String role;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _index = 0;

  static const _items = [
    (Icons.dashboard_outlined, 'Overview'),
    (Icons.people_outline, 'Users'),
    (Icons.receipt_long_outlined, 'Transactions'),
    (Icons.wifi_outlined, 'Data plans'),
    (Icons.history, 'Audit log'),
    (Icons.settings_outlined, 'Settings'),
  ];

  static const _pages = [
    OverviewScreen(),
    UsersScreen(),
    TransactionsScreen(),
    PlansScreen(),
    ActivityScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final email = AdminService.instance.currentUser?.email ?? '';
    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 232,
            color: AppColors.navy900,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                  child: Row(
                    children: [
                      Container(
                        height: 38,
                        width: 38,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          gradient: AppColors.brandGradient,
                          borderRadius:
                              BorderRadius.all(Radius.circular(11)),
                        ),
                        child: const Text(
                          'Z',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Zentra',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Admin dashboard',
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < _items.length; i++)
                  ListTile(
                    leading: Icon(
                      _items[i].$1,
                      color: _index == i ? Colors.white : Colors.white60,
                      size: 21,
                    ),
                    title: Text(
                      _items[i].$2,
                      style: TextStyle(
                        color: _index == i ? Colors.white : Colors.white70,
                        fontWeight:
                            _index == i ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                    selected: _index == i,
                    selectedTileColor: Colors.white.withValues(alpha: 0.08),
                    onTap: () => setState(() => _index = i),
                  ),
                const Spacer(),
                const Divider(color: Colors.white12, height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        email,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'Role: ${widget.role}',
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.logout,
                    color: Colors.white60,
                    size: 21,
                  ),
                  title: const Text(
                    'Sign out',
                    style: TextStyle(color: Colors.white70),
                  ),
                  onTap: () => AdminService.instance.signOut(),
                ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: AppColors.border),
                    ),
                  ),
                  child: Text(
                    _items[_index].$2,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Expanded(child: _pages[_index]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
