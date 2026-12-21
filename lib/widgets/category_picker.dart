import 'package:flutter/material.dart';

import '../models/category.dart';
import 'common.dart';

/// Lets the person pick a category. Returns its id, or null if dismissed.
Future<String?> pickCategory(
  BuildContext context, {
  String? selected,
  String title = 'Category',
  bool Function(Category)? where,
}) {
  final categories = (AppScope.of(context).categories ?? const <Category>[])
      .where((c) => (!c.hidden || c.id == selected) && (where?.call(c) ?? true))
      .toList();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        children: [
          ListTile(title: Text(title, style: Theme.of(context).textTheme.titleLarge)),
          for (final group in CategoryGroup.values) ...[
            if (categories.any((c) => c.group == group)) SectionHeader(group.label),
            for (final c in categories.where((c) => c.group == group))
              ListTile(
                leading: CategoryAvatar(category: c),
                title: Text(c.name),
                trailing: c.id == selected ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(sheet, c.id),
              ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    ),
  );
}

class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({super.key, required this.category, this.radius = 20});

  final Category? category;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = category;
    final scheme = Theme.of(context).colorScheme;
    if (c == null) {
      return CircleAvatar(
        radius: radius,
        child: Icon(Icons.label_outline, size: radius),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: c.colorValue.withValues(alpha: 0.18),
      foregroundColor: c.hidden ? scheme.outline : c.colorValue,
      child: Icon(c.iconData, size: radius),
    );
  }
}
