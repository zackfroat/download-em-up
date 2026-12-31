import 'package:flutter/material.dart';
import '../models/subcontractor.dart';
import '../services/subcontractor_api.dart';
import 'record_form.dart';

/// Registers a company on [projectId], or edits [contract]. With
/// [existingCompany] only the contract details are asked for.
Future<bool> showContractForm(
  BuildContext context, {
  String? projectId,
  DbRow? existingCompany,
  SubcontractorContract? contract,
}) {
  final company = contract?.company;
  final row = contract?.row;
  return showRecordForm(
    context,
    title: contract != null
        ? 'Edit Subcontractor'
        : existingCompany != null
            ? 'Add ${existingCompany['company_name']}'
            : 'Register Subcontractor',
    note: contract == null ? 'Saving starts safety, timeline and resource tracking on this project.' : null,
    fields: [
      if (existingCompany == null) ...[
        FormFieldSpec('company_name', 'Company Name', initial: company?['company_name']),
        FormFieldSpec('trade', 'Trade', initial: company?['trade']),
        FormFieldSpec('registration_no', 'Registration No.', isRequired: false, initial: company?['registration_no']),
        FormFieldSpec('contact_person', 'Contact Person', isRequired: false, initial: company?['contact_person']),
        FormFieldSpec('phone', 'Phone', isRequired: false, initial: company?['phone']),
        FormFieldSpec('email', 'Email', isRequired: false, initial: company?['email']),
      ],
      FormFieldSpec('contract_number', 'Contract Number', initial: row?['contract_number']),
      FormFieldSpec('start_date', 'Start Date', type: FieldType.date, initial: row?['start_date']),
      FormFieldSpec('completion_date', 'Completion Date', type: FieldType.date, initial: row?['completion_date']),
      FormFieldSpec('required_manpower', 'Manpower Quota', type: FieldType.number, initial: row?['required_manpower']),
      FormFieldSpec('required_machinery', 'Machinery Quota', type: FieldType.number, initial: row?['required_machinery']),
    ],
    onSubmit: (values) => SubcontractorApi.rpc('sub_save', {
      'p': {
        ...values,
        'project_id': projectId,
        'subcontractor_id': existingCompany?['id'],
        'contract_id': contract?.id,
      },
    }),
  );
}

/// Admin form for the scoring formula and grade limits.
Future<bool> showSpiSettingsForm(BuildContext context, DbRow settings) {
  const labels = {
    'weight_safety': 'Safety weight %',
    'weight_timeline': 'Timeline weight %',
    'weight_resources': 'Resources weight %',
    'grade_a': 'Grade A from',
    'grade_b': 'Grade B from (below is Red Alert)',
    'window_days': 'Days a penalty counts',
    'points_ncr': 'Safety: points per NCR',
    'points_red_card': 'Safety: points per Red Card',
    'points_overdue': 'Safety: points per overdue action',
    'points_failed_inspection': 'Safety: points per failed inspection',
    'points_missed_campaign': 'Safety: points for no campaign in 31 days',
    'points_per_percent_behind': 'Timeline: points per 1% behind',
    'points_memo_4m': 'Timeline: points for 4M memo',
    'points_memo_2m': 'Timeline: points for 2M memo',
    'points_memo_1m': 'Timeline: points for 1M memo',
    'points_memo_no_reply': 'Timeline: points for no reply in 7 days',
  };
  return showRecordForm(
    context,
    title: 'SPI Scoring',
    note: 'Applies to every project. The three weights must total 100. Completed contracts keep their final score.',
    fields: [
      for (final e in labels.entries) FormFieldSpec(e.key, e.value, type: FieldType.number, initial: settings[e.key]),
    ],
    onSubmit: (values) => SubcontractorApi.rpc('sub_save_settings', {'p': values}),
  );
}
