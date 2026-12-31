import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../models/subcontractor.dart';
import '../services/summary_report.dart';
import 'spi_trend.dart';
import 'sub_widgets.dart';

/// One contract with its scores and trend. [showProject] titles it with the
/// project instead of the company, for the company profile.
class ContractCard extends StatelessWidget {
  final SubcontractorContract contract;
  final bool showProject;
  final VoidCallback onTap;

  const ContractCard({super.key, required this.contract, required this.onTap, this.showProject = false});

  @override
  Widget build(BuildContext context) {
    final p = contract.performance;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SubCard(
        borderColor: p.grade == SpiGrade.red ? p.grade.color : null,
        children: [
          Wrap(spacing: 8, runSpacing: 6, children: contractBadges(contract)),
          const SizedBox(height: 8),
          Text(
            showProject ? contract.projectName : contract.companyName,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.darkText),
          ),
          Text('${contract.trade} - ${contract.contractNumber}', style: subMuted),
          const SizedBox(height: 12),
          Wrap(spacing: 24, runSpacing: 10, children: [
            SubFigure('SPI', formatScore(p.spi), color: p.grade.color),
            SubFigure('Safety', formatScore(p.safety)),
            SubFigure('Timeline', formatScore(p.timeline)),
            SubFigure('Resources', formatScore(p.resources)),
            SubFigure('Open NCRs', '${contract.openNcrs}'),
            SubFigure('Red Cards', '${p.strikes} / 3'),
            SubFigure('Open actions', '${p.openActions}'),
          ]),
          if (trendPoints(contract.rows('trend')) case final points when points.length > 1) ...[
            const SizedBox(height: 12),
            SpiTrend(points, compact: true),
          ],
        ],
      ),
    );
  }
}

/// A titled list that starts short.
class SubListCard extends StatefulWidget {
  static const _short = 5;

  final String title;
  final String emptyText;
  final List<({String title, String detail, bool isUrgent})> items;

  const SubListCard({super.key, required this.title, required this.items, this.emptyText = 'None.'});

  @override
  State<SubListCard> createState() => _SubListCardState();
}

class _SubListCardState extends State<SubListCard> {
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return SubCard(title: '${widget.title}${items.isEmpty ? '' : ' (${items.length})'}', children: [
      if (items.isEmpty) Text(widget.emptyText, style: subMuted),
      for (final i in _showAll ? items : items.take(SubListCard._short))
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              i.title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: i.isUrgent ? AppColors.errorRed : AppColors.darkText,
              ),
            ),
            Text(i.detail, style: subMuted),
          ]),
        ),
      if (items.length > SubListCard._short)
        TextButton(
          onPressed: () => setState(() => _showAll = !_showAll),
          child: Text(_showAll ? 'Show Fewer' : 'Show All ${items.length}'),
        ),
    ]);
  }
}

String _where(SubcontractorContract c, bool byProject) => byProject ? c.projectName : c.companyName;

/// Everything somebody still has to do, overdue items first.
SubListCard correctiveActionsCard(List<SubcontractorContract> contracts, {bool byProject = false}) {
  final items = [
    for (final c in contracts)
      if (!c.isCompleted) ...[
        for (final r in c.rows('open_items'))
          (
            title: '${_where(c, byProject)}: ${r['kind'] == 'ncr' ? 'NCR' : 'Hazard'}${isOverdue(r) ? ', overdue' : ''}',
            detail: '${r['details']} - ${statusLabel(r)}',
            isUrgent: isOverdue(r),
          ),
        for (final m in c.memosDue)
          (
            title: '${_where(c, byProject)}: ${m}M Red Memo not issued',
            detail: '${c.performance.isBehind ? 'Behind schedule' : c.performance.actual == null ? 'No progress recorded' : 'On schedule'}. '
                'Its date was ${formatDate(c.memoDue(m))}; an admin issues it on the Timeline tab.',
            isUrgent: c.performance.isBehind,
          ),
        for (final a in (c.row['plan_actions'] as List?) ?? const [])
          (title: '${_where(c, byProject)}: Improvement plan', detail: '$a', isUrgent: false),
      ],
  ];
  return SubListCard(
    title: 'Corrective Actions Required',
    items: [...items.where((i) => i.isUrgent), ...items.where((i) => !i.isUrgent)],
  );
}

SubListCard redCardHistoryCard(List<SubcontractorContract> contracts, {bool byProject = false}) {
  final cards = [
    for (final c in contracts)
      for (final r in c.rows('red_cards')) (c, r),
  ]..sort((a, b) => (b.$2['record_date'] as String).compareTo(a.$2['record_date'] as String));
  return SubListCard(title: 'Red Card History', items: [
    for (final (c, r) in cards)
      (
        title: '${_where(c, byProject)}: ${r['worker_name']} (${r['worker_id']})',
        detail: '${formatDate(r['record_date'])} - ${r['details']}',
        isUrgent: false,
      ),
  ]);
}
