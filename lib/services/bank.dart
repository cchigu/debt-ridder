import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:plaid_flutter/plaid_flutter.dart';

/// Linking banks through Plaid. The app never sees a bank password or a
/// Plaid access token: Plaid Link handles sign-in, and the server
/// (functions/src/index.ts) keeps the tokens.
abstract class BankService {
  /// Prepares Plaid Link. Call [LinkSession.open] to show it.
  /// With [itemId]: update mode, to fix a login or add new accounts.
  Future<LinkSession> prepare({String? itemId, bool newAccounts = false});

  /// Asks the server to pull fresh data, for one connection or all.
  Future<void> refresh({String? itemId});

  /// Disconnects a bank and deletes its accounts and activity here.
  Future<void> remove(String itemId);
}

/// What happened in Plaid Link.
sealed class LinkOutcome {
  const LinkOutcome();
}

class LinkLinked extends LinkOutcome {
  const LinkLinked(this.institutionName);
  final String institutionName;
}

class LinkCancelled extends LinkOutcome {
  const LinkCancelled();
}

class LinkFailed extends LinkOutcome {
  const LinkFailed(this.message);
  final String message;
}

abstract class LinkSession {
  /// "sandbox" or "production".
  String get environment;

  /// Bank logins linked so far in this environment. On Plaid's free plan the
  /// limit is 10 in production, and removing one doesn't free its slot.
  int get loginsUsed;

  Future<LinkOutcome> open();
}

class PlaidBankService implements BankService {
  PlaidBankService([FirebaseFunctions? functions]) : _fn = functions ?? FirebaseFunctions.instance;

  final FirebaseFunctions _fn;

  Future<Map<String, Object?>> _call(String name, [Map<String, Object?>? data]) async {
    final res = await _fn
        .httpsCallable(name, options: HttpsCallableOptions(timeout: const Duration(minutes: 5)))
        .call<Object?>(data);
    return Map<String, Object?>.from((res.data as Map?) ?? const {});
  }

  @override
  Future<LinkSession> prepare({String? itemId, bool newAccounts = false}) async {
    final res = await _call('createLinkToken', {'itemId': ?itemId, 'newAccounts': newAccounts});
    return _PlaidLinkSession(
      this,
      token: res['linkToken'] as String,
      environment: (res['environment'] as String?) ?? 'sandbox',
      loginsUsed: (res['loginsUsed'] as num?)?.toInt() ?? 0,
      itemId: itemId,
    );
  }

  @override
  Future<void> refresh({String? itemId}) => _call('refreshItems', {'itemId': ?itemId});

  @override
  Future<void> remove(String itemId) => _call('removeItem', {'itemId': itemId});
}

class _PlaidLinkSession implements LinkSession {
  _PlaidLinkSession(
    this._service, {
    required this.token,
    required this.environment,
    required this.loginsUsed,
    this.itemId,
  });

  final PlaidBankService _service;
  final String token;
  final String? itemId;
  @override
  final String environment;
  @override
  final int loginsUsed;

  @override
  Future<LinkOutcome> open() async {
    final done = Completer<Object>();
    final subs = [
      PlaidLink.onSuccess.listen((s) {
        if (!done.isCompleted) done.complete(s);
      }),
      PlaidLink.onExit.listen((e) {
        if (!done.isCompleted) done.complete(e);
      }),
    ];
    try {
      await PlaidLink.create(configuration: LinkTokenConfiguration(token: token));
      await PlaidLink.open();
      final result = await done.future;
      if (result is LinkExit) {
        final err = result.error;
        if (err == null) return const LinkCancelled();
        return LinkFailed(err.displayMessage ?? err.message);
      }
      final success = result as LinkSuccess;
      final name = success.metadata.institution?.name ?? 'your bank';
      if (itemId != null) {
        // Update mode reuses the same connection: just pull fresh data.
        await _service.refresh(itemId: itemId);
      } else {
        await _service._call('exchangePublicToken', {'publicToken': success.publicToken});
      }
      return LinkLinked(name);
    } on FirebaseFunctionsException catch (e) {
      return LinkFailed(e.message ?? e.code);
    } catch (e) {
      return LinkFailed('$e');
    } finally {
      for (final s in subs) {
        await s.cancel();
      }
    }
  }
}
