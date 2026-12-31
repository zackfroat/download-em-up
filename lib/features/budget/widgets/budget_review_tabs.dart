import 'package:flutter/material.dart';

import '../../../core/constants/colors.dart';
import '../../subcontractors/models/subcontractor.dart' show formatDate;
import '../../subcontractors/widgets/record_form.dart';
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/budget.dart';
import '../services/budget_api.dart';
import '../services/budget_reports.dart';
import 'budget_charts.dart';
import 'budget_dashboard_tab.dart';
import 'budget_filter.dart';

class ExportButtons extends StatelessWidget {
  final BudgetReport Function() report;

  const ExportButtons(this.report, {super.key});

  Future<void> _save(BuildContext context, bool asPdf) async {
    try {
      await saveBudgetReport(report(), asPdf: asPdf);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The report could not be saved. Try again.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      TextButton.icon(
        onPressed: () => _save(context, true),
        icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
        label: const Text('Save as PDF'),
      ),
      TextButton.icon(
        onPressed: () => _save(context, false),
        icon: const Icon(Icons.table_chart_rounded, size: 18),
        label: const Text('Save as Excel'),
      ),
    ],
  );
}

/// Management's review of one month, and the year's saved reviews.
class MonthlyReviewTab extends StatelessWidget {
  final BudgetYear data;
  final List<ClaimCategory> categories;
  final BudgetFilter filter;
  final String projectName;
  final bool canWrite;
  final Future<void> Function() onSaved;

  const MonthlyReviewTab({
    super.key,
    required this.data,
    required this.categories,
    required this.filter,
    required this.projectName,
    required this.canWrite,
    required this.onSaved,
  });

  String get _period => '${monthNames[filter.month - 1]} ${data.year}';

