import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/colors.dart';
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/budget.dart';

/// Eight checked colours in a fixed order. A category or subcategory keeps its
/// own colour whatever the filters show; past eight they share grey.
const _palette = [
  Color(0xFF257DE0), Color(0xFFF47230), Color(0xFF00B894), Color(0xFFF2A600), //
  Color(0xFFEE7FAC), Color(0xFF008A17), Color(0xFF6A4CE2), Color(0xFFEC4647),
];

Color seriesColor(int index) =>
    index < _palette.length ? _palette[index] : const [Color(0xFF64748B), Color(0xFFB6C0CD)][index % 2];

/// Colours that stay distinct whichever lines are compared.
List<Color> get compareColors => _palette.sublist(0, 3);

const _budgetColor = Color(0xFF94A3B8);
const _axis = TextStyle(fontSize: 11, color: AppColors.textMuted);
const _tip = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white);

String _short(double sen) {
  final rm = sen / 100;
  String cut(double v) => v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1);
  return rm >= 1000000 ? '${cut(rm / 1000000)}M' : rm >= 1000 ? '${cut(rm / 1000)}K' : cut(rm);
}

FlTitlesData _titles() => FlTitlesData(
  topTitles: const AxisTitles(),
  rightTitles: const AxisTitles(),
  leftTitles: AxisTitles(
    sideTitles: SideTitles(
      showTitles: true,
      reservedSize: 44,
      getTitlesWidget: (v, meta) => v == meta.max
          ? const SizedBox()
          : SideTitleWidget(
              meta: meta,
              child: Text(_short(v), style: _axis),
            ),
    ),
  ),
  bottomTitles: AxisTitles(
    sideTitles: SideTitles(
      showTitles: true,
      interval: 1,
      reservedSize: 24,
      getTitlesWidget: (v, meta) => SideTitleWidget(
        meta: meta,
        child: Text(v == v.roundToDouble() && v >= 1 && v <= 12 ? monthNames[v.toInt() - 1][0] : '', style: _axis),
      ),
    ),
  ),
);

FlGridData get _grid => FlGridData(
  drawVerticalLine: false,
  getDrawingHorizontalLine: (_) => const FlLine(color: AppColors.borderLight, strokeWidth: 1),
);

class ChartLegend extends StatelessWidget {
  final List<(String, Color)> items;

  const ChartLegend(this.items, {super.key});

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 14,
    runSpacing: 6,
    children: [
      for (final (label, color) in items)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(width: 6),
            Text(label, style: subMuted),
          ],
        ),
    ],
  );
}

/// Budget beside verified spending for January to December.
class BudgetVsActualChart extends StatelessWidget {
  final BudgetYear data;
  final String? project;

  const BudgetVsActualChart({super.key, required this.data, this.project});

