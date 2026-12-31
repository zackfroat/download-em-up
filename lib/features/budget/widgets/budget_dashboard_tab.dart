import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/budget.dart';
import 'budget_charts.dart';
import 'budget_filter.dart';

const _warning = Color(0xFFB45309);
const _over = Color(0xFFDC2626);

/// Figures in equal boxes that wrap on phones.
class FigureGrid extends StatelessWidget {
  final List<SubFigure> figures;

  const FigureGrid(this.figures, {super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final columns = box.maxWidth > 700 ? 4 : 2;
        return Wrap(spacing: 12, runSpacing: 16, children: [
          for (final f in figures) SizedBox(width: (box.maxWidth - 12 * (columns - 1)) / columns, child: f),
        ]);
      });
}

/// Budget, spending, what is left and the percentage used.
List<SubFigure> moneyFigures({required int? allocation, required int spent, String period = 'Monthly'}) {
  final left = allocation == null ? null : allocation - spent;
  final isOver = left != null && left < 0;
  return [
    SubFigure('$period budget', allocation == null ? 'Not set' : formatRm(allocation)),
    SubFigure('Finance-verified expenses', formatRm(spent)),
    SubFigure(isOver ? 'Over budget' : 'Remaining budget', left == null ? '-' : formatRm(left.abs()), color: isOver ? _over : null),
    SubFigure(
      'Budget used',
      formatPercent(allocation == null || allocation == 0 ? null : spent / allocation * 100),
      color: isOver ? _over : null,
    ),
  ];
}

/// Warns when spending has no budget, so "remaining" is not taken at face value.
Widget? unbudgetedNotice(BudgetYear data, {int? month, String? project}) {
  final missing = data.unbudgeted(month: month, project: project);
  if (missing == 0) return null;
  return SubNotice(
    month != null && project != null
        ? 'No budget is set for this project and month, but it has verified expenses.'
        : '$missing ${missing == 1 ? 'project month has' : 'project months have'} verified expenses but no budget, so the budget figures here are incomplete.',
    color: _warning,
  );
}

class BudgetDashboardTab extends StatefulWidget {
  final BudgetYear data;
  final List<ClaimCategory> categories;
  final BudgetFilter filter;

  /// Null when the user may not set budgets.
  final VoidCallback? onSetBudget;
  final ValueChanged<ClaimStatus> onShowClaims;

  const BudgetDashboardTab({
    super.key,
    required this.data,
    required this.categories,
    required this.filter,
    required this.onSetBudget,
    required this.onShowClaims,
  });

  @override
  State<BudgetDashboardTab> createState() => _BudgetDashboardTabState();
}

class _BudgetDashboardTabState extends State<BudgetDashboardTab> {
  /// Categories compared in the trend. Each keeps its slot, and so its colour.
  final List<int?> _compared = [null, null, null];

  void _toggle(int category) => setState(() {
        final slot = _compared.indexOf(_compared.contains(category) ? category : null);
        if (slot >= 0) _compared[slot] = _compared[slot] == category ? null : category;
      });

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final f = widget.filter;
    final (month, project) = (f.month, f.project);
    final period = '${monthNames[month - 1]} ${data.year}';
    int count(bool Function(ClaimStatus) test) =>
        data.where(month: month, project: project).where((t) => test(t.status)).fold(0, (n, t) => n + t.count);
    final category = widget.categories.where((c) => c.id == f.category).firstOrNull;

    final breakdown = <BreakdownItem>[
      if (category == null)
        for (final (i, c) in widget.categories.indexed)
          (name: c.name, color: seriesColor(i), sen: data.spent(month: month, project: project, category: c.id))
      else
        for (final (i, s) in category.subcategories.indexed)
          if (f.subcategory == null || f.subcategory == s.id)
            (name: s.name, color: seriesColor(i), sen: data.spent(month: month, project: project, subcategory: s.id)),
    ].where((i) => i.sen > 0).toList();

    List<int> months({int? category, int? subcategory}) => [
          for (var m = 1; m <= 12; m++) data.spent(month: m, project: project, category: category, subcategory: subcategory),
        ];
    final picked = [
      for (final (slot, id) in _compared.indexed)
        if (id != null)
          (name: widget.categories.firstWhere((c) => c.id == id).name, color: compareColors[slot], months: months(category: id)),
    ];
    final sub = category?.subcategories.where((s) => s.id == f.subcategory).firstOrNull;

    final yearly = [
      for (final c in widget.categories) (category: c, sen: data.spent(project: project, category: c.id)),
    ].where((c) => c.sen > 0).toList()
      ..sort((a, b) => b.sen.compareTo(a.sen));

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ?unbudgetedNotice(data, month: month, project: project),
      SubCard(title: period, children: [
        FigureGrid([
          ...moneyFigures(allocation: data.allocation(month: month, project: project), spent: data.spent(month: month, project: project)),
          SubFigure('Claims submitted', '${count((_) => true)}'),
          SubFigure('Pending', '${count((s) => s.isWaiting)}'),
          SubFigure('Verified', '${count((s) => s == ClaimStatus.verified)}'),
          SubFigure('Rejected', '${count((s) => s == ClaimStatus.rejected)}'),
        ]),
        const SizedBox(height: 10),
        const Text(
          'Only claims verified by Finance count as expenses, in the month the money was spent.',
          style: subMuted,
        ),
        if (widget.onSetBudget != null)
          TextButton.icon(
            onPressed: widget.onSetBudget,
            icon: const Icon(Icons.edit_rounded, size: 18),
            label: const Text('Set Monthly Budget'),
          ),
      ]),
      SubCard(title: 'Budget and Actual, ${data.year}', children: [BudgetVsActualChart(data: data, project: project)]),
      SubCard(title: '${category == null ? 'Expense Breakdown' : '${category.name} Breakdown'}, $period', children: [
        // A new key drops the picked slice when the slices change.
        BreakdownChart(breakdown, key: ValueKey((data.year, month, project, f.category, f.subcategory))),
      ]),
      SubCard(title: 'Monthly Trend, ${data.year}', children: [
        const Text('Pick up to three categories to compare.', style: subMuted),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final c in widget.categories)
            FilterChip(
              label: Text(c.name, style: const TextStyle(fontSize: 12)),
              selected: _compared.contains(c.id),
              onSelected: _compared.contains(c.id) || _compared.contains(null) ? (_) => _toggle(c.id) : null,
            ),
        ]),
        const SizedBox(height: 14),
        TrendChart(picked.isNotEmpty
            ? picked
            : [
                (
                  name: sub?.name ?? category?.name ?? 'All expenses',
                  color: AppColors.brand,
                  months: months(category: f.category, subcategory: f.subcategory),
                ),
              ]),
      ]),
      SubCard(title: 'Categories Compared, ${data.year}', children: [
        if (yearly.isEmpty) const Text('No verified expenses this year.', style: subMuted),
        BarList([
          for (final c in yearly)
            (
              label: c.category.name,
              size: c.sen,
              value: formatRm(c.sen),
              color: AppColors.brand,
              onTap: () => f.update(() {
                    f.category = c.category.id;
                    f.subcategory = null;
                  }),
            ),
        ]),
      ]),
      SubCard(title: 'Claim Status, $period', children: [
        BarList([
          for (final s in ClaimStatus.values)
            (label: s.label, size: count((x) => x == s), value: '${count((x) => x == s)}', color: s.color, onTap: () => widget.onShowClaims(s)),
        ]),
      ]),
    ]);
  }
}
