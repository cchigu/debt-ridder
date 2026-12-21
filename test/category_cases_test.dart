// The server has its own copy of the automatic categories (for budget
// alerts). functions/test/category_cases.json records what the app gives
// for every Plaid category; this test keeps the file in step with the app,
// and the server's tests check its copy against the same file.
//
// After changing automaticCategory, rewrite the file:
//   flutter test test/category_cases_test.dart --dart-define=UPDATE_CASES=true
import 'dart:convert';
import 'dart:io';

import 'package:debt_ridder/logic/categorize.dart';
import 'package:flutter_test/flutter_test.dart';

const pfc = {
  'INCOME': [
    'DIVIDENDS',
    'INTEREST_EARNED',
    'RETIREMENT_PENSION',
    'TAX_REFUND',
    'UNEMPLOYMENT',
    'WAGES',
    'OTHER_INCOME',
  ],
  'TRANSFER_IN': [
    'CASH_ADVANCES_AND_LOANS',
    'DEPOSIT',
    'INVESTMENT_AND_RETIREMENT_FUNDS',
    'SAVINGS',
    'ACCOUNT_TRANSFER',
    'OTHER_TRANSFER_IN',
  ],
  'TRANSFER_OUT': [
    'INVESTMENT_AND_RETIREMENT_FUNDS',
    'SAVINGS',
    'WITHDRAWAL',
    'ACCOUNT_TRANSFER',
    'OTHER_TRANSFER_OUT',
  ],
  'LOAN_PAYMENTS': [
    'CAR_PAYMENT',
    'CREDIT_CARD_PAYMENT',
    'PERSONAL_LOAN_PAYMENT',
    'MORTGAGE_PAYMENT',
    'STUDENT_LOAN_PAYMENT',
    'OTHER_PAYMENT',
  ],
  'LOAN_DISBURSEMENTS': ['AUTO', 'MORTGAGE', 'PERSONAL', 'STUDENT', 'OTHER_DISBURSEMENT'],
  'BANK_FEES': [
    'ATM_FEES',
    'FOREIGN_TRANSACTION_FEES',
    'INSUFFICIENT_FUNDS',
    'INTEREST_CHARGE',
    'OVERDRAFT_FEES',
    'OTHER_BANK_FEES',
  ],
  'ENTERTAINMENT': [
    'CASINOS_AND_GAMBLING',
    'MUSIC_AND_AUDIO',
    'SPORTING_EVENTS_AMUSEMENT_PARKS_AND_MUSEUMS',
    'TV_AND_MOVIES',
    'VIDEO_GAMES',
    'OTHER_ENTERTAINMENT',
  ],
  'FOOD_AND_DRINK': [
    'BEER_WINE_AND_LIQUOR',
    'COFFEE',
    'FAST_FOOD',
    'GROCERIES',
    'RESTAURANT',
    'VENDING_MACHINES',
    'OTHER_FOOD_AND_DRINK',
  ],
  'GENERAL_MERCHANDISE': [
    'BOOKSTORES_AND_NEWSSTANDS',
    'CLOTHING_AND_ACCESSORIES',
    'CONVENIENCE_STORES',
    'DEPARTMENT_STORES',
    'DISCOUNT_STORES',
    'ELECTRONICS',
    'GIFTS_AND_NOVELTIES',
    'OFFICE_SUPPLIES',
    'ONLINE_MARKETPLACES',
    'PET_SUPPLIES',
    'SPORTING_GOODS',
    'SUPERSTORES',
    'TOBACCO_AND_VAPE',
    'OTHER_GENERAL_MERCHANDISE',
  ],
  'HOME_IMPROVEMENT': ['FURNITURE', 'HARDWARE', 'REPAIR_AND_MAINTENANCE', 'SECURITY', 'OTHER_HOME_IMPROVEMENT'],
  'MEDICAL': [
    'DENTAL_CARE',
    'EYE_CARE',
    'NURSING_CARE',
    'PHARMACIES_AND_SUPPLEMENTS',
    'PRIMARY_CARE',
    'VETERINARY_SERVICES',
    'OTHER_MEDICAL',
  ],
  'PERSONAL_CARE': ['GYMS_AND_FITNESS_CENTERS', 'HAIR_AND_BEAUTY', 'LAUNDRY_AND_DRY_CLEANING', 'OTHER_PERSONAL_CARE'],
  'GENERAL_SERVICES': [
    'ACCOUNTING_AND_FINANCIAL_PLANNING',
    'AUTOMOTIVE',
    'CHILDCARE',
    'CONSULTING_AND_LEGAL',
    'EDUCATION',
    'INSURANCE',
    'POSTAGE_AND_SHIPPING',
    'STORAGE',
    'OTHER_GENERAL_SERVICES',
  ],
  'GOVERNMENT_AND_NON_PROFIT': [
    'DONATIONS',
    'GOVERNMENT_DEPARTMENTS_AND_AGENCIES',
    'TAX_PAYMENT',
    'OTHER_GOVERNMENT_AND_NON_PROFIT',
  ],
  'TRANSPORTATION': [
    'BIKES_AND_SCOOTERS',
    'GAS',
    'PARKING',
    'PUBLIC_TRANSIT',
    'TAXIS_AND_RIDE_SHARES',
    'TOLLS',
    'OTHER_TRANSPORTATION',
  ],
  'TRAVEL': ['FLIGHTS', 'LODGING', 'RENTAL_CARS', 'OTHER_TRAVEL'],
  'RENT_AND_UTILITIES': [
    'GAS_AND_ELECTRICITY',
    'INTERNET_AND_CABLE',
    'RENT',
    'SEWAGE_AND_WASTE_MANAGEMENT',
    'TELEPHONE',
    'WATER',
    'OTHER_UTILITIES',
  ],
  'OTHER': ['OTHER'],
};

List<Map<String, Object?>> currentCases() {
  final cases = <Map<String, Object?>>[];
  void add(String? primary, String? detailed, bool outflow) => cases.add({
    'primary': primary,
    'detailed': detailed,
    'outflow': outflow,
    'expected': automaticCategory(primary, detailed, outflow: outflow),
  });
  for (final MapEntry(key: primary, value: details) in pfc.entries) {
    for (final outflow in [true, false]) {
      add(primary, null, outflow);
      for (final d in details) {
        add(primary, '${primary}_$d', outflow);
      }
    }
  }
  add(null, null, true);
  add(null, null, false);
  return cases;
}

void main() {
  test('server category cases match the app', () {
    final file = File('functions/test/category_cases.json');
    final now = currentCases();
    if (const bool.fromEnvironment('UPDATE_CASES') || !file.existsSync()) {
      file.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(now)}\n');
    }
    expect(jsonDecode(file.readAsStringSync()), now, reason: 'Run with --dart-define=UPDATE_CASES=true to rewrite');
  });
}
