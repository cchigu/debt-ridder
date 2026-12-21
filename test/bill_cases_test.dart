// Keeps the server's copy of the recurring-charge math
// (functions/src/bills.ts) the same as the app's: this writes the app's
// answers to functions/test/bill_cases.json, and the server's tests check
// theirs against it. After changing merchantKey, detectCycle or
// priceChange, run:
//   flutter test test/bill_cases_test.dart --dart-define=UPDATE_CASES=true
import 'dart:convert';
import 'dart:io';

import 'package:debt_ridder/logic/bills.dart';
import 'package:debt_ridder/models/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

const names = [
  'NETFLIX.COM 866-579-7172 CA',
  'Netflix',
  'SPOTIFY USA P1B2C3',
  'CITY POWER & LIGHT ONLINE PMT',
  'ACH DEBIT GEICO DES:INS PREM ID:123 PPD',
  'Planet Fitness Inc',
  '***',
  'AMZN Mktp US*2K4',
  'AT&T BILL PAYMENT',
  'T-MOBILE AUTO PAY',
  'IN-N-OUT BURGER CA',
];

List<String> every(DateTime start, int days, int n) => [
  for (var i = n - 1; i >= 0; i--) dayKey(DateTime(start.year, start.month, start.day + days * i)),
];

List<String> monthly(DateTime start, int n, {int day = 5}) => [
  for (var i = n - 1; i >= 0; i--) dayKey(DateTime(start.year, start.month + i, day)),
];

void main() {
  test('shared bill cases', () {
    final dateCases = <List<String>>[
      every(DateTime(2026, 10, 5), 7, 6),
      every(DateTime(2026, 8, 7), 14, 6),
      monthly(DateTime(2026, 7), 6),
      monthly(DateTime(2026, 7), 2),
      ['2026-12-05', '2026-11-03', '2026-10-06', '2026-09-05', '2026-08-04'],
      ['2026-12-05', '2026-11-05', '2026-09-05', '2026-08-05', '2026-07-05'],
      ['2026-12-01', '2026-09-02', '2026-06-01', '2026-03-03'],
      ['2026-12-01', '2025-12-03'],
      ['2026-12-01', '2026-06-03'],
      ['2026-12-20', '2026-12-11', '2026-11-29', '2026-11-02'],
    ];
    final amountCases = <List<int>>[
      [1799, 1549, 1549, 1549],
      [1549, 1549, 1549, 1549],
      [1599, 1549, 1549, 1549],
      [1499, 1549, 1549],
      [14000, 8000, 10500, 12000],
      [2000, 1000],
      [10050, 10000, 10010, 9990],
    ];
    final now = {
      'keys': [
        for (final n in names) {'title': n, 'key': merchantKey(n)},
      ],
      'cycles': [
        for (final d in dateCases)
          {
            'dates': d,
            'cycle': detectCycle([for (final s in d) parseDay(s)!])?.name,
          },
      ],
      'prices': [
        for (final a in amountCases)
          {
            'amounts': a,
            'change': switch (priceChange(a)) {
              null => null,
              final c => {'from': c.from, 'to': c.to},
            },
          },
      ],
    };
    final file = File('functions/test/bill_cases.json');
    if (const bool.fromEnvironment('UPDATE_CASES') || !file.existsSync()) {
      file.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(now)}\n');
    }
    expect(jsonDecode(file.readAsStringSync()), now, reason: 'Run with --dart-define=UPDATE_CASES=true to rewrite');
  });
}
