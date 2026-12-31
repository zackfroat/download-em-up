import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow;

/// Money is kept in whole sen, so adding claims never loses a sen.
int toSen(Object? ringgit) => ((ringgit is String ? num.parse(ringgit) : ringgit as num? ?? 0) * 100).round();

/// "RM 1,234.50", or "-RM 20.00".
String formatRm(int sen) {
  final ringgit = (sen.abs() ~/ 100).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  return '${sen < 0 ? '-' : ''}RM $ringgit.${(sen.abs() % 100).toString().padLeft(2, '0')}';
}

const monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

enum ClaimStatus {
  pendingReceipt('pending_receipt', 'Pending Receipt', Color(0xFFB45309)),
  pendingFinance('pending_finance', 'Pending Finance', AppColors.inProgress),
  verified('verified', 'Verified', AppColors.successGreen),
  rejected('rejected', 'Rejected', Color(0xFFDC2626));

  const ClaimStatus(this.dbValue, this.label, this.color);

  final String dbValue;
  final String label;
  final Color color;

  bool get isWaiting => this == pendingReceipt || this == pendingFinance;

  static ClaimStatus fromDb(Object? value) => values.firstWhere((s) => s.dbValue == value);
}

class ClaimCategory {
  final int id;
  final String name;
  final List<({int id, String name})> subcategories;

  ClaimCategory.fromMap(DbRow row)
      : id = row['id'] as int,
        name = row['name'] as String,
        subcategories = [
          for (final s in row['subcategories'] as List) (id: s['id'] as int, name: s['name'] as String),
        ];
}

class Claim {
  final DbRow row;

  const Claim(this.row);

  String get id => row['id'] as String;
  String get number => 'CLM-${row['claim_no'].toString().padLeft(5, '0')}';
  String get projectId => row['project_id'] as String;
  String get project => row['project'] as String;
  int get categoryId => row['category_id'] as int;
  int get subcategoryId => row['subcategory_id'] as int;
  String get category => row['category'] as String;
  String get subcategory => row['subcategory'] as String;
  String get description => row['description'] as String;
  DateTime get date => DateTime.parse(row['claim_date'] as String);
  String get claimant => row['claimant_name'] as String;
  int get sen => toSen(row['amount']);
  String get receiptPath => row['receipt_path'] as String;
  String get receiptName => row['receipt_name'] as String;
  ClaimStatus get status => ClaimStatus.fromDb(row['status']);
  bool get isMine => row['is_mine'] as bool;
  String? get financeNote => row['finance_note'] as String?;

  /// Numbers of other claims with the same date, amount and subcategory.
  List<int> get similar => ((row['similar'] as List?) ?? const []).cast<int>();

  bool get canEdit => isMine && (status == ClaimStatus.pendingReceipt || status == ClaimStatus.rejected);

  // Three views of the one status, so they can never disagree.
  String get approvalLabel => switch (status) {
        ClaimStatus.verified => 'Approved',
        ClaimStatus.rejected => 'Rejected',
        _ => 'Pending',
      };
  String get financeLabel => switch (status) {
        ClaimStatus.verified => 'Verified',
        ClaimStatus.rejected => 'Rejected',
        ClaimStatus.pendingFinance => 'Pending Finance',
        ClaimStatus.pendingReceipt => 'Waiting for paper receipt',
      };
  bool get hasHardcopy => row['receipt_received_at'] != null;
}

/// Claims with the same month, project, subcategory and status, added up.
typedef ClaimTotal = ({int month, String projectId, int categoryId, int subcategoryId, ClaimStatus status, int count, int sen});

/// The figures of one month when they were worked out.
class MonthFigures {
  final int? allocation;
  final int verified;
  final int outstandingCount;
  final int outstanding;
  final List<({String name, int sen})> categories;

  MonthFigures.fromMap(DbRow m)
      : allocation = m['allocation'] == null ? null : toSen(m['allocation']),
        verified = toSen(m['verified']),
        outstandingCount = m['outstanding_count'] as int,
        outstanding = toSen(m['outstanding_amount']),
        categories = [
          for (final c in m['categories'] as List) (name: c['name'] as String, sen: toSen(c['amount'])),
        ];

