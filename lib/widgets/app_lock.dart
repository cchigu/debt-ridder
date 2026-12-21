import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';

import '../data/settings.dart';

/// The phone's fingerprint (or face, PIN, pattern) check.
abstract class Authenticator {
  /// The phone has a screen lock or fingerprint set up.
  Future<bool> available();

  /// Shows the phone's prompt. True when the person passed.
  Future<bool> authenticate(String reason);
}

class DeviceAuthenticator implements Authenticator {
  final _auth = LocalAuthentication();

  @override
  Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } catch (_) {
      return false;
    }
  }
}

/// How long the app can be away (sharing a file, Plaid sign-in, the bank's
/// app) before it locks again.
const lockAfter = Duration(minutes: 1);

/// Covers the app until the person unlocks it, when the lock is on: at
/// start, and on coming back after [lockAfter]. While the app is in the
/// background its content is hidden, so the recent-apps view shows no
/// numbers.
class AppLock extends StatefulWidget {
  const AppLock({super.key, required this.settings, required this.authenticator, required this.child, this.clock});

  final Settings settings;
  final Authenticator authenticator;
  final Widget child;
  final DateTime Function()? clock;

  /// The authenticator, for the Settings switch; null outside an [AppLock].
  static Authenticator? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LockScope>()?.authenticator;

  @override
  State<AppLock> createState() => _AppLockState();
}

class _AppLockState extends State<AppLock> with WidgetsBindingObserver {
  late bool _locked = widget.settings.appLock;
  bool _covered = false;
  bool _busy = false;
  DateTime? _leftAt;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.settings.addListener(_settingsChanged);
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.settings.removeListener(_settingsChanged);
    super.dispose();
  }

  void _settingsChanged() {
    if (!widget.settings.appLock && (_locked || _covered)) {
      setState(() => _locked = _covered = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.settings.appLock || _busy) return;
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        if (state != AppLifecycleState.inactive) _leftAt ??= _now();
        if (!_covered) setState(() => _covered = true);
      case AppLifecycleState.resumed:
        final left = _leftAt;
        _leftAt = null;
        final relock = left != null && _now().difference(left) >= lockAfter;
        setState(() {
          _covered = false;
          if (relock) _locked = true;
        });
        if (_locked) _unlock();
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _unlock() async {
    if (_busy || !mounted) return;
    _busy = true;
    final ok = await widget.authenticator.authenticate('Unlock Debt Ridder');
    _busy = false;
    if (ok && mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) => _LockScope(
    authenticator: widget.authenticator,
    child: Stack(
      children: [
        widget.child,
        if (_locked || _covered)
          Positioned.fill(
            child: _Cover(locked: _locked, onUnlock: _unlock),
          ),
      ],
    ),
  );
}

class _LockScope extends InheritedWidget {
  const _LockScope({required this.authenticator, required super.child});

  final Authenticator authenticator;

  @override
  bool updateShouldNotify(_LockScope old) => old.authenticator != authenticator;
}

class _Cover extends StatelessWidget {
  const _Cover({required this.locked, required this.onUnlock});

  final bool locked;
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      key: const Key('lockCover'),
      color: scheme.surface,
      child: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 56, color: scheme.primary),
              const SizedBox(height: 16),
              Text('Debt Ridder is locked', style: theme.textTheme.titleLarge),
              if (locked) ...[
                const SizedBox(height: 24),
                FilledButton.icon(
                  key: const Key('unlock'),
                  onPressed: onUnlock,
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('Unlock'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
