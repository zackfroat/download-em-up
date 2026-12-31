import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';

enum ProjectStatus {
  planning('planning', 'Planning', AppColors.textMuted),
  active('active', 'Active', AppColors.successGreen),
  onHold('on_hold', 'On Hold', Color(0xFFD97706)),
  completed('completed', 'Completed', Color(0xFF64748B));

  const ProjectStatus(this.dbValue, this.label, this.color);

  final String dbValue;
  final String label;
  final Color color;

  static ProjectStatus fromDb(String? value) => ProjectStatus.values.firstWhere(
        (s) => s.dbValue == value,
        orElse: () => ProjectStatus.planning,
      );
}

/// A construction project that staff are assigned to.
class Project {
  /// Empty until the project has been saved.
  final String id;
  final String code;
  final String name;
  final String? client;
  final String? location;
  final DateTime? startDate;
  final DateTime? endDate;
  final ProjectStatus status;

  const Project({
    this.id = '',
    required this.code,
    required this.name,
    this.client,
    this.location,
    this.startDate,
    this.endDate,
    this.status = ProjectStatus.planning,
  });

  bool get isNew => id.isEmpty;

  Project withId(String newId) => Project(
        id: newId,
        code: code,
        name: name,
        client: client,
        location: location,
        startDate: startDate,
        endDate: endDate,
        status: status,
      );

  factory Project.fromMap(Map<String, dynamic> map) => Project(
        id: map['id'] as String,
        code: map['code'] as String,
        name: map['name'] as String,
        client: map['client'] as String?,
        location: map['location'] as String?,
        startDate: _parseDate(map['start_date']),
        endDate: _parseDate(map['end_date']),
        status: ProjectStatus.fromDb(map['status'] as String?),
      );

  /// Editable columns only; the database sets the rest.
  Map<String, dynamic> toMap() => {
        'code': code,
        'name': name,
        'client': client,
        'location': location,
        'start_date': _formatDate(startDate),
        'end_date': _formatDate(endDate),
        'status': status.dbValue,
      };

  static DateTime? _parseDate(Object? value) =>
      value == null ? null : DateTime.parse(value as String);

  static String? _formatDate(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
