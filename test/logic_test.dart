import 'package:debt_ridder/logic/default_categories.dart';
import 'package:debt_ridder/logic/money.dart';
import 'package:debt_ridder/logic/summary.dart';
import 'package:debt_ridder/models/account.dart';
import 'package:debt_ridder/models/category.dart';
import 'package:flutter_test/flutter_test.dart';

Account card(String id, int balance, {int? limit, int? min, int? due, bool archived = false}) => Account(
      id: id,
      name: id,
      type: AccountType.creditCard,
      balanceCents: balance,
      creditLimitCents: limit,
      minPaymentCents: min,
      dueDay: due,
      archived: archived,
    );

void main() {
  group('money', () {
    test('parses what people type', () {
      expect(parseCents('1234.56'), 123456);
      expect(parseCents(r'$1,234.5'), 123450);
      expect(parseCents('80'), 8000);
      expect(parseCents('.5'), 50);
      expect(parseCents('-12.30'), -1230);
      expect(parseCents(' 7. '), 700);
    });

    test('rejects what isn\'t money', () {
      expect(parseCents(''), isNull);
      expect(parseCents('abc'), isNull);
      expect(parseCents('1.234'), isNull);
      expect(parseCents('.'), isNull);
      expect(parseCents('1.2.3'), isNull);
    });

    test('formats', () {
      expect(formatCents(123456), r'$1,234.56');
      expect(formatCents(123456, showCents: false), r'$1,235');
      expect(formatCents(-500), r'-$5.00');
      expect(centsToInput(123450), '1234.50');
      expect(centsToInput(-5), '-0.05');
      expect(centsToInput(null), '');
      expect(dollarsToCents(19.99), 1999);
    });

    test('APRs', () {
      expect(parseApr('24.99%'), 24.99);
      expect(parseApr('0'), 0);
      expect(parseApr('101'), isNull);
      expect(parseApr('-1'), isNull);
      expect(formatApr(24.99), '24.99%');
      expect(formatApr(7.5), '7.5%');
      expect(formatApr(0), '0%');
    });
  });

  group('next due date', () {
    test('later this month', () {
      expect(nextDueDate(15, DateTime(2026, 12, 10)), DateTime(2026, 12, 15));
    });
    test('today counts', () {
      expect(nextDueDate(10, DateTime(2026, 12, 10, 18)), DateTime(2026, 12, 10));
    });
    test('passed: next month, across the year', () {
      expect(nextDueDate(5, DateTime(2026, 12, 21)), DateTime(2027, 1, 5));
    });
    test('short months use their last day', () {
      expect(nextDueDate(31, DateTime(2027, 2, 1)), DateTime(2027, 2, 28));
      expect(nextDueDate(31, DateTime(2027, 1, 31)), DateTime(2027, 1, 31));
      expect(nextDueDate(30, DateTime(2028, 1, 31)), DateTime(2028, 2, 29));
    });
    test('days until', () {
      expect(daysUntil(DateTime(2027, 1, 5), DateTime(2026, 12, 21, 23)), 15);
    });
  });

  group('summary', () {
    final today = DateTime(2026, 12, 21);
    final accounts = [
      const Account(id: 'chk', name: 'Checking', type: AccountType.checking, balanceCents: 250000),
      const Account(id: 'sav', name: 'Savings', type: AccountType.savings, balanceCents: 100000),
      card('a', 300000, limit: 1000000, min: 9000, due: 5),
      card('b', 150000, min: 4000, due: 25), // no limit
      card('paid', 0, limit: 500000, min: 2500, due: 1), // no balance: no minimum, not upcoming
      card('old', 99999, limit: 100000, min: 100, due: 2, archived: true),
      const Account(
        id: 'car',
        name: 'Car',
        type: AccountType.autoLoan,
        balanceCents: 1200000,
        minPaymentCents: 45000,
        dueDay: 22,
      ),
    ];
    final s = Summary.of(accounts, today);

    test('totals', () {
      expect(s.cashCents, 350000);
      expect(s.cardDebtCents, 450000);
      expect(s.loanDebtCents, 1200000);
      expect(s.debtCents, 1650000);
      expect(s.netCents, 350000 - 1650000);
      expect(s.minimumsCents, 9000 + 4000 + 45000);
    });

    test('credit used counts only cards with a limit', () {
      expect(s.cardLimitCents, 1500000);
      expect(s.utilization, closeTo(300000 / 1500000, 1e-9));
      expect(Summary.of([card('x', 100)], today).utilization, isNull);
    });

    test('upcoming, soonest first', () {
      expect([for (final d in s.upcoming) d.account.id], ['car', 'b', 'a']);
      expect(s.upcoming.last.date, DateTime(2027, 1, 5));
    });

    test('utilization levels', () {
      expect(utilizationLevel(0.05), UtilizationLevel.good);
      expect(utilizationLevel(0.29), UtilizationLevel.ok);
      expect(utilizationLevel(0.30), UtilizationLevel.high);
    });
  });

  group('models', () {
    test('account round-trips through Firestore maps', () {
      final a = Account(
        id: 'x',
        name: 'Store card',
        type: AccountType.creditCard,
        balanceCents: 123456,
        institution: 'Synchrony',
        mask: '1234',
        creditLimitCents: 300000,
        apr: 29.99,
        minPaymentCents: 3500,
        dueDay: 31,
        statementCloseDay: 3,
        promoApr: 0,
        promoEnds: DateTime(2027, 6, 30),
        deferredInterest: true,
      );
      final b = Account.fromMap('x', a.toMap());
      expect(b.toMap(), a.toMap());
      expect(a.toMap()['promoEnds'], '2027-06-30');
      expect(b.displayName, 'Store card ··1234');
      expect(b.utilization, closeTo(0.41152, 1e-5));
      expect(b.promoActive(DateTime(2027, 6, 30)), isTrue);
      expect(b.promoActive(DateTime(2027, 7, 1)), isFalse);
    });

    test('account reads old or partial data safely', () {
      final a = Account.fromMap('y', {'type': 'nonsense', 'balanceCents': 12.0});
      expect(a.type, AccountType.checking);
      expect(a.balanceCents, 12);
      expect(a.name, 'Account');
    });

    test('category round-trips', () {
      const c = Category(id: 'c', name: 'Pets', group: CategoryGroup.lifestyle, icon: 'pets', color: 0xFF6D4C41);
      expect(Category.fromMap('c', c.toMap()).toMap(), c.toMap());
    });

    test('default categories have unique ids and known icons', () {
      final ids = defaultCategories.map((c) => c.id).toSet();
      expect(ids.length, defaultCategories.length);
      for (final c in defaultCategories) {
        expect(categoryIcons.containsKey(c.icon), isTrue, reason: c.id);
        expect(c.builtIn, isTrue);
      }
      expect(ids, containsAll(['paycheck', 'groceries', 'card_payment', 'transfer', 'uncategorized']));
      expect(CategoryGroup.transfers.isSpending, isFalse);
      expect(CategoryGroup.debt.isSpending, isFalse);
      expect(CategoryGroup.essentials.isSpending, isTrue);
    });
  });
}