  @override
  Widget build(BuildContext context) {
    BarChartRodData rod(int sen, Color color) => BarChartRodData(
      toY: sen.toDouble(),
      color: color,
      width: MediaQuery.sizeOf(context).width < 600 ? 7 : 14,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ChartLegend([('Monthly budget', _budgetColor), ('Verified expenses', AppColors.brand)]),
        const SizedBox(height: 14),
        SizedBox(
          height: 220,
          child: BarChart(
            BarChartData(
              gridData: _grid,
              borderData: FlBorderData(show: false),
              titlesData: _titles(),
              barGroups: [
                for (var m = 1; m <= 12; m++)
                  BarChartGroupData(
                    x: m,
                    barsSpace: 2,
                    barRods: [
                      rod(data.allocation(month: m, project: project) ?? 0, _budgetColor),
                      rod(data.spent(month: m, project: project), AppColors.brand),
                    ],
                  ),
              ],
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  maxContentWidth: 220,
                  getTooltipColor: (_) => AppColors.navy,
                  getTooltipItem: (group, _, _, _) {
                    final budget = data.allocation(month: group.x, project: project);
                    final left = data.remaining(month: group.x, project: project);
                    return BarTooltipItem(
                      '${monthNames[group.x - 1]}\nBudget ${budget == null ? 'not set' : formatRm(budget)}\n'
                      'Spent ${formatRm(data.spent(month: group.x, project: project))}'
                      '${left == null
                          ? ''
                          : left < 0
                          ? '\nOver by ${formatRm(-left)}'
                          : '\nLeft ${formatRm(left)}'}',
                      _tip,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Verified spending by month: one line per series.
class TrendChart extends StatelessWidget {
  final List<({String name, Color color, List<int> months})> series;

  const TrendChart(this.series, {super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (series.length > 1) ...[
          ChartLegend([for (final s in series) (s.name, s.color)]),
          const SizedBox(height: 14),
        ],
        SizedBox(
          height: 220,
          child: LineChart(
            LineChartData(
              minX: 1,
              maxX: 12,
              minY: 0,
              gridData: _grid,
              borderData: FlBorderData(show: false),
              titlesData: _titles(),
              lineBarsData: [
                for (final s in series)
                  LineChartBarData(
                    spots: [for (final (i, sen) in s.months.indexed) FlSpot(i + 1.0, sen.toDouble())],
                    color: s.color,
                    barWidth: 2,
                    dotData: const FlDotData(show: false),
                  ),
              ],
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  maxContentWidth: 240,
                  getTooltipColor: (_) => AppColors.navy,
                  getTooltipItems: (spots) => [
                    for (final (i, s) in spots.indexed)
                      LineTooltipItem(
                        '${i == 0 ? '${monthNames[s.x.toInt() - 1]}\n' : ''}${series[s.barIndex].name}: ${formatRm(s.y.round())}',
                        _tip,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

typedef BreakdownItem = ({String name, Color color, int sen});

/// Doughnut with every amount listed beside it.
class BreakdownChart extends StatefulWidget {
  final List<BreakdownItem> items;

  const BreakdownChart(this.items, {super.key});

  @override
  State<BreakdownChart> createState() => _BreakdownChartState();
}

class _BreakdownChartState extends State<BreakdownChart> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final total = items.fold(0, (sum, i) => sum + i.sen);
    if (total == 0) return const Text('No verified expenses for this selection.', style: subMuted);
    final picked = _picked == null || _picked! >= items.length ? null : items[_picked!];
    String share(BreakdownItem i) => formatPercent(i.sen / total * 100);

    return Wrap(
      spacing: 28,
      runSpacing: 16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 200,
          height: 200,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  centerSpaceRadius: 64,
                  sectionsSpace: 2,
                  startDegreeOffset: -90,
                  sections: [
                    for (final (i, item) in items.indexed)
                      PieChartSectionData(
                        value: item.sen.toDouble(),
                        color: item.color,
                        radius: i == _picked ? 34 : 28,
                        showTitle: false,
                      ),
                  ],
                  pieTouchData: PieTouchData(
                    touchCallback: (event, response) {
                      final index = event.isInterestedForInteractions ? response?.touchedSection?.touchedSectionIndex : null;
                      final next = index == null || index < 0 ? null : index;
                      if (next != _picked) setState(() => _picked = next);
                    },
                  ),
                ),
              ),
              IgnorePointer(
                child: SizedBox(
                  width: 116,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        picked?.name ?? 'Total',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: subMuted,
                      ),
                      FittedBox(
                        child: Text(
                          formatRm(picked?.sen ?? total),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.darkText),
                        ),
                      ),
                      if (picked != null) Text(share(picked), style: subMuted),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            children: [
              for (final i in items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: i.color, borderRadius: BorderRadius.circular(3)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(i.name, style: const TextStyle(fontSize: 13))),
                      Text('${formatRm(i.sen)}  ${share(i)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Labelled horizontal bars. The value is always printed, so it needs no axis.
class BarList extends StatelessWidget {
  final List<({String label, int size, String value, Color color, VoidCallback? onTap})> items;

  const BarList(this.items, {super.key});

  @override
  Widget build(BuildContext context) {
    final largest = items.fold(0, (max, i) => i.size > max ? i.size : max);
    // Its own Material, so taps show on top of the white card.
    return Material(
      type: MaterialType.transparency,
      child: Column(
        children: [
          for (final i in items)
            InkWell(
              onTap: i.onTap,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(i.label, style: const TextStyle(fontSize: 13))),
                        Text(i.value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        if (i.onTap != null) const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textMuted),
                      ],
                    ),
                    const SizedBox(height: 4),
                    FractionallySizedBox(
                      widthFactor: largest == 0 ? 0 : i.size / largest,
                      child: Container(
                        height: 10,
                        decoration: BoxDecoration(
                          color: i.color,
                          borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
