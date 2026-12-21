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

  /// Removes every test (Sandbox) bank and the data built from it. Returns
  /// how many test banks went.
  Future<int> clearTestData();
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

/// The bank is already linked, so nothing was saved and no slot was used.
/// [linkAnyway] uses a slot for it (a different login at the same bank).
class LinkDuplicate extends LinkOutcome {
  const LinkDuplicate(this.institutionName, this.linkAnyway);
  final String institutionName;
  final Future<LinkOutcome> Function() linkAnyway;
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

  @override
  Future<int> clearTestData() async => ((await _call('clearTestData'))['connections'] as num?)?.toInt() ?? 0;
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
        return LinkLinked(name);
      }
      return await _exchange(success, name, allowDuplicate: false);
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

  /// Saves the new connection. The server refuses a bank that's already
  /// linked (before it uses a slot) unless [allowDuplicate].
  Future<LinkOutcome> _exchange(LinkSuccess success, String name, {required bool allowDuplicate}) async {
    try {
      await _service._call('exchangePublicToken', {
        'publicToken': success.publicToken,
        'institutionId': ?success.metadata.institution?.id,
        'allowDuplicate': allowDuplicate,
      });
      return LinkLinked(name);
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'already-exists' && !allowDuplicate) {
        return LinkDuplicate(name, () => _exchange(success, name, allowDuplicate: true));
      }
      return LinkFailed(e.message ?? e.code);
    } catch (e) {
      return LinkFailed('$e');
    }
  }
}
