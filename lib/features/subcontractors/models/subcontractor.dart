import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';

typedef DbRow = Map<String, dynamic>;

enum SpiGrade {
  a('A', 'Grade A - Preferred Partner', AppColors.successGreen),
  b('B', 'Grade B - Active Partner', AppColors.inProgress),
  red('red', 'Red Alert - Intervention', Color(0xFFDC2626)),
  unrated('unrated', 'Not rated yet', Color(0xFF64748B));

  const SpiGrade(this.dbValue, this.label, this.color);

  final String dbValue;
  final String label;
  final Color color;

  static SpiGrade fromDb(String? value) =>
      values.firstWhere((g) => g.dbValue == value, orElse: () => unrated);
}

/// Scores calculated by the database (private.spi in 0003_subcontractors.sql).
/// A score is null until its track has a record.
class Performance {
  final double? spi;
  final SpiGrade grade;
  final bool isExcluded;
  final int strikes;
  final double? safety;
  final double? timeline;
  final double? resources;
  final int ncrs;
  final int openActions;
  final int overdueActions;
  final bool isCampaignMissed;
  final double planned;
  final double? actual;
  final int? manpower;
  final int? machinery;

  Performance.fromMap(DbRow map)
      : spi = _double(map['spi']),
        grade = SpiGrade.fromDb(map['grade'] as String?),
        isExcluded = map['excluded'] as bool,
        strikes = map['strikes'] as int,
        safety = _double(map['safety']),
        timeline = _double(map['timeline']),
        resources = _double(map['resources']),
        ncrs = map['ncrs'] as int,
        openActions = map['open_actions'] as int,
        overdueActions = map['overdue_actions'] as int,
        isCampaignMissed = map['campaign_missed'] as bool,
        planned = _double(map['planned'])!,
        actual = _double(map['actual']),
        manpower = map['manpower'] as int?,
        machinery = map['machinery'] as int?;

  bool get isBehind => actual != null && actual! < planned;

  static double? _double(Object? value) => (value as num?)?.toDouble();
}

/// A subcontractor's contract on one project.
class SubcontractorContract {
  /// The database row, used to prefill the edit form.
  final DbRow row;
  final DbRow company;
  final Performance performance;

  SubcontractorContract.fromMap(this.row)
      : company = row['company'] as DbRow,
        performance = Performance.fromMap(row['performance'] as DbRow);

  String get id => row['id'] as String;
  String get companyName => company['company_name'] as String;
  String get trade => company['trade'] as String;
  String get contractNumber => row['contract_number'] as String;
  DateTime get startDate => DateTime.parse(row['start_date'] as String);
  DateTime get completionDate => DateTime.parse(row['completion_date'] as String);
  int get requiredManpower => row['required_manpower'] as int;
  int get requiredMachinery => row['required_machinery'] as int;
  bool get isCompleted => row['completed_on'] != null;
  bool get isInactive => company['inactive_on'] != null;
  String get projectName => row['project'] as String? ?? '';

  // Filled in on the dashboard and company profile.
  int get openNcrs => row['open_ncrs'] as int? ?? 0;
  int get inspectionsPassed => row['inspections_passed'] as int? ?? 0;
  int get inspectionsFailed => row['inspections_failed'] as int? ?? 0;

  /// Memos (4, 2 or 1 months) that can be issued now and have not been.
  List<int> get memosDue {
    if (isCompleted) return const [];
    final issued = (row['memos_issued'] as List?) ?? [for (final m in rows('memos')) m['stage']];
    return [
      for (final m in const [4, 2, 1])
        if (!issued.contains('${m}M') && !DateTime.now().isBefore(memoDue(m))) m,
    ];
  }

  /// One passport per worker, from their inductions, training and violations.
  List<WorkerPassport> get workers {
    final byId = <String, List<DbRow>>{};
    for (final r in rows('safety_records')) {
      final id = r['worker_id'] as String?;
      if (id != null && r['voided_at'] == null) (byId[id.toLowerCase()] ??= []).add(r);
    }
    return [for (final records in byId.values) WorkerPassport(records)]..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Record lists; filled in only when the contract is opened.
  List<DbRow> rows(String key) => ((row[key] as List?) ?? const []).cast<DbRow>();

  /// When the 4, 2 or 1 month memo becomes due.
  DateTime memoDue(int monthsBefore) {
    final end = completionDate;
    final lastDay = DateTime(end.year, end.month - monthsBefore + 1, 0).day;
    return DateTime(end.year, end.month - monthsBefore, end.day < lastDay ? end.day : lastDay);
  }
}

/// A worker's safety record on one contract. [records] is newest first.
class WorkerPassport {
  final List<DbRow> records;

  WorkerPassport(this.records);

  Iterable<DbRow> _of(String kind) => records.where((r) => r['kind'] == kind);

  String get id => records.first['worker_id'] as String;
  String get name => records.map((r) => r['worker_name'] as String?).nonNulls.firstOrNull ?? id;
  DbRow? get induction => _of('induction').firstOrNull;
  List<DbRow> get training => _of('training').toList();
  int get violations => _of('ncr').length;
  bool get hasRedCard => _of('red_card').isNotEmpty;
}

const safetyKinds = {
  'induction': 'Induction',
  'training': 'Training',
  'campaign': 'Monthly Campaign',
  'inspection': 'Inspection',
  'hazard': 'Hazard',
  'ncr': 'NCR',
  'red_card': 'Red Card',
};

bool _isPast(Object? date) {
  if (date == null) return false;
  final now = DateTime.now();
  return DateTime.parse(date as String).isBefore(DateTime(now.year, now.month, now.day));
}

/// An open hazard or NCR past its fix-by date.
bool isOverdue(DbRow record) => record['status'] != 'closed' && _isPast(record['due_date']);

/// "expires 1/2/2027", "EXPIRED 1/2/2026", or "no expiry date".
String expiryLabel(DbRow record) => record['expires_on'] == null
    ? 'no expiry date'
    : '${_isPast(record['expires_on']) ? 'EXPIRED' : 'expires'} ${formatDate(record['expires_on'])}';

String formatScore(double? score) => score == null ? '-' : score.toStringAsFixed(1);

/// Accepts a DateTime or a database date.
String formatDate(Object? value) {
  if (value == null) return '-';
  final d = value is DateTime ? value : DateTime.parse(value as String).toLocal();
  return '${d.day}/${d.month}/${d.year}';
}