  int? get variance => allocation == null ? null : allocation! - verified;
}

class MonthlyReview {
  final DbRow row;
  final MonthFigures figures;

  /// The same month worked out today.
  final MonthFigures current;

  MonthlyReview(this.row)
      : figures = MonthFigures.fromMap(row['figures'] as DbRow),
        current = MonthFigures.fromMap(row['current'] as DbRow);

  int get month => DateTime.parse(row['month'] as String).month;
  String? get projectId => row['project_id'] as String?;
  String get projectName => row['project'] as String? ?? 'All projects';
  String get remarks => row['remarks'] as String;
  String? get unusual => row['unusual'] as String?;
  String? get correctiveActions => row['corrective_actions'] as String?;
  String get reviewedBy => row['reviewed_by'] as String;
  bool get hasChanged => figures.verified != current.verified || figures.allocation != current.allocation;
}

/// A year of claims, budgets and reviews. Every graph and total uses [spent],
/// which counts verified claims only.
class BudgetYear {
  final int year;
  final List<ClaimTotal> totals;
  final List<({int month, String projectId, int sen})> budgets;
  final List<MonthlyReview> reviews;

  BudgetYear.fromMap(this.year, DbRow map)
      : totals = [
          for (final t in map['totals'] as List)
            (
              month: t['month'] as int,
              projectId: t['project_id'] as String,
              categoryId: t['category_id'] as int,
              subcategoryId: t['subcategory_id'] as int,
              status: ClaimStatus.fromDb(t['status']),
              count: t['count'] as int,
              sen: toSen(t['amount']),
            ),
        ],
        budgets = [
          for (final b in map['budgets'] as List)
            (month: b['month'] as int, projectId: b['project_id'] as String, sen: toSen(b['amount'])),
        ],
        reviews = [for (final r in map['reviews'] as List) MonthlyReview(r as DbRow)];

  Iterable<ClaimTotal> where({int? month, String? project, int? category, int? subcategory}) => totals.where((t) =>
      (month == null || t.month == month) &&
      (project == null || t.projectId == project) &&
      (category == null || t.categoryId == category) &&
      (subcategory == null || t.subcategoryId == subcategory));

  int spent({int? month, String? project, int? category, int? subcategory}) =>
      where(month: month, project: project, category: category, subcategory: subcategory)
          .where((t) => t.status == ClaimStatus.verified)
          .fold(0, (sum, t) => sum + t.sen);

  /// Null when no budget has been set, which is not the same as RM 0.
  int? allocation({int? month, String? project}) {
    final set = budgets.where((b) => (month == null || b.month == month) && (project == null || b.projectId == project));
    return set.isEmpty ? null : set.fold<int>(0, (sum, b) => sum + b.sen);
  }

  int? remaining({int? month, String? project}) {
    final budget = allocation(month: month, project: project);
    return budget == null ? null : budget - spent(month: month, project: project);
  }

  /// Percent of the budget spent; null without a budget above zero.
  double? utilisation({int? month, String? project}) {
    final budget = allocation(month: month, project: project);
    return budget == null || budget == 0 ? null : spent(month: month, project: project) / budget * 100;
  }

  /// Spending that no budget covers makes the remaining budget misleading.
  /// Counts the project-months with verified spending and no budget.
  int unbudgeted({int? month, String? project}) => {
        for (final t in where(month: month, project: project))
          if (t.status == ClaimStatus.verified && !budgets.any((b) => b.month == t.month && b.projectId == t.projectId))
            (t.month, t.projectId),
      }.length;

  /// Highest and lowest among months with verified spending.
  ({int highest, int lowest})? extremes({String? project}) {
    final months = [for (var m = 1; m <= 12; m++) if (spent(month: m, project: project) > 0) m];
    if (months.isEmpty) return null;
    months.sort((a, b) => spent(month: b, project: project).compareTo(spent(month: a, project: project)));
    return (highest: months.first, lowest: months.last);
  }

  MonthlyReview? review(int month, String? project) =>
      reviews.where((r) => r.month == month && r.projectId == project).firstOrNull;
}

String formatPercent(double? value) => value == null ? '-' : '${value.toStringAsFixed(1)}%';
