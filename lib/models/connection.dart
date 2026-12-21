/// One bank login linked through Plaid (Plaid calls it an Item). Its secret
/// access token stays on the server; this is just what the app shows.
class Connection {
  const Connection({
    required this.id,
    required this.institutionName,
    this.status = ConnectionStatus.ok,
    this.errorCode,
    this.errorMessage,
    this.lastSyncedAt,
    this.newAccountsAvailable = false,
    this.transactionsStatus,
    this.environment,
    this.accountIds = const [],
  });

  /// Plaid's item_id.
  final String id;
  final String institutionName;
  final ConnectionStatus status;
  final String? errorCode;
  final String? errorMessage;
  final DateTime? lastSyncedAt;

  /// The person opened a new account at this bank; update mode can add it.
  final bool newAccountsAvailable;

  /// Plaid's progress pulling history: NOT_READY, INITIAL_UPDATE_COMPLETE
  /// (last 30 days), HISTORICAL_UPDATE_COMPLETE (everything).
  final String? transactionsStatus;

  /// "sandbox" (test banks) or "production".
  final String? environment;
  final List<String> accountIds;

  bool get isSandbox => environment == 'sandbox';
  bool get needsAttention => status != ConnectionStatus.ok || newAccountsAvailable;
  bool get historyLoading => transactionsStatus == null || transactionsStatus == 'NOT_READY';

  factory Connection.fromMap(String id, Map<String, Object?> m) => Connection(
    id: id,
    institutionName: (m['institutionName'] as String?) ?? 'Bank',
    status: ConnectionStatus.fromName(m['status'] as String?),
    errorCode: m['errorCode'] as String?,
    errorMessage: m['errorMessage'] as String?,
    lastSyncedAt: (m['lastSyncedAt'] as num?) == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch((m['lastSyncedAt'] as num).toInt()),
    newAccountsAvailable: (m['newAccountsAvailable'] as bool?) ?? false,
    transactionsStatus: m['transactionsStatus'] as String?,
    environment: m['environment'] as String?,
    accountIds: [for (final a in (m['accountIds'] as List?) ?? const []) a as String],
  );
}

enum ConnectionStatus {
  ok('Connected'),
  loginRequired('Sign-in needed'),
  expiring('Access expiring soon'),
  revoked('Access removed'),
  error('Sync problem');

  const ConnectionStatus(this.label);
  final String label;

  static ConnectionStatus fromName(String? s) => switch (s) {
    'login_required' => loginRequired,
    'expiring' => expiring,
    'revoked' => revoked,
    'error' => error,
    _ => ok,
  };

  /// Fixed by signing in again through Plaid (update mode).
  bool get fixedBySignIn => this == loginRequired || this == expiring || this == revoked;
}
