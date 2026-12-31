import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import '../models/subcontractor.dart';

/// Saves a report as `<name>-summary.html` on the user's device.
Future<void> saveReport(String name, String html) async {
  final file = '${name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')}-summary.html';
  await XFile.fromData(utf8.encode(html), name: file, mimeType: 'text/html').saveTo(file);
}

String _esc(Object? v) => const HtmlEscape().convert('${v ?? '-'}');

String _row(String label, Object? value) => '<tr><th>${_esc(label)}</th><td>${_esc(value)}</td></tr>';

String _list(String title, Iterable<String> items) =>
    '<h2>${_esc(title)}</h2>${items.isEmpty ? '<p>None</p>' : '<ul>${items.map((i) => '<li>${_esc(i)}</li>').join()}</ul>'}';

String _page(String title, String body, {bool isWide = false}) => '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">'
    '<title>${_esc(title)}</title><style>'
    'body{font-family:sans-serif;max-width:${isWide ? 1200 : 760}px;margin:32px auto;padding:0 16px;color:#1e293b}'
    'table{border-collapse:collapse;width:100%}th,td{border:1px solid #cbd5e1;padding:7px;text-align:left}'
    '${isWide ? '@page{size:landscape}table{font-size:12px}th,td{padding:5px}' : ''}'
    '</style></head><body>$body<p>Generated ${formatDate(DateTime.now())} by InsideTeam.</p></body></html>';

/// Every subcontractor on one project, with what is still outstanding.
String buildProjectReport(List<SubcontractorContract> contracts, String projectName) {
  String cells(String tag, List<Object?> values) => '<tr>${values.map((v) => '<$tag>${_esc(v)}</$tag>').join()}</tr>';
  final active = contracts.where((c) => !c.isCompleted);
  return _page(
    '$projectName - Subcontractor Performance',
    '<h1>Subcontractor Performance Report</h1><p>Project: ${_esc(projectName)}</p><table>'
        '${cells('th', ['Company', 'Trade', 'Grade', 'SPI', 'Safety', 'Timeline', 'Resources', 'Open NCRs', 'Red Cards', 'Inspections passed', 'Manpower / quota', 'Machinery / quota', 'Overdue'])}'
        '${contracts.map((c) {
          final p = c.performance;
          return cells('td', [
            '${c.companyName}${c.isCompleted ? ' (completed)' : ''}${p.isExcluded ? ' (excluded)' : ''}',
            c.trade,
            p.grade.label.split(' - ').first,
            formatScore(p.spi),
            formatScore(p.safety),
            formatScore(p.timeline),
            formatScore(p.resources),
            c.openNcrs,
            '${p.strikes} of 3',
            '${c.inspectionsPassed} of ${c.inspectionsPassed + c.inspectionsFailed}',
            '${p.manpower ?? '-'} / ${c.requiredManpower}',
            '${p.machinery ?? '-'} / ${c.requiredMachinery}',
            p.overdueActions,
          ]);
        }).join()}</table>'
        '${_list('Outstanding NCRs and hazards', [
          for (final c in active)
            for (final r in c.rows('open_items')) '${c.companyName}: ${safetyKinds[r['kind']]} - ${r['details']} (${statusLabel(r)})',
        ])}'
        '${_list('Improvement plan actions', [
          for (final c in active)
            for (final a in (c.row['plan_actions'] as List?) ?? const []) '${c.companyName}: $a',
        ])}'
        '${_list('Red Cards', [
          for (final c in contracts)
            for (final r in c.rows('red_cards'))
              '${formatDate(r['record_date'])}: ${c.companyName} - ${r['worker_name']} (${r['worker_id']}) - ${r['details']}',
        ])}',
    isWide: true,
  );
}

/// The performance summary as a printable web page.
String buildSummaryReport(SubcontractorContract c, String projectName) {
  final p = c.performance;
  final safety = c.rows('safety_records').where((r) => r['voided_at'] == null);
  final inspections = safety.where((r) => r['kind'] == 'inspection');
  String record(DbRow r) => '${formatDate(r['record_date'])}: ${r['details']}'
      '${r['worker_name'] == null ? '' : ' (${r['worker_name']})'}${r['status'] == null ? '' : ' - ${statusLabel(r)}'}';

  return _page('${c.companyName} - Performance Summary', '<h1>Subcontractor Performance Summary</h1><table>'
      '${_row('Company', c.companyName)}${_row('Trade', c.trade)}${_row('Project', projectName)}'
      '${_row('Contract', c.contractNumber)}${_row('Period', '${formatDate(c.startDate)} to ${formatDate(c.completionDate)}')}'
      '${_row('Status', p.isExcluded ? 'Excluded from site' : c.isCompleted ? 'Completed ${formatDate(c.row['completed_on'])}' : 'Active')}'
      '${_row('SPI', '${formatScore(p.spi)} / 100')}${_row('Grade', p.grade.label)}'
      '${_row('Safety score', formatScore(p.safety))}${_row('Timeline score', formatScore(p.timeline))}'
      '${_row('Resources score', formatScore(p.resources))}${_row('Red Card strikes', '${p.strikes} of 3')}'
      '${_row('Progress, actual / planned', '${p.actual == null ? '-' : '${formatScore(p.actual)}%'} / ${formatScore(p.planned)}%')}'
      '${_row('Manpower, latest / quota', '${p.manpower ?? '-'} / ${c.requiredManpower}')}'
      '${_row('Machinery, latest / quota', '${p.machinery ?? '-'} / ${c.requiredMachinery}')}'
      '${_row('Outstanding actions', '${p.openActions} (${p.overdueActions} overdue)')}</table>'
      '${_list('Inspections: ${inspections.where((r) => r['passed'] == true).length} of ${inspections.length} passed', inspections.map((r) => '${r['passed'] == true ? 'Passed' : 'Failed'} ${record(r)}'))}'
      '${_list('Worker safety passports', c.workers.map((w) => '${w.name} (${w.id}): ${w.induction == null ? 'no induction' : 'inducted, ${expiryLabel(w.induction!)}'}, '
          '${w.training.length} training, ${w.violations} NCRs${w.hasRedCard ? ', Red Card' : ''}'))}'
      '${_list('NCRs', safety.where((r) => r['kind'] == 'ncr').map(record))}'
      '${_list('Red Cards', safety.where((r) => r['kind'] == 'red_card').map(record))}'
      '${_list('Timeline memos', c.rows('memos').map((m) => '${m['stage']} issued ${formatDate(m['issued_on'])}: ${m['response'] ?? 'no reply'}'))}'
      '${_list('Improvement plans', c.rows('plans').map((x) => 'Opened ${formatDate(x['opened_on'])} at SPI ${x['start_spi']}, '
          '${x['closed_on'] == null ? 'still open' : 'closed ${formatDate(x['closed_on'])}'}'))}'
      '${_list('SPI history', c.rows('history').map((h) => '${formatDate(h['date'])}: ${h['spi'] ?? '-'} (${SpiGrade.fromDb(h['grade'] as String?).label})'))}'
      '');
}

String statusLabel(DbRow record) => switch (record['status']) {
      'open' => 'Action needed by ${formatDate(record['due_date'])}',
      'action_submitted' => 'Waiting for follow-up inspection',
      _ => 'Closed',
    };
