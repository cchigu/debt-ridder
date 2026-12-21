import 'package:flutter/material.dart';

import '../data/settings.dart';
import '../services/auth.dart';
import '../version.dart';
import '../widgets/app_lock.dart';
import '../widgets/common.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.auth, required this.settings});

  final Auth auth;
  final Settings settings;

  Future<void> _signOut(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Your data stays in your account. Sign back in to see it again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (yes == true) await auth.signOut();
  }

  Future<void> _setLock(BuildContext context, bool on) async {
    if (!on) return settings.setAppLock(false);
    final messenger = ScaffoldMessenger.of(context);
    final lock = AppLock.of(context);
    if (lock == null || !await lock.available()) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Set up a fingerprint or screen lock in the phone\'s Settings first.')),
      );
      return;
    }
    if (await lock.authenticate('Turn on the fingerprint lock')) await settings.setAppLock(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = auth.user;
    final photo = user?.photoURL;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const SectionHeader('Account'),
          ListTile(
            leading: CircleAvatar(
              backgroundImage: photo == null ? null : NetworkImage(photo),
              child: photo == null ? const Icon(Icons.person_outline) : null,
            ),
            title: Text(user?.displayName ?? 'Signed in'),
            subtitle: user?.email == null ? null : Text(user!.email!),
          ),
          ListenableBuilder(
            listenable: auth,
            builder: (context, _) => ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sign out'),
              enabled: !auth.busy,
              onTap: () => _signOut(context),
            ),
          ),
          const SectionHeader('Appearance'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: ListenableBuilder(
              listenable: settings,
              builder: (context, _) => SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(value: ThemeMode.system, label: Text('System'), icon: Icon(Icons.brightness_auto)),
                  ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_outlined)),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined)),
                ],
                selected: {settings.themeMode},
                onSelectionChanged: (s) => settings.setThemeMode(s.first),
              ),
            ),
          ),
          const SectionHeader('Security'),
          ListenableBuilder(
            listenable: settings,
            builder: (context, _) => SwitchListTile(
              key: const Key('appLock'),
              secondary: const Icon(Icons.fingerprint),
              title: const Text('Lock with fingerprint'),
              subtitle: const Text(
                'Asks for your fingerprint (or the phone\'s PIN) when you open the app, or come back to it after a minute',
              ),
              value: settings.appLock,
              onChanged: (on) => _setLock(context, on),
            ),
          ),
          const SectionHeader('About'),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Debt Ridder'),
            subtitle: Text('Version $appVersion'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Debt Ridder only reads your accounts; it never moves money. Its payoff plans are math on your '
              'balances and APRs, not financial advice.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
