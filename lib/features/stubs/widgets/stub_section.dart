import 'dart:math';
import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../meetings/widgets/meeting_lists.dart' show TapCard, itemTitle;
import '../../projects/services/project_repository.dart';
import '../../projects/services/project_service.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow, formatDate;
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/stub_record.dart';
import '../screens/stub_detail_screen.dart';
import '../services/stub_api.dart';
import 'stub_forms.dart';

/// Stub setting records of the current job, and for admins the drawing tables
/// and the plumbness limit they are checked against.
class StubSection extends StatelessWidget {
  /// A new number loads the records again.
  final int version;

  const StubSection({super.key, this.version = 0});

  @override
  Widget build(BuildContext context) {
    final service = ProjectService();
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final project = service.selected;
        return project == null
            ? const SizedBox.shrink()
            : _StubRecords(key: ValueKey(project.id), projectId: project.id, version: version);
      },
    );
  }
}

class _StubRecords extends StatefulWidget {
  final String projectId;
  final int version;

  const _StubRecords({super.key, required this.projectId, required this.version});

  @override
  State<_StubRecords> createState() => _StubRecordsState();
}

class _StubRecordsState extends State<_StubRecords> {
  DbRow? _data;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_StubRecords old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    DbRow? loaded;
    String? error;
    try {
      loaded = await StubApi.overview(widget.projectId);
    } on ProjectException catch (e) {
      error = e.message;
    }
    if (!mounted || request != _request) return;
    setState(() {
      _data = loaded ?? _data;
      _error = error;
    });
  }

  Future<void> _reloadIf(Future<bool> saved) async {
    if (await saved && mounted) await _load();
  }

  Future<void> _start(List<DbRow> drawings) async {
    var drawing = drawings.first;
    if (drawings.length > 1) {
      final chosen = await showDialog<DbRow>(
        context: context,
        builder: (context) => SimpleDialog(
          backgroundColor: Colors.white,
          title: const Text('Which drawing?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          children: [
            for (final d in drawings)
              SimpleDialogOption(onPressed: () => Navigator.pop(context, d), child: Text(d['file_name'] as String)),
          ],
        ),
      );
      if (chosen == null || !mounted) return;
      drawing = chosen;
    }
    await _reloadIf(showStartForm(context, drawing));
  }

  Future<void> _deleteHeight(DbRow row) async {
    if (!await confirmStub(context, 'Delete this tower height?', '${row['tower_height']} will be removed from the drawing table.', 'Delete')) {
      return;
    }
    try {
      await StubApi.rpc('stub_delete_dimension', {'p_dimension': row['id']});
      await _load();
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _open(StubRecord r) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => StubDetailScreen(recordId: r.id)));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) {
      return _error == null
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
          : SubNotice(_error!, action: TextButton(onPressed: _load, child: const Text('Try Again')));
    }
    final isAdmin = data['is_admin'] == true;
    final drawings = (data['drawings'] as List).cast<DbRow>();
    final ready = [for (final d in drawings) if ((d['dimensions'] as List).isNotEmpty) d];
    final records = [for (final r in data['records'] as List) StubRecord(r as DbRow)];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_error != null) SubNotice(_error!, action: TextButton(onPressed: _load, child: const Text('Reload'))),
      if (isAdmin) _setup(drawings, data['limit_mm'] as num?),
      SubCard(title: 'Stub Setting Records', children: [
        if (ready.isEmpty)
          Text(
            isAdmin
                ? 'Approve a drawing and add its tower heights to start.'
                : drawings.isEmpty
                    ? 'To start a record, open the approved drawing with its access code above.'
                    : 'An admin has to add the drawing\'s A1, A2 and B1 table before you can start.',
            style: subMuted,
          ),
        Wrap(spacing: 10, runSpacing: 6, children: [
          if (ready.isNotEmpty)
            ElevatedButton.icon(
              onPressed: () => _start(ready),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('New Stub Record'),
            ),
          TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('Reload')),
        ]),
        if (records.isEmpty) const Text('No stub records in this job yet.', style: subMuted),
      ]),
      for (final r in records)
        TapCard(onTap: () => _open(r), children: [
          SubBadge(r.stage.label, r.stage.color),
          const SizedBox(height: 6),
          Text('${r.towerRef} · ${r.setting.towerHeight}', style: itemTitle),
          Text('${r.drawingName} · Started ${formatDate(r.row['created_at'])} by ${r.row['created_by_name']}', style: subMuted),
        ]),
    ]);
  }

  Widget _setup(List<DbRow> drawings, num? limit) => SubCard(title: 'Stub Setup (Admin)', children: [
        Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(limit == null ? 'Plumbness limit: not set, so no final inspection can be recorded.' : 'Plumbness limit: $limit mm'),
          TextButton(
            onPressed: () => _reloadIf(showLimitForm(context, widget.projectId, limit)),
            child: Text(limit == null ? 'Set Limit' : 'Change Limit'),
          ),
        ]),
        for (final d in drawings) ...[
          const Divider(color: AppColors.borderLight),
          Text(d['file_name'] as String, style: itemTitle),
          for (final x in (d['dimensions'] as List).cast<DbRow>()) _dimension(d, x),
          TextButton.icon(
            onPressed: () => _reloadIf(showDimensionForm(context, d)),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add Tower Height'),
          ),
        ],
      ]);

  Widget _dimension(DbRow drawing, DbRow x) {
    // On a square tower the diagonal is the side times the square root of 2.
    final isSquare = ((x['a2'] as int) - (x['a1'] as int) * sqrt2).abs() <= 2;
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${x['tower_height']}: A1 ${x['a1']}, A2 ${x['a2']}, B1 ${x['b1']} mm'),
          if (!isSquare)
            const Text(
              'A2 is not the diagonal of a square with side A1. Check both against the drawing.',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.inProgress),
            ),
        ]),
      ),
      IconButton(
        tooltip: 'Edit ${x['tower_height']}',
        icon: const Icon(Icons.edit_outlined, size: 18),
        onPressed: () => _reloadIf(showDimensionForm(context, drawing, x)),
      ),
      IconButton(
        tooltip: 'Delete ${x['tower_height']}',
        icon: const Icon(Icons.delete_outline_rounded, size: 18),
        onPressed: () => _deleteHeight(x),
      ),
    ]);
  }
}
