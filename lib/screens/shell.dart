import 'package:flutter/material.dart';

import '../data/settings.dart';
import '../services/app_requests.dart';
import '../services/auth.dart';
import '../widgets/common.dart';
import 'accounts_screen.dart';
import 'activity_screen.dart';
import 'credit_score_screen.dart';
import 'debt_plan_screen.dart';
import 'home_screen.dart';
import 'settings_screen.dart';
import 'spending_screen.dart';

/// The tabs at the bottom of the app.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.auth, required this.settings});

  final Auth auth;
  final Settings settings;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    appRequests.addListener(_onRequest);
    // One may have come in before sign-in finished.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onRequest());
  }

  @override
  void dispose() {
    appRequests.removeListener(_onRequest);
    super.dispose();
  }

  /// A tapped reminder or a shared screenshot: open the score entry.
  void _onRequest() {
    final r = appRequests.value;
    if (r == null || !mounted) return;
    appRequests.value = null;
    switch (r) {
      case AddScoreRequest(:final imagePath):
        Navigator.of(context).popUntil((route) => route.isFirst);
        openCreditScoreScreen(context, add: true, imagePath: imagePath);
    }
  }

  void _openSettings() {
    final data = AppScope.of(context);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AppScope(
          data: data,
          child: SettingsScreen(auth: widget.auth, settings: widget.settings),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          HomeScreen(onOpenPlan: () => setState(() => _tab = 2), onOpenSettings: _openSettings),
          const ActivityScreen(),
          const DebtPlanScreen(),
          const SpendingScreen(),
          const AccountsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Activity',
          ),
          NavigationDestination(
            icon: Icon(Icons.trending_down),
            selectedIcon: Icon(Icons.trending_down),
            label: 'Plan',
          ),
          NavigationDestination(
            icon: Icon(Icons.pie_chart_outline),
            selectedIcon: Icon(Icons.pie_chart),
            label: 'Spending',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'Accounts',
          ),
        ],
      ),
    );
  }
}
