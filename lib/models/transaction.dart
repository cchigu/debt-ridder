/// One purchase, payment or deposit from a linked account. Written by the
/// server from Plaid; the app only reads these (categories come in
/// Milestone 3).
class Txn {
  const Txn({
    required this.id,
    required this.accountId,
    required this.amountCents,
    required this.date,
    required this.name,
    this.itemId,
    this.merchantName,
    this.logoUrl,
    this.pending = false,
    this.pendingTransactionId,
    this.pfcPrimary,
    this.pfcDetailed,
    this.paymentChannel,
  });

  final String id;
  final String accountId;
  final String? itemId;

  /// Plaid's sign: positive is money leaving the account (a purchase, a fee),
  /// negative is money coming in (a paycheck, a refund, a card payment
  /// received).
  final int amountCents;
  final DateTime date;

  /// The raw description from the bank, e.g. "SQ *BLUE BOTTLE 0423".
  final String name;

  /// Cleaned-up merchant, e.g. "Blue Bottle Coffee", when Plaid knows it.
  final String? merchantName;
  final String? logoUrl;
  final bool pending;

  /// On a posted transaction: the id it had while pending. Edits made while
  /// it was pending carry over through this.
  final String? pendingTransactionId;

  /// Plaid's category, e.g. FOOD_AND_DRINK / FOOD_AND_DRINK_COFFEE.
  final String? pfcPrimary;
  final String? pfcDetailed;
  final String? paymentChannel;

  bool get isOutflow => amountCents > 0;
  String get title => (merchantName?.isNotEmpty ?? false) ? merchantName! : name;

  /// "FOOD_AND_DRINK" → "Food and drink".
  String? get categoryLabel => pfcPrimary == null ? null : prettyCategory(pfcPrimary!);

  factory Txn.fromMap(String id, Map<String, Object?> m) => Txn(
    id: id,
    accountId: (m['accountId'] as String?) ?? '',
    itemId: m['itemId'] as String?,
    amountCents: (m['amountCents'] as num?)?.toInt() ?? 0,
    date: parseDay(m['date'] as String?) ?? DateTime(1970),
    name: (m['name'] as String?) ?? '',
    merchantName: m['merchantName'] as String?,
    logoUrl: m['logoUrl'] as String?,
    pending: (m['pending'] as bool?) ?? false,
    pendingTransactionId: m['pendingTransactionId'] as String?,
    pfcPrimary: m['pfcPrimary'] as String?,
    pfcDetailed: m['pfcDetailed'] as String?,
    paymentChannel: m['paymentChannel'] as String?,
  );

  Map<String, Object?> toMap() => {
    'accountId': accountId,
    'itemId': itemId,
    'amountCents': amountCents,
    'date': dayKey(date),
    'name': name,
    'merchantName': merchantName,
    'logoUrl': logoUrl,
    'pending': pending,
    'pendingTransactionId': pendingTransactionId,
    'pfcPrimary': pfcPrimary,
    'pfcDetailed': pfcDetailed,
    'paymentChannel': paymentChannel,
  };
}

/// "2026-12-18" → that local date.
DateTime? parseDay(String? s) {
  if (s == null || s.length < 10) return null;
  final y = int.tryParse(s.substring(0, 4)), m = int.tryParse(s.substring(5, 7)), d = int.tryParse(s.substring(8, 10));
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "FOOD_AND_DRINK" → "Food and drink"; "GENERAL_MERCHANDISE" → "General merchandise".
String prettyCategory(String code) {
  final words = code.toLowerCase().split('_').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return code;
  final first = words.first;
  words[0] = first[0].toUpperCase() + first.substring(1);
  return words.join(' ');
}
