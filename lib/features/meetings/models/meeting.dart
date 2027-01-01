import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow;

enum MeetingType {
  weekly('Weekly'),
  monthly('Monthly'),
  technical('Technical'),
  other('Other');

  const MeetingType(this.label);

  final String label;
}

enum ActionPriority {
  low('Low', AppColors.textMuted),
  medium('Medium', Color(0xFFB45309)),
  high('High', Color(0xFFDC2626));

  const ActionPriority(this.label, this.color);

  final String label;
  final Color color;
}

enum ActionStatus {
  pending('pending', 'Pending', Color(0xFFB45309)),
  inProgress('in_progress', 'In Progress', AppColors.inProgress),
  completed('completed', 'Completed', AppColors.successGreen);

  const ActionStatus(this.dbValue, this.label, this.color);

  final String dbValue;
  final String label;
  final Color color;
}

/// Worked out from the action items, so it can never disagree with them.
enum FollowUpStatus {
  none('No Action Items', AppColors.textMuted),
  pending('Pending', Color(0xFFB45309)),
  inProgress('In Progress', AppColors.inProgress),
  overdue('Overdue', Color(0xFFDC2626)),
  completed('Completed', AppColors.successGreen);

  const FollowUpStatus(this.label, this.color);

  final String label;
  final Color color;
}

class MeetingAction {
  final DbRow row;

  const MeetingAction(this.row);

  String get id => row['id'] as String;
  String get description => row['description'] as String;
  String get pic => row['pic'] as String;
  DateTime get dueOn => DateTime.parse(row['due_on'] as String);
  ActionPriority get priority => ActionPriority.values.byName(row['priority'] as String);
  ActionStatus get status => ActionStatus.values.firstWhere((s) => s.dbValue == row['status']);

  bool get isOutstanding => status != ActionStatus.completed;

  /// Overdue from the day after the target date.
  bool get isOverdue {
    final now = DateTime.now();
    return isOutstanding && dueOn.isBefore(DateTime(now.year, now.month, now.day));
  }
}

/// A row of meeting_list. meeting_detail adds the lists at the end.
class Meeting {
  final DbRow row;
  final List<MeetingAction> actions;

  Meeting(this.row) : actions = [for (final a in row['actions'] as List) MeetingAction(a as DbRow)];

  String get id => row['id'] as String;
  String get title => row['title'] as String;
  String get projectId => row['project_id'] as String;
  String get project => row['project'] as String;
  DateTime get date => DateTime.parse(row['meeting_date'] as String);
  MeetingType get type => MeetingType.values.byName(row['meeting_type'] as String);
  String get createdBy => row['created_by_name'] as String;
  bool get canDelete => row['can_delete'] as bool;
  int get documentCount => row['document_count'] as int;

  bool get isDistributed => row['distributed_on'] != null;
  String? get distributedOn => row['distributed_on'] as String?;
  String? get distributedTo => row['distributed_to'] as String?;

  Iterable<MeetingAction> get outstanding => actions.where((a) => a.isOutstanding);
  Iterable<MeetingAction> get overdue => actions.where((a) => a.isOverdue);

  FollowUpStatus get followUp {
    if (actions.isEmpty) return FollowUpStatus.none;
    if (outstanding.isEmpty) return FollowUpStatus.completed;
    if (overdue.isNotEmpty) return FollowUpStatus.overdue;
    return actions.every((a) => a.status == ActionStatus.pending) ? FollowUpStatus.pending : FollowUpStatus.inProgress;
  }

  List<DbRow> get points => _rows('points');
  List<DbRow> get decisions => _rows('decisions');
  List<DbRow> get documents => _rows('documents');
  List<String> get people => ((row['people'] ?? const <dynamic>[]) as List).cast<String>();

  List<DbRow> _rows(String key) => ((row[key] ?? const <dynamic>[]) as List).cast<DbRow>();
}

/// The figures on the Communication & Coordination dashboard.
class MeetingStats {
  final List<Meeting> meetings;

  const MeetingStats(this.meetings);

  Iterable<MeetingAction> get actions => meetings.expand((m) => m.actions);

  int get thisMonth {
    final now = DateTime.now();
    return meetings.where((m) => m.date.year == now.year && m.date.month == now.month).length;
  }

  int get distributed => meetings.where((m) => m.isDistributed).length;
  int get overdue => actions.where((a) => a.isOverdue).length;
  int count(ActionStatus status) => actions.where((a) => a.status == status).length;

  /// Null when there are no action items.
  double? get completion => actions.isEmpty ? null : count(ActionStatus.completed) / actions.length;
}
