import 'package:flutter/material.dart';

/// Groups decide how a category counts: income, spending, debt payments,
/// savings, or transfers (which are left out of spending so nothing counts
/// twice).
enum CategoryGroup {
  income('Income'),
  essentials('Essentials'),
  lifestyle('Lifestyle'),
  debt('Debt payments'),
  savings('Savings'),
  transfers('Transfers'),
  other('Other');

  const CategoryGroup(this.label);
  final String label;

  /// Counted as spending in budgets and reports.
  bool get isSpending => this == essentials || this == lifestyle || this == other;

  static CategoryGroup fromName(String? name) =>
      values.firstWhere((g) => g.name == name, orElse: () => other);
}

class Category {
  const Category({
    required this.id,
    required this.name,
    required this.group,
    required this.icon,
    required this.color,
    this.order = 0,
    this.hidden = false,
    this.builtIn = false,
  });

  final String id;
  final String name;
  final CategoryGroup group;

  /// A key into [categoryIcons], not a code point: release builds strip icons
  /// they can't see used.
  final String icon;

  /// ARGB, e.g. 0xFF2E7D5B.
  final int color;
  final int order;

  /// Hidden categories don't show in pickers. Built-in ones can be hidden but
  /// not deleted, because later milestones map bank categories onto them.
  final bool hidden;
  final bool builtIn;

  IconData get iconData => categoryIcons[icon] ?? Icons.label_outline;
  Color get colorValue => Color(color);

  Category copyWith({
    String? name,
    CategoryGroup? group,
    String? icon,
    int? color,
    int? order,
    bool? hidden,
  }) =>
      Category(
        id: id,
        name: name ?? this.name,
        group: group ?? this.group,
        icon: icon ?? this.icon,
        color: color ?? this.color,
        order: order ?? this.order,
        hidden: hidden ?? this.hidden,
        builtIn: builtIn,
      );

  Map<String, Object?> toMap() => {
        'name': name,
        'group': group.name,
        'icon': icon,
        'color': color,
        'order': order,
        'hidden': hidden,
        'builtIn': builtIn,
      };

  factory Category.fromMap(String id, Map<String, Object?> m) => Category(
        id: id,
        name: (m['name'] as String?) ?? 'Category',
        group: CategoryGroup.fromName(m['group'] as String?),
        icon: (m['icon'] as String?) ?? 'label',
        color: (m['color'] as num?)?.toInt() ?? 0xFF607D8B,
        order: (m['order'] as num?)?.toInt() ?? 0,
        hidden: (m['hidden'] as bool?) ?? false,
        builtIn: (m['builtIn'] as bool?) ?? false,
      );
}

/// Every icon a category can use. Keys are stored in Firestore.
const categoryIcons = <String, IconData>{
  'payments': Icons.payments_outlined,
  'work': Icons.work_outline,
  'home': Icons.home_outlined,
  'bolt': Icons.bolt_outlined,
  'cart': Icons.shopping_cart_outlined,
  'car': Icons.directions_car_outlined,
  'gas': Icons.local_gas_station_outlined,
  'shield': Icons.shield_outlined,
  'health': Icons.local_hospital_outlined,
  'phone': Icons.smartphone_outlined,
  'restaurant': Icons.restaurant_outlined,
  'coffee': Icons.local_cafe_outlined,
  'bag': Icons.shopping_bag_outlined,
  'movie': Icons.movie_outlined,
  'subscriptions': Icons.subscriptions_outlined,
  'flight': Icons.flight_outlined,
  'spa': Icons.spa_outlined,
  'gift': Icons.card_giftcard_outlined,
  'card': Icons.credit_card_outlined,
  'bank': Icons.account_balance_outlined,
  'percent': Icons.percent_outlined,
  'savings': Icons.savings_outlined,
  'chart': Icons.trending_up,
  'swap': Icons.swap_horiz,
  'school': Icons.school_outlined,
  'pets': Icons.pets_outlined,
  'child': Icons.child_care_outlined,
  'fitness': Icons.fitness_center_outlined,
  'game': Icons.sports_esports_outlined,
  'build': Icons.build_outlined,
  'receipt': Icons.receipt_long_outlined,
  'church': Icons.volunteer_activism_outlined,
  'label': Icons.label_outline,
};

/// Colors offered in the category editor.
const categoryColors = <int>[
  0xFF2E7D5B, // green
  0xFF00897B, // teal
  0xFF1E88E5, // blue
  0xFF3949AB, // indigo
  0xFF8E24AA, // purple
  0xFFD81B60, // pink
  0xFFE53935, // red
  0xFFF4511E, // deep orange
  0xFFFB8C00, // orange
  0xFFFDD835, // yellow
  0xFF7CB342, // light green
  0xFF6D4C41, // brown
  0xFF546E7A, // blue grey
];
