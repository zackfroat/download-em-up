import 'package:flutter/material.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow;
import '../../subcontractors/widgets/record_form.dart';
import '../models/stub_record.dart';
import '../services/stub_api.dart';

List<FormFieldSpec> _values([DbRow? row]) => [
      for (final k in ['a1', 'a2', 'b1'])
        FormFieldSpec(k, '${k.toUpperCase()} (mm)', type: FieldType.number, initial: row?[k]),
    ];

FormFieldSpec _height(Map<Object, String> options, [Object? initial]) => FormFieldSpec(
      'dimension_id',
      'Tower Height',
      type: FieldType.choice,
      options: options,
      initial: options.containsKey(initial) ? initial : null,
    );

/// Starts the record of a tower. The forms return true once saved.
Future<bool> showStartForm(BuildContext context, DbRow drawing) => showRecordForm(
      context,
      title: 'New Stub Record',
      note: 'Enter the values you set in the theodolite. A Supervisor checks them against ${drawing['file_name']}.',
      submitLabel: 'Send to Supervisor',
      fields: [
        const FormFieldSpec('tower_ref', 'Tower No. or Location', maxLength: 80),
        _height(heightOptions(drawing['dimensions'] as List)),
        ..._values(),
      ],
      onSubmit: (v) => StubApi.rpc('stub_start', {
        'p': {...v, 'drawing_id': drawing['id']},
      }),
    );

/// The old values are left out, so they are read from the theodolite again.
Future<bool> showSettingForm(BuildContext context, StubRecord r) => showRecordForm(
      context,
      title: 'Enter Setting Again',
      note: 'Read the values from the approved drawing and the theodolite again. A Supervisor has to check them before concreting.',
      submitLabel: 'Send to Supervisor',
      fields: [_height(r.heights, r.setting.row['dimension_id']), ..._values()],
      onSubmit: (v) => StubApi.rpc('stub_enter_setting', {'p_record': r.id, 'p': v}),
    );

Future<bool> showReasonForm(BuildContext context, String title, Future<void> Function(String reason) onSubmit) => showRecordForm(
      context,
      title: title,
      submitLabel: 'Send Back',
      fields: const [FormFieldSpec('reason', 'What has to be corrected', type: FieldType.multiline, maxLength: 1000)],
      onSubmit: (v) => onSubmit(v['reason'] as String),
    );

Future<bool> showConcretingForm(BuildContext context, StubRecord r) => showRecordForm(
      context,
      title: 'Record Concreting',
      note: 'The stub setting cannot be changed after this.',
      fields: [
        FormFieldSpec('p_date', 'Concreting Date', type: FieldType.date, initial: isoDate(DateTime.now())),
        const FormFieldSpec('p_batch', 'Concrete Batch No.', isRequired: false, maxLength: 80),
      ],
      onSubmit: (v) => StubApi.rpc('stub_concrete', {...v, 'p_record': r.id}),
    );

Future<bool> showInspectionForm(BuildContext context, StubRecord r) => showRecordForm(
      context,
      title: 'Final Inspection',
      note: 'The limit for this project is ${r.limitMm} mm.',
      fields: [
        FormFieldSpec('p_date', 'Inspection Date', type: FieldType.date, initial: isoDate(DateTime.now())),
        const FormFieldSpec('p_plumbness', 'Measured Plumbness (mm)', type: FieldType.decimal),
        const FormFieldSpec('p_notes', 'Notes', type: FieldType.multiline, isRequired: false, maxLength: 1000),
      ],
      onSubmit: (v) => StubApi.rpc('stub_inspect', {...v, 'p_record': r.id}),
    );

Future<bool> showLimitForm(BuildContext context, String projectId, num? limit) => showRecordForm(
      context,
      title: 'Plumbness Limit',
      note: 'Use the limit from your engineer or the project specification. Inspections already recorded keep the limit they were checked against.',
      fields: [FormFieldSpec('p_limit', 'Largest Allowed Plumbness (mm)', type: FieldType.decimal, initial: limit?.toString())],
      onSubmit: (v) => StubApi.rpc('stub_set_limit', {...v, 'p_project': projectId}),
    );

Future<bool> showDimensionForm(BuildContext context, DbRow drawing, [DbRow? row]) => showRecordForm(
      context,
      title: row == null ? 'Add Tower Height' : 'Edit Tower Height',
      note: 'Copy the row from the table on ${drawing['file_name']}. Every stub setting is checked against these values.',
      fields: [
        FormFieldSpec('tower_height', 'Tower Height, such as 23RT+0m', initial: row?['tower_height'], maxLength: 40),
        ..._values(row),
      ],
      onSubmit: (v) => StubApi.rpc('stub_save_dimension', {
        'p_drawing': drawing['id'],
        'p': {...v, 'id': row?['id']},
      }),
    );

/// Asks before doing something that cannot be undone.
Future<bool> confirmStub(BuildContext context, String title, String text, String button) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: Text(button)),
        ],
      ),
    ) ??
    false;
