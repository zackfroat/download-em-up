import 'dart:convert';
import '../models/subcontractor.dart';

/// The performance summary as a printable web page.
String buildSummaryReport(SubcontractorContract c, String projectName) {
  String esc(Object? v) => const HtmlEscape().convert('${v ?? '-'}');
  String row(String label, Object? value) => '<tr><th>${esc(label)}</th><td>${esc(value)}</td></tr>';
  String list(String title, Iterable<String> items) =>
      '<h2>${esc(title)}</h2>${items.isEmpty ? '<p>None</p>' : '<ul>${items.map((i) => '<li>${esc(i)}</li>').join()}</ul>'}';

  final p = c.performance;
  final safety = c.rows('safety_records').where((r) => r['voided_at'] == null);
  String record(DbRow r) => '${formatDate(r['record_date'])}: ${r['details']}'
      '${r['worker_name'] == null ? '' : ' (${r['worker_name']})'}${r['status'] == null ? '' : ' - ${statusLabel(r)}'}';

  return '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">'
      '<title>${esc(c.companyName)} - Performance Summary</title><style>'
      'body{font-family:sans-serif;max-width:760px;margin:32px auto;padding:0 16px;color:#1e293b}'
      'table{border-collapse:collapse;width:100%}th,td{border:1px solid #cbd5e1;padding:7px;text-align:left}th{width:45%}'
      '</style></head><body><h1>Subcontractor Performance Summary</h1><table>'
      '${row('Company', c.companyName)}${row('Trade', c.trade)}${row('Project', projectName)}'
      '${row('Contract', c.contractNumber)}${row('Period', '${formatDate(c.startDate)} to ${formatDate(c.completionDate)}')}'
      '${row('Status', p.isExcluded ? 'Excluded from site' : c.isCompleted ? 'Completed ${formatDate(c.row['completed_on'])}' : 'Active')}'
      '${row('SPI', '${formatScore(p.spi)} / 100')}${row('Grade', p.grade.label)}'
      '${row('Safety score', formatScore(p.safety))}${row('Timeline score', formatScore(p.timeline))}'
      '${row('Resources score', formatScore(p.resources))}${row('Red Card strikes', '${p.strikes} of 3')}'
      '${row('Progress, actual / planned', '${p.actual == null ? '-' : '${formatScore(p.actual)}%'} / ${formatScore(p.planned)}%')}'
      '${row('Manpower, latest / quota', '${p.manpower ?? '-'} / ${c.requiredManpower}')}'
      '${row('Machinery, latest / quota', '${p.machinery ?? '-'} / ${c.requiredMachinery}')}'
      '${row('Outstanding actions', '${p.openActions} (${p.overdueActions} overdue)')}</table>'
      '${list('NCRs', safety.where((r) => r['kind'] == 'ncr').map(record))}'
      '${list('Red Cards', safety.where((r) => r['kind'] == 'red_card').map(record))}'
      '${list('Timeline memos', c.rows('memos').map((m) => '${m['stage']} issued ${formatDate(m['issued_on'])}: ${m['response'] ?? 'no reply'}'))}'
      '${list('Improvement plans', c.rows('plans').map((x) => 'Opened ${formatDate(x['opened_on'])} at SPI ${x['start_spi']}, '
          '${x['closed_on'] == null ? 'still open' : 'closed ${formatDate(x['closed_on'])}'}'))}'
      '${list('SPI history', c.rows('history').map((h) => '${formatDate(h['date'])}: ${h['spi'] ?? '-'} (${SpiGrade.fromDb(h['grade'] as String?).label})'))}'
      '<p>Generated ${formatDate(DateTime.now())} by InsideTeam.</p></body></html>';
}

String statusLabel(DbRow record) => switch (record['status']) {
      'open' => 'Action needed by ${formatDate(record['due_date'])}',
      'action_submitted' => 'Waiting for follow-up inspection',
      _ => 'Closed',
    };
