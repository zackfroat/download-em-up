import 'package:flutter/material.dart';
import '../../projects/models/project.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow;
import '../../subcontractors/widgets/record_form.dart';
import '../models/meeting.dart';
import '../services/meeting_api.dart';

/// Creates a meeting, or changes [meeting]. Returns its id once saved.
Future<String?> showMeetingForm(
  BuildContext context, {
  required List<Project> projects,
  String? initialProject,
  Meeting? meeting,
}) async {
  String? id;
  await showRecordForm(
    context,
    title: meeting == null ? 'New Meeting' : 'Edit Meeting',
    note: meeting == null ? 'After saving, add the discussion points, decisions, action items and minutes.' : null,
    submitLabel: meeting == null ? 'Create Meeting' : 'Save',
    fields: [
      FormFieldSpec(
        'project_id',
        'Project Name',
        type: FieldType.choice,
        initial: projects.any((p) => p.id == (meeting?.projectId ?? initialProject)) ? meeting?.projectId ?? initialProject : null,
        options: {for (final p in projects) p.id: p.name},
      ),
      FormFieldSpec(
        'meeting_date',
        'Date of Meeting',
        type: FieldType.date,
        initial: meeting?.row['meeting_date'] ?? isoDate(DateTime.now()),
      ),
      FormFieldSpec('title', 'Meeting Title', initial: meeting?.title, maxLength: 200),
      FormFieldSpec(
        'meeting_type',
        'Meeting Type',
        type: FieldType.choice,
        initial: meeting?.type.name,
        options: {for (final t in MeetingType.values) t.name: t.label},
      ),
    ],
    onSubmit: (v) async => id = await MeetingApi.save({...v, 'id': meeting?.id}),
  );
  return id;
}

/// The forms below add an item to [meeting], or change [item]. They return
/// true once saved.
Future<bool> showPointForm(BuildContext context, Meeting meeting, [DbRow? item]) => _itemForm(
      context,
      meeting,
      'point',
      item,
      title: 'Discussion Point',
      fields: [
        FormFieldSpec('topic', 'Discussion Point', initial: item?['topic'], maxLength: 500),
        FormFieldSpec(
          'notes',
          'Notes or Explanation',
          type: FieldType.multiline,
          isRequired: false,
          initial: item?['notes'],
          maxLength: 4000,
        ),
      ],
    );

Future<bool> showDecisionForm(BuildContext context, Meeting meeting, [DbRow? item]) => _itemForm(
      context,
      meeting,
      'decision',
      item,
      title: 'Decision',
      fields: [
        FormFieldSpec('decision', 'Decision', type: FieldType.multiline, initial: item?['decision'], maxLength: 2000),
        if (meeting.points.isNotEmpty)
          FormFieldSpec(
            'point_ids',
            'Related Discussion Points',
            type: FieldType.multiChoice,
            isRequired: false,
            initial: item?['point_ids'],
            options: {for (final (i, p) in meeting.points.indexed) p['id'] as String: '${i + 1}. ${p['topic']}'},
          ),
      ],
    );

Future<bool> showActionForm(BuildContext context, Meeting meeting, [DbRow? item]) => _itemForm(
      context,
      meeting,
      'action',
      item,
      title: 'Action Item',
      fields: [
        FormFieldSpec('description', 'Action Description', type: FieldType.multiline, initial: item?['description'], maxLength: 1000),
        FormFieldSpec('pic', 'Person in Charge (PIC)', initial: item?['pic'], suggestions: meeting.people, maxLength: 150),
        FormFieldSpec('due_on', 'Target Completion Date', type: FieldType.date, initial: item?['due_on']),
        FormFieldSpec(
          'priority',
          'Priority',
          type: FieldType.choice,
          initial: item?['priority'] ?? ActionPriority.medium.name,
          options: {for (final p in ActionPriority.values) p.name: p.label},
        ),
        FormFieldSpec(
          'status',
          'Status',
          type: FieldType.choice,
          initial: item?['status'] ?? ActionStatus.pending.dbValue,
          options: {for (final s in ActionStatus.values) s.dbValue: s.label},
        ),
      ],
    );

Future<bool> _itemForm(
  BuildContext context,
  Meeting meeting,
  String kind,
  DbRow? item, {
  required String title,
  required List<FormFieldSpec> fields,
}) =>
    showRecordForm(
      context,
      title: item == null ? 'Add $title' : 'Edit $title',
      fields: fields,
      onSubmit: (v) => MeetingApi.saveItem(meeting.id, kind, {...v, 'id': item?['id']}),
    );

Future<bool> showDistributionForm(BuildContext context, Meeting meeting) => showRecordForm(
      context,
      title: 'Minutes Distribution',
      note: 'Record when the minutes were sent and who received them. This does not send them.',
      fields: [
        FormFieldSpec(
          'date',
          'Distribution Date',
          type: FieldType.date,
          initial: meeting.distributedOn ?? isoDate(DateTime.now()),
        ),
        FormFieldSpec(
          'to',
          'Distributed To',
          type: FieldType.multiline,
          isRequired: false,
          initial: meeting.distributedTo,
          maxLength: 1000,
        ),
      ],
      onSubmit: (v) => MeetingApi.rpc('meeting_set_distribution', {'p_meeting': meeting.id, 'p_date': v['date'], 'p_to': v['to']}),
    );
