import '../models/category.dart';

typedef _G = CategoryGroup;

/// Categories every new user starts with. Ids are fixed so seeding twice (two
/// phones, a retry) writes the same documents instead of duplicates, and so
/// Milestone 3 can map Plaid's categories onto them.
final List<Category> defaultCategories = () {
  final raw = <(String, String, _G, String, int)>[
    ('paycheck', 'Paycheck', _G.income, 'work', 0xFF2E7D5B),
    ('other_income', 'Other income', _G.income, 'payments', 0xFF7CB342),
    ('housing', 'Rent & mortgage', _G.essentials, 'home', 0xFF3949AB),
    ('utilities', 'Utilities', _G.essentials, 'bolt', 0xFFFB8C00),
    ('groceries', 'Groceries', _G.essentials, 'cart', 0xFF00897B),
    ('gas', 'Gas & fuel', _G.essentials, 'gas', 0xFFF4511E),
    ('car', 'Car & transit', _G.essentials, 'car', 0xFF546E7A),
    ('insurance', 'Insurance', _G.essentials, 'shield', 0xFF1E88E5),
    ('health', 'Health', _G.essentials, 'health', 0xFFE53935),
    ('phone_internet', 'Phone & internet', _G.essentials, 'phone', 0xFF8E24AA),
    ('dining', 'Dining out', _G.lifestyle, 'restaurant', 0xFFD81B60),
    ('coffee', 'Coffee & snacks', _G.lifestyle, 'coffee', 0xFF6D4C41),
    ('shopping', 'Shopping', _G.lifestyle, 'bag', 0xFF8E24AA),
    ('entertainment', 'Entertainment', _G.lifestyle, 'movie', 0xFFFDD835),
    ('subscriptions', 'Subscriptions', _G.lifestyle, 'subscriptions', 0xFFE53935),
    ('travel', 'Travel', _G.lifestyle, 'flight', 0xFF1E88E5),
    ('personal_care', 'Personal care', _G.lifestyle, 'spa', 0xFF00897B),
    ('gifts', 'Gifts & donations', _G.lifestyle, 'gift', 0xFFD81B60),
    ('card_payment', 'Credit card payment', _G.debt, 'card', 0xFF546E7A),
    ('loan_payment', 'Loan payment', _G.debt, 'bank', 0xFF3949AB),
    ('interest_fees', 'Interest & fees', _G.debt, 'percent', 0xFFE53935),
    ('savings', 'Savings', _G.savings, 'savings', 0xFF2E7D5B),
    ('investments', 'Investments', _G.savings, 'chart', 0xFF00897B),
    ('transfer', 'Transfer', _G.transfers, 'swap', 0xFF546E7A),
    ('uncategorized', 'Uncategorized', _G.other, 'label', 0xFF546E7A),
  ];
  return [
    for (final (i, c) in raw.indexed)
      Category(id: c.$1, name: c.$2, group: c.$3, icon: c.$4, color: c.$5, order: i, builtIn: true),
  ];
}();
