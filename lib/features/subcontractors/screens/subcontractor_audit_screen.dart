import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../projects/services/project_repository.dart';
import '../models/subcontractor.dart';
import '../services/subcontractor_api.dart';
import '../widgets/sub_widgets.dart';

/// Who changed what, newest first. Admin only; the database checks this too.
class SubcontractorAuditScreen extends StatefulWidget {
  final String title;
  final String? projectId;
  final String? companyId;

  const SubcontractorAuditScreen({super.key, required this.title, this.projectId, this.companyId});

  @override
  State<SubcontractorAuditScreen> createState() => _SubcontractorAuditScreenState();
}

class _SubcontractorAuditScreenState extends State<SubcontractorAuditScreen> {
  List<DbRow>? _entries;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final entries = await SubcontractorApi.audit(projectId: widget.projectId, companyId: widget.companyId);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _error = null;
      });
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return Scaffold(
      backgroundColor: AppColors.offWhite,
      appBar: AppBar(backgroundColor: Colors.white, title: Text('Change History - ${widget.title}', overflow: TextOverflow.ellipsis)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          itemCount: (entries?.length ?? 0) + 1,
          itemBuilder: (context, i) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: i == 0 ? _header(entries) : _entry(entries![i - 1]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(List<DbRow>? entries) {
    if (_error != null) return SubNotice(_error!, action: TextButton(onPressed: _load, child: const Text('Try Again')));
    if (entries == null) return const Center(child: CircularProgressIndicator());
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        entries.isEmpty
            ? 'No changes recorded since the history was switched on.'
            : 'The latest ${entries.length} changes. Entries cannot be edited in the app.',
        style: subMuted,
      ),
    );
  }

  Widget _entry(DbRow e) {
    final at = DateTime.parse(e['changed_at'] as String).toLocal();
    final time = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    return SubCard(children: [
      Text(auditTitle(e), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.darkText)),
      Text(
        [
          '${formatDate(at)} $time by ${e['user_name'] ?? 'the database'}',
          ?e['company_name'],
          ?e['project'],
        ].join(' - '),
        style: subMuted,
      ),
      for (final line in auditLines(e)) Text(line, style: const TextStyle(fontSize: 13, height: 1.5)),
    ]);
  }
}

const _tables = {
  'subcontractors': 'Company',
  'subcontractor_contracts': 'Contract',
  'timeline_memos': 'Red Memo',
  'progress_updates': 'Progress',
  'resource_logs': 'Resources',
  'spi_settings': 'SPI scoring',
  'improvement_plans': 'Improvement plan',
  'improvement_actions': 'Improvement action',
};

String auditTitle(DbRow e) {
  final kind = ((e['new_values'] ?? e['old_values']) as DbRow?)?['kind'];
  final what = _tables[e['table_name']] ?? safetyKinds[kind] ?? 'Safety record';
  return '$what ${switch (e['action']) { 'INSERT' => 'added', 'DELETE' => 'deleted', _ => 'changed' }}';
}

/// "Required manpower: 10 → 1". IDs mean nothing to a reader, so they are left out.
List<String> auditLines(DbRow e) {
  final before = (e['old_values'] as DbRow?) ?? const {};
  final after = (e['new_values'] as DbRow?) ?? const {};
  final isUpdate = e['action'] == 'UPDATE';
  String show(Object? v) => switch (v) { null => 'empty', true => 'yes', false => 'no', _ => '$v' };
  bool isHidden(String key) =>
      key == 'id' || key == 'kind' || key.endsWith('_by') || key.endsWith('_at') || (key.endsWith('_id') && key != 'worker_id');
  String label(String key) {
    final words = key.replaceAll('_', ' ');
    return words[0].toUpperCase() + words.substring(1);
  }

  return [
    for (final key in {...before.keys, ...after.keys})
      if (!isHidden(key) && (isUpdate || (after[key] ?? before[key]) != null))
        isUpdate ? '${label(key)}: ${show(before[key])} → ${show(after[key])}' : '${label(key)}: ${show(after[key] ?? before[key])}',
  ];
}
