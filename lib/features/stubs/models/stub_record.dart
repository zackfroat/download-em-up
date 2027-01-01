import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow;

/// Where a stub record is in the flowchart. The names match the database.
enum StubStage {
  verifying('Waiting for Supervisor', AppColors.inProgress),
  setting('Correction needed', Color(0xFFDC2626)),
  concreting('Ready for concreting', AppColors.brand),
  inspection('Final inspection', AppColors.brand),
  records('Upload records', AppColors.brand),
  approval('Waiting for final approval', AppColors.inProgress),
  completed('Completed', AppColors.successGreen);

  const StubStage(this.label, this.color);
  final String label;
  final Color color;
}

/// The stub setting of one tower, as the database returns it.
class StubRecord {
  final DbRow row;

  const StubRecord(this.row);

  String get id => row['id'] as String;
  String get towerRef => row['tower_ref'] as String;
  String get drawingName => row['drawing_name'] as String;
  StubStage get stage => StubStage.values.byName(row['stage'] as String);

  /// The values entered last.
  StubSetting get setting => StubSetting(row['setting'] as DbRow);

  // Only filled in by stub_detail.
  num? get limitMm => row['limit_mm'] as num?;
  bool get canVerify => row['can_verify'] == true;
  bool get canApprove => row['can_approve'] == true;
  bool get canDelete => row['can_delete'] == true;
  Map<Object, String> get heights => heightOptions(row['heights'] as List);
  List<StubSetting> get settings => [for (final s in row['settings'] as List) StubSetting(s as DbRow)];
  List<DbRow> get inspections => (row['inspections'] as List).cast<DbRow>();
  List<DbRow> get files => (row['files'] as List).cast<DbRow>();
}

/// A1, A2 and B1 as entered once, and the Supervisor's answer.
class StubSetting {
  final DbRow row;

  const StubSetting(this.row);

  String get id => row['id'] as String;
  String get towerHeight => row['tower_height'] as String;

  /// Null until a Supervisor has checked it.
  bool? get verified => row['verified'] as bool?;

  /// The values that differ from the drawing, such as B1.
  List<String> get wrong => (row['wrong'] as List).cast<String>();

  /// The drawing's table was corrected after these values were entered.
  bool get drawingChanged => row['drawing_changed'] == true;

  /// The drawing's own values. Null for staff, who read them from the drawing.
  DbRow? get drawing => row['drawing'] as DbRow?;
}

Map<Object, String> heightOptions(List<dynamic> dimensions) =>
    {for (final d in dimensions.cast<DbRow>()) d['id'] as String: d['tower_height'] as String};
