import '../models/category.dart';
import '../models/rule.dart';
import '../models/transaction.dart';
import '../models/txn_edit.dart';

/// Where a transaction's category came from, strongest first.
enum CategorySource { manual, rule, automatic }

/// A transaction with its name and category worked out.
class CategorizedTxn {
  const CategorizedTxn({
    required this.txn,
    required this.title,
    required this.splits,
    required this.source,
    this.rule,
    this.edit,
  });

  final Txn txn;

  /// The name to show: a hand rename, else a rule's rename, else the
  /// merchant or bank description.
  final String title;

  /// Where the money went. One entry unless the person split it.
  final List<TxnSplit> splits;
  final CategorySource source;

  /// The rule that matched, if any (even when a hand edit beats it).
  final Rule? rule;
  final TxnEdit? edit;

  bool get isSplit => splits.length > 1;
  String get categoryId => splits.first.categoryId;
}

/// Puts transactions into the person's categories:
///  1. their own choice for that transaction (or its split),
///  2. else the first of their rules that matches,
///  3. else Plaid's category, mapped onto the built-in categories.
class Categorizer {
  Categorizer({required List<Category> categories, required List<Rule> rules, required this.edits})
    : _categories = {for (final c in categories) c.id: c},
      _rules = [...rules.where((r) => r.isValid)]..sort((a, b) => a.order.compareTo(b.order));

  final Map<String, Category> _categories;
  final List<Rule> _rules;

  /// The person's changes, by transaction id.
  final Map<String, TxnEdit> edits;
  final _cache = Expando<CategorizedTxn>();

  Category? category(String id) => _categories[id];

  /// A category that exists, else Uncategorized.
  String _known(String? id) => id != null && _categories.containsKey(id) ? id : uncategorizedId;

  /// The person's edit, including one made while the transaction was pending.
  TxnEdit? editFor(Txn t) => edits[t.id] ?? (t.pendingTransactionId == null ? null : edits[t.pendingTransactionId]);

  Rule? ruleFor(Txn t) {
    for (final r in _rules) {
      if (r.matches(t)) return r;
    }
    return null;
  }

  CategorizedTxn of(Txn t) => _cache[t] ??= _compute(t);

  CategorizedTxn _compute(Txn t) {
    final edit = editFor(t);
    final rule = ruleFor(t);
    final title = edit?.rename ?? rule?.renameTo ?? t.title;

    if (edit != null && edit.isSplit) {
      return CategorizedTxn(
        txn: t,
        title: title,
        splits: [for (final s in edit.splits) TxnSplit(_known(s.categoryId), s.amountCents)],
        source: CategorySource.manual,
        rule: rule,
        edit: edit,
      );
    }
    final (id, source) = edit?.categoryId != null
        ? (edit!.categoryId, CategorySource.manual)
        : rule?.categoryId != null
        ? (rule!.categoryId, CategorySource.rule)
        : (automaticCategory(t.pfcPrimary, t.pfcDetailed, outflow: t.isOutflow), CategorySource.automatic);
    return CategorizedTxn(
      txn: t,
      title: title,
      splits: [TxnSplit(_known(id), t.amountCents)],
      source: source,
      rule: rule,
      edit: edit,
    );
  }

  CategoryGroup groupOf(String categoryId) => _categories[categoryId]?.group ?? CategoryGroup.other;

  /// Purchases, bills, and interest and fees (money lost, even though it
  /// sits under Debt).
  bool isSpending(String categoryId) => categoryId == interestFeesId || groupOf(categoryId).isSpending;

  bool isIncome(String categoryId) => groupOf(categoryId) == CategoryGroup.income;

  /// Card and loan payments, savings and transfers: moving money, not
  /// spending it.
  bool isNotCounted(String categoryId) => !isSpending(categoryId) && !isIncome(categoryId);