  Future<void> _write(BuildContext context, MonthlyReview? review) async {
    final saved = await showRecordForm(
      context,
      title: 'Review of $_period',
      note: '$projectName. The figures are saved with the review as they are now.',
      fields: [
        FormFieldSpec(
          'unusual',
          'Unusual or Excessive Expenses',
          type: FieldType.multiline,
          isRequired: false,
          initial: review?.unusual,
        ),
        FormFieldSpec('remarks', 'Management Remarks', type: FieldType.multiline, initial: review?.remarks),
        FormFieldSpec(
          'corrective_actions',
          'Corrective Actions',
          type: FieldType.multiline,
          isRequired: false,
          initial: review?.correctiveActions,
        ),
        FormFieldSpec('review_date', 'Review Date', type: FieldType.date, initial: isoDate(DateTime.now())),
      ],
      submitLabel: 'Save Review',
      onSubmit: (v) => BudgetApi.rpc('budget_save_review', {
        'p': {...v, 'month': isoDate(DateTime(data.year, filter.month)), 'project_id': filter.project},
      }),
    );
    if (saved) await onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final (month, project) = (filter.month, filter.project);
    final review = data.review(month, project);
    final hasStarted = !DateTime(data.year, month).isAfter(DateTime.now());
    final waiting = data.where(month: month, project: project).where((t) => t.status.isWaiting);
    final waitingCount = review?.figures.outstandingCount ?? waiting.fold<int>(0, (n, t) => n + t.count);
    final waitingSen = review?.figures.outstanding ?? waiting.fold<int>(0, (n, t) => n + t.sen);
    final breakdown =
        review?.figures.categories ??
        ([for (final c in categories) (name: c.name, sen: data.spent(month: month, project: project, category: c.id))]
            .where((c) => c.sen > 0)
            .toList()
          ..sort((a, b) => b.sen.compareTo(a.sen)));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (review == null) ?unbudgetedNotice(data, month: month, project: project),
        if (review != null && review.hasChanged)
          SubNotice(
            'The figures have changed since this review. Verified expenses are now ${formatRm(review.current.verified)}'
            '${review.current.allocation == null ? '' : ' and the budget is ${formatRm(review.current.allocation!)}'}.',
            color: const Color(0xFFB45309),
          ),
        SubCard(
          title: '$_period, $projectName',
          children: [
            FigureGrid([
              ...moneyFigures(
                allocation: review == null ? data.allocation(month: month, project: project) : review.figures.allocation,
                spent: review?.figures.verified ?? data.spent(month: month, project: project),
              ),
              SubFigure('Outstanding claims', '$waitingCount'),
              SubFigure('Outstanding amount', formatRm(waitingSen)),
            ]),
            const SizedBox(height: 8),
            Text(
              review == null ? 'Figures as of now. This month has not been reviewed.' : 'Figures as saved with the review.',
              style: subMuted,
            ),
            ExportButtons(() => monthlyReport(data, categories, month, project, projectName)),
          ],
        ),
        SubCard(
          title: 'Expense Breakdown',
          children: [
            if (breakdown.isEmpty) const Text('No verified expenses.', style: subMuted),
            BarList([
              for (final c in breakdown)
                (label: c.name, size: c.sen, value: formatRm(c.sen), color: AppColors.brand, onTap: null),
            ]),
          ],
        ),
        SubCard(
          title: 'Management Review',
          children: [
            if (review == null)
              Text(hasStarted ? 'Not reviewed yet.' : 'This month has not started yet.', style: subMuted)
            else
              for (final (label, value) in [
                ('Unusual or excessive expenses', review.unusual ?? 'None'),
                ('Management remarks', review.remarks),
                ('Corrective actions', review.correctiveActions ?? 'None'),
                ('Reviewed by', '${review.reviewedBy}, ${formatDate(review.row['review_date'])}'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: subMuted),
                      Text(value),
                    ],
                  ),
                ),
            if (canWrite && hasStarted)
              ElevatedButton(
                onPressed: () => _write(context, review),
                child: Text(review == null ? 'Write Review' : 'Update Review'),
              ),
          ],
        ),
        SubCard(
          title: 'Saved Reviews, ${data.year}',
          children: [
            if (data.reviews.isEmpty) const Text('None yet.', style: subMuted),
            for (final r in data.reviews)
              Material(
                type: MaterialType.transparency,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('${monthNames[r.month - 1]}, ${r.projectName}'),
                  subtitle: Text('${formatRm(r.figures.verified)} verified. Reviewed by ${r.reviewedBy}.'),
                  trailing: r.hasChanged
                      ? const SubBadge('Figures changed', Color(0xFFB45309))
                      : const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                  onTap: () => filter.update(() {
                    filter.month = r.month;
                    filter.project = r.projectId;
                  }),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// January to December in one page.
class YearlySummaryTab extends StatelessWidget {
  final BudgetYear data;
  final List<ClaimCategory> categories;
  final String? project;
  final String projectName;

  const YearlySummaryTab({
    super.key,
    required this.data,
    required this.categories,
    required this.project,
    required this.projectName,
  });

  @override
  Widget build(BuildContext context) {
    final extremes = data.extremes(project: project);
    String monthFigure(int? m) => m == null ? '-' : monthNames[m - 1];
    final byCategory = [
      for (final c in categories) (name: c.name, sen: data.spent(project: project, category: c.id)),
    ].where((c) => c.sen > 0).toList()..sort((a, b) => b.sen.compareTo(a.sen));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?unbudgetedNotice(data, project: project),
        SubCard(
          title: '${data.year}, $projectName',
          children: [
            FigureGrid([
              ...moneyFigures(
                allocation: data.allocation(project: project),
                spent: data.spent(project: project),
                period: 'Yearly',
              ),
              SubFigure('Highest spending month', monthFigure(extremes?.highest)),
              SubFigure('Lowest spending month', monthFigure(extremes?.lowest)),
            ]),
            const SizedBox(height: 8),
            const Text('Months without verified expenses are left out of highest and lowest.', style: subMuted),
            ExportButtons(() => yearlyReport(data, categories, project, projectName)),
          ],
        ),
        SubCard(
          title: 'Monthly Trend',
          children: [
            TrendChart([
              (
                name: 'All expenses',
                color: AppColors.brand,
                months: [for (var m = 1; m <= 12; m++) data.spent(month: m, project: project)],
              ),
            ]),
          ],
        ),
        SubCard(
          title: 'Months',
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 22,
                horizontalMargin: 0,
                headingRowHeight: 38,
                dataRowMinHeight: 34,
                dataRowMaxHeight: 38,
                columns: [
                  for (final (i, h) in const ['Month', 'Budget', 'Verified', 'Remaining', 'Used', 'Reviewed'].indexed)
                    DataColumn(label: Text(h), numeric: i > 0 && i < 5),
                ],
                rows: [
                  for (var m = 1; m <= 12; m++)
                    DataRow(
                      cells: [
                        for (final text in [
                          monthNames[m - 1],
                          switch (data.allocation(month: m, project: project)) {
                            null => 'Not set',
                            final sen => formatRm(sen),
                          },
                          formatRm(data.spent(month: m, project: project)),
                          switch (data.remaining(month: m, project: project)) {
                            null => '-',
                            final sen => formatRm(sen),
                          },
                          formatPercent(data.utilisation(month: m, project: project)),
                          data.review(m, project) == null ? 'No' : 'Yes',
                        ])
                          DataCell(Text(text, style: const TextStyle(fontSize: 13))),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
        SubCard(
          title: 'Categories',
          children: [
            if (byCategory.isEmpty) const Text('No verified expenses this year.', style: subMuted),
            BarList([
              for (final c in byCategory)
                (label: c.name, size: c.sen, value: formatRm(c.sen), color: AppColors.brand, onTap: null),
            ]),
          ],
        ),
      ],
    );
  }
}
