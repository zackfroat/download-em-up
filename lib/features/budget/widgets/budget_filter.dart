import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../projects/models/project.dart';
import '../models/budget.dart';

/// What the budget pages are showing. Shared by the tabs, so switching tab
/// keeps the month and project.
class BudgetFilter extends ChangeNotifier {
  int year = DateTime.now().year;
  int month = DateTime.now().month;

  /// The claim list can also show the whole year (null).
  int? claimMonth;
  String? project;
  int? category;
  int? subcategory;
  ClaimStatus? status;

  void update(VoidCallback change) {
    change();
    notifyListeners();
  }
}

enum FilterField { month, claimMonth, project, category, status }

/// One row of filters above the content.
class BudgetFilterBar extends StatelessWidget {
  final BudgetFilter filter;
  final List<Project> projects;
  final List<ClaimCategory> categories;
  final Set<FilterField> fields;

  const BudgetFilterBar({
    super.key,
    required this.filter,
    required this.projects,
    required this.categories,
    required this.fields,
  });

  @override
  Widget build(BuildContext context) {
    final f = filter;
    final thisYear = DateTime.now().year;
    final months = {for (var m = 1; m <= 12; m++) m: monthNames[m - 1]};
    final chosen = categories.where((c) => c.id == f.category).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Wrap(spacing: 10, runSpacing: 10, children: [
        if (fields.contains(FilterField.month))
          FilterMenu<int>('Month', f.month, months, (v) => f.update(() => f.month = v!)),
        if (fields.contains(FilterField.claimMonth))
          FilterMenu<int?>('Month', f.claimMonth, {null: 'All months', ...months}, (v) => f.update(() => f.claimMonth = v)),
        FilterMenu<int>('Year', f.year, {for (var y = thisYear; y > thisYear - 5; y--) y: '$y'}, (v) => f.update(() => f.year = v!)),
        if (fields.contains(FilterField.project))
          FilterMenu<String?>(
            'Project',
            f.project,
            {null: 'All projects', for (final p in projects) p.id: p.name},
            (v) => f.update(() => f.project = v),
          ),
        if (fields.contains(FilterField.category)) ...[
          FilterMenu<int?>(
            'Category',
            f.category,
            {null: 'All categories', for (final c in categories) c.id: c.name},
            (v) => f.update(() {
              f.category = v;
              f.subcategory = null;
            }),
          ),
          if (chosen != null)
            FilterMenu<int?>(
              'Subcategory',
              f.subcategory,
              {null: 'All subcategories', for (final s in chosen.subcategories) s.id: s.name},
              (v) => f.update(() => f.subcategory = v),
            ),
        ],
        if (fields.contains(FilterField.status))
          FilterMenu<ClaimStatus?>(
            'Status',
            f.status,
            {null: 'All statuses', for (final s in ClaimStatus.values) s: s.label},
            (v) => f.update(() => f.status = v),
          ),
      ]),
    );
  }
}

class FilterMenu<T> extends StatelessWidget {
  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T?> onChanged;

  const FilterMenu(this.label, this.value, this.options, this.onChanged, {super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 158,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          contentPadding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            isExpanded: true,
            isDense: true,
            style: const TextStyle(fontSize: 13, color: AppColors.darkText),
            items: [
              for (final o in options.entries)
                DropdownMenuItem(value: o.key, child: Text(o.value, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }
}
