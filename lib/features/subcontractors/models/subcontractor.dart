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

  /// Record lists; filled in only when the contract is opened.
  List<DbRow> rows(String key) => ((row[key] as List?) ?? const []).cast<DbRow>();

  /// When the 4, 2 or 1 month memo becomes due.
  DateTime memoDue(int monthsBefore) {
    final end = completionDate;
    final lastDay = DateTime(end.year, end.month - monthsBefore + 1, 0).day;
    return DateTime(end.year, end.month - monthsBefore, end.day < lastDay ? end.day : lastDay);
  }
}

String formatScore(double? score) => score == null ? '-' : score.toStringAsFixed(1);

/// Accepts a DateTime or a database date.
String formatDate(Object? value) {
  if (value == null) return '-';
  final d = value is DateTime ? value : DateTime.parse(value as String).toLocal();
  return '${d.day}/${d.month}/${d.year}';
}
