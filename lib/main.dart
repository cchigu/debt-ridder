import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'data/finance_data.dart';
import 'data/firestore_repository.dart';
import 'data/settings.dart';
import 'firebase_options.dart';
import 'screens/shell.dart';
import 'screens/sign_in_screen.dart';
import 'services/auth.dart';
import 'services/bank.dart';
import 'services/home_widget.dart';
import 'services/notifications.dart';
import 'services/reminders.dart';
import 'services/share_receiver.dart';
import 'theme.dart';
import 'widgets/app_lock.dart';
import 'widgets/common.dart';

/// One for the app, so taps on its notifications are heard from the start.
final _reminders = LocalReminders();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(_reminders.start().catchError((Object _) {}));
  unawaited(ShareReceiver.start().catchError((Object _) {}));
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final settings = await Settings.load();
  runApp(DebtRidderApp(auth: Auth(), settings: settings, authenticator: DeviceAuthenticator()));
}

/// Lets notifications that arrive while the app is open show as a bar.
final messengerKey = GlobalKey<ScaffoldMessengerState>();

class DebtRidderApp extends StatelessWidget {
  const DebtRidderApp({super.key, required this.auth, required this.settings, required this.authenticator});

  final Auth auth;
  final Settings settings;
  final Authenticator authenticator;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => MaterialApp(
        title: 'Debt Ridder',
        scaffoldMessengerKey: messengerKey,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: settings.themeMode,
        builder: (context, child) => AppLock(settings: settings, authenticator: authenticator, child: child!),
        home: StreamBuilder<User?>(
          stream: auth.userChanges,
          initialData: auth.user,
          builder: (context, snap) {
            final user = snap.data;
            if (user == null) return SignInScreen(auth: auth);
            return _SignedIn(key: ValueKey(user.uid), uid: user.uid, auth: auth, settings: settings);
          },
        ),
      ),
    );
  }
}

/// Everything behind sign-in, tied to one account. A different account gets
/// a fresh one (the key is the uid).
class _SignedIn extends StatefulWidget {
  const _SignedIn({super.key, required this.uid, required this.auth, required this.settings});

  final String uid;
  final Auth auth;
  final Settings settings;

  @override
  State<_SignedIn> createState() => _SignedInState();
}

class _SignedInState extends State<_SignedIn> {
  late final FinanceData _data;

  @override
  void initState() {
    super.initState();
    final repo = FirestoreRepository(widget.uid);
    _data = FinanceData(
      repo,
      bank: PlaidBankService(),
      notifications: PushNotifications(messengerKey),
      reminders: _reminders,
      recordNetWorth: true,
      homeWidget: HomeScreenWidget(),
    );
    // First sign-in: start with the default categories.
    unawaited(
      repo.ensureDefaultCategories().catchError((Object _) {
        // Offline on first launch; tried again next time.
      }),
    );
  }

  @override
  void dispose() {
    _data.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    data: _data,
    child: Shell(auth: widget.auth, settings: widget.settings),
  );
}