  /// Spending and income across [txns], leaving out transfers, card and
  /// loan payments and savings so nothing counts twice. Refunds lower
  /// spending.
  MoneyTotals totals(Iterable<Txn> txns) {
    var spent = 0, income = 0, other = 0;
    for (final t in txns) {
      for (final s in of(t).splits) {
        if (isSpending(s.categoryId)) {
          spent += s.amountCents;
        } else if (isIncome(s.categoryId)) {
          income -= s.amountCents;
        } else {
          other += s.amountCents;
        }
      }
    }
    return MoneyTotals(spentCents: spent, incomeCents: income, notCountedCents: other);
  }

  /// Net amount per spending or income category across [txns]
  /// (category id → cents, Plaid's sign: spending positive, income negative).
  Map<String, int> spendingByCategory(Iterable<Txn> txns) {
    final out = <String, int>{};
    for (final t in txns) {
      for (final s in of(t).splits) {
        if (!isNotCounted(s.categoryId)) {
          out[s.categoryId] = (out[s.categoryId] ?? 0) + s.amountCents;
        }
      }
    }
    return out;
  }
}

class MoneyTotals {
  const MoneyTotals({required this.spentCents, required this.incomeCents, required this.notCountedCents});

  /// Purchases minus refunds, in spending categories.
  final int spentCents;

  /// Money in, in income categories.
  final int incomeCents;

  /// Transfers, debt payments and savings (net, Plaid's sign).
  final int notCountedCents;
}

const uncategorizedId = 'uncategorized';
const interestFeesId = 'interest_fees';

/// Plaid's category (personal_finance_category) → a built-in category id.
/// See lib/logic/default_categories.dart for the ids.
String automaticCategory(String? primary, String? detailed, {bool outflow = true}) {
  final d = detailed ?? '';
  switch (primary) {
    case 'INCOME':
      return d == 'INCOME_WAGES' ? 'paycheck' : 'other_income';
    case 'TRANSFER_OUT':
      if (d == 'TRANSFER_OUT_SAVINGS') return 'savings';
      if (d == 'TRANSFER_OUT_INVESTMENT_AND_RETIREMENT_FUNDS') return 'investments';
      return 'transfer';
    case 'TRANSFER_IN':
    case 'LOAN_DISBURSEMENTS':
      return 'transfer';
    case 'LOAN_PAYMENTS':
      return d == 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT' ? 'card_payment' : 'loan_payment';
    case 'BANK_FEES':
      return 'interest_fees';
    case 'ENTERTAINMENT':
      return 'entertainment';
    case 'FOOD_AND_DRINK':
      if (d == 'FOOD_AND_DRINK_GROCERIES') return 'groceries';
      if (d == 'FOOD_AND_DRINK_COFFEE') return 'coffee';
      return 'dining';
    case 'GENERAL_MERCHANDISE':
      return d == 'GENERAL_MERCHANDISE_GIFTS_AND_NOVELTIES' ? 'gifts' : 'shopping';
    case 'HOME_IMPROVEMENT':
      return 'shopping';
    case 'MEDICAL':
      return 'health';
    case 'PERSONAL_CARE':
      return 'personal_care';
    case 'GENERAL_SERVICES':
      if (d == 'GENERAL_SERVICES_INSURANCE') return 'insurance';
      if (d == 'GENERAL_SERVICES_AUTOMOTIVE') return 'car';
      return uncategorizedId;
    case 'GOVERNMENT_AND_NON_PROFIT':
      return d == 'GOVERNMENT_AND_NON_PROFIT_DONATIONS' ? 'gifts' : uncategorizedId;
    case 'TRANSPORTATION':
      return d == 'TRANSPORTATION_GAS' ? 'gas' : 'car';
    case 'TRAVEL':
      return 'travel';
    case 'RENT_AND_UTILITIES':
      if (d == 'RENT_AND_UTILITIES_RENT') return 'housing';
      if (d == 'RENT_AND_UTILITIES_TELEPHONE' || d == 'RENT_AND_UTILITIES_INTERNET_AND_CABLE') {
        return 'phone_internet';
      }
      return 'utilities';
    default:
      // Unknown: money in is more likely income than spending.
      return outflow ? uncategorizedId : 'other_income';
  }
}
