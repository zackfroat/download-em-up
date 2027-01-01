import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../auth/services/auth_service.dart';
import '../../budget/services/budget_api.dart';
import '../../budget/widgets/receipt_view.dart';
import '../../meetings/widgets/meeting_lists.dart' show itemTitle;
import '../../projects/services/project_repository.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow, formatDate;
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/stub_record.dart';
import '../services/stub_api.dart';
import '../widgets/stub_forms.dart';

/// One tower's stub setting: the next step, and everything recorded so far.
/// The database decides who can do what; this screen only hides the rest.
class StubDetailScreen extends StatefulWidget {
  final String recordId;

  const StubDetailScreen({super.key, required this.recordId});

  @override
  State<StubDetailScreen> createState() => _StubDetailScreenState();
}

class _StubDetailScreenState extends State<StubDetailScreen> {
  StubRecord? _record;
  String? _error;
  bool _busy = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    StubRecord? loaded;
    String? error;
    try {
      loaded = await StubApi.detail(widget.recordId);
    } on ProjectException catch (e) {
      error = e.message;
    }
    if (!mounted || request != _request) return;
    setState(() {
      _record = loaded ?? _record;
      _error = error;
    });
  }

  Future<void> _reloadIf(Future<bool> saved) async {
    if (await saved && mounted) await _load();
  }

  /// Runs one action at a time. Loads the record again when it returns true.
  Future<void> _run(Future<bool> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (await action() && mounted) await _load();
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'This device could not open or save the file.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Asks first, then calls [function] for this record.
  Future<void> _confirmAndCall(String title, String text, String button, String function, [DbRow params = const {}]) => _run(() async {
        if (!await confirmStub(context, title, text, button)) return false;
        await StubApi.rpc(function, {'p_record': widget.recordId, ...params});
        return true;
      });

  Future<void> _delete() => _run(() async {
        if (!await confirmStub(context, 'Delete this record?', 'The values entered for ${_record!.towerRef} will be deleted. This cannot be undone.', 'Delete Record')) {
          return false;
        }
        await StubApi.rpc('stub_delete', {'p_record': widget.recordId});
        if (mounted) Navigator.pop(context);
        return false;
      });

  @override
  Widget build(BuildContext context) {
    final r = _record;
    return Scaffold(
      backgroundColor: AppColors.offWhite,
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: const Text('Stub Setting Record'),
        actions: [
          IconButton(onPressed: _load, tooltip: 'Reload', icon: const Icon(Icons.refresh_rounded)),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_error != null) SubNotice(_error!, action: TextButton(onPressed: _load, child: const Text('Reload'))),
              if (r != null) ...[
                SubCard(children: [
                  SubBadge(r.stage.label, r.stage.color),
                  const SizedBox(height: 8),
                  Text(r.towerRef, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.darkText)),
                  Text('${r.drawingName} · Started ${formatDate(r.row['created_at'])} by ${r.row['created_by_name']}', style: subMuted),
                ]),
                if (r.setting.drawingChanged)
                  const SubNotice('The drawing table was corrected after these values were entered. Check this setting against the drawing again.'),
                _nextStep(r),
                _settings(r),
                if (r.row['concreted_on'] != null)
                  SubCard(title: 'Concreting', children: [
                    Text(formatDate(r.row['concreted_on']), style: itemTitle),
                    Text('Batch: ${r.row['batch_no'] ?? '-'} · Recorded by ${r.row['concreted_by_name']}', style: subMuted),
                  ]),
                if (r.inspections.isNotEmpty) _inspections(r),
                if (r.stage == StubStage.records || r.files.isNotEmpty) _files(r),
                if (r.canDelete)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _busy ? null : _delete,
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Delete Record'),
                    ),
                  ),
              ] else if (_error == null)
                const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _nextStep(StubRecord r) {
    final s = r.setting;
    Widget main(String label, VoidCallback onPressed) => ElevatedButton(onPressed: _busy ? null : onPressed, child: Text(label));
    Widget other(String label, VoidCallback onPressed) => OutlinedButton(onPressed: _busy ? null : onPressed, child: Text(label));
    final enterAgain = other('Enter Setting Again', () => _reloadIf(showSettingForm(context, r)));
    final inspect = r.limitMm == null ? null : () => _reloadIf(showInspectionForm(context, r));
    final returned = r.row['return_reason'];

    final (String text, List<Widget> buttons) = switch (r.stage) {
      StubStage.verifying when r.canVerify => (
          s.wrong.isEmpty
              ? 'The values match the drawing table. Check them on the theodolite before you verify.'
              : '${s.wrong.join(' and ')} ${s.wrong.length == 1 ? 'does' : 'do'} not match the drawing, so this setting cannot be verified.',
          [
            if (s.wrong.isEmpty && !s.drawingChanged)
              main(
                'Yes, Verified',
                () => _confirmAndCall(
                  'Verify this setting?',
                  'This allows concreting at ${r.towerRef} and records your name.',
                  'Verify',
                  'stub_verify',
                  {'p_setting': s.id, 'p_ok': true},
                ),
              ),
            other(
              'No, Send Back',
              () => _reloadIf(showReasonForm(
                context,
                'Send Back for Correction',
                (reason) => StubApi.rpc('stub_verify', {'p_record': r.id, 'p_setting': s.id, 'p_ok': false, 'p_reason': reason}),
              )),
            ),
          ]
        ),
      StubStage.verifying => (
          s.wrong.isEmpty
              ? 'Do not start concreting. A Supervisor who did not enter these values has to verify them first.'
              : 'Do not start concreting. ${s.wrong.join(' and ')} ${s.wrong.length == 1 ? 'does' : 'do'} not match the drawing. Check the theodolite and enter the setting again.',
          [enterAgain]
        ),
      StubStage.setting => ('Do not start concreting. Correct the setting in the theodolite, then enter it again.', [enterAgain]),
      StubStage.concreting => (
          'The setting is verified. Record the concreting when it is done.',
          [if (!s.drawingChanged) main('Record Concreting', () => _reloadIf(showConcretingForm(context, r))), enterAgain]
        ),
      StubStage.inspection => (
          r.limitMm == null
              ? 'An admin has to set the plumbness limit for this project before the final inspection.'
              : r.inspections.isEmpty
                  ? 'Measure the plumbness after concreting.'
                  : 'The last inspection failed. Inspect again after the correction.',
          [if (inspect != null) main('Record Inspection', inspect)]
        ),
      StubStage.records => (
          r.files.isEmpty ? 'Upload the verification records, such as photos or the survey sheet.' : 'Submit when every record is uploaded.',
          [
            if (r.files.isNotEmpty)
              main(
                'Submit for Final Approval',
                () => _confirmAndCall('Submit for final approval?', 'The files cannot be changed unless an admin sends the record back.', 'Submit', 'stub_submit'),
              ),
            if (inspect != null) other('Inspect Again', inspect),
          ]
        ),
      StubStage.approval when r.canApprove => (
          'Check the setting, the inspection and the files before you approve.',
          [
            main(
              'Approve',
              () => _confirmAndCall('Give final approval?', 'This completes the record and cannot be undone.', 'Approve', 'stub_approve', {'p_ok': true}),
            ),
            other(
              'Send Back',
              () => _reloadIf(showReasonForm(
                context,
                'Send Back',
                (reason) => StubApi.rpc('stub_approve', {'p_record': r.id, 'p_ok': false, 'p_reason': reason}),
              )),
            ),
          ]
        ),
      StubStage.approval => ('Waiting for an admin to give the final approval.', const <Widget>[]),
      StubStage.completed => ('Approved on ${formatDate(r.row['approved_at'])} by ${r.row['approved_by_name']}.', const <Widget>[]),
    };

    return SubCard(title: r.stage == StubStage.completed ? 'Final Approval' : 'Next Step', borderColor: r.stage.color, children: [
      if (returned != null && r.stage != StubStage.completed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('Sent back by ${r.row['returned_by_name']}: $returned', style: itemTitle),
        ),
      Text(text),
      if (buttons.isNotEmpty) ...[const SizedBox(height: 12), Wrap(spacing: 10, runSpacing: 8, children: buttons)],
    ]);
  }

  Widget _settings(StubRecord r) => SubCard(title: 'Stub Setting', children: [
        for (final (i, s) in r.settings.indexed) ...[
          if (i > 0) const Divider(color: AppColors.borderLight, height: 24),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(s.towerHeight, style: itemTitle),
            switch (s.verified) {
              true => const SubBadge('Verified', AppColors.successGreen),
              false => const SubBadge('Sent back', Color(0xFFDC2626)),
              null => SubBadge(i == 0 ? 'Not checked yet' : 'Replaced before it was checked', AppColors.textMuted),
            },
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 24, runSpacing: 8, children: [
            for (final k in ['a1', 'a2', 'b1'])
              SubFigure(
                s.drawing == null
                    ? '${k.toUpperCase()}${s.wrong.contains(k.toUpperCase()) ? ', differs from drawing' : ''}'
                    : '${k.toUpperCase()}, drawing ${s.drawing![k]} mm',
                '${s.row[k]} mm',
                color: s.wrong.contains(k.toUpperCase()) ? const Color(0xFFDC2626) : null,
              ),
          ]),
          const SizedBox(height: 6),
          Text('Entered ${formatDate(s.row['entered_at'])} by ${s.row['entered_by_name']}', style: subMuted),
          if (s.verified != null)
            Text('${s.verified! ? 'Verified' : 'Sent back'} ${formatDate(s.row['checked_at'])} by ${s.row['checked_by_name']}', style: subMuted),
          if (s.row['reason'] != null) Text('${s.row['reason']}'),
        ],
      ]);

  Widget _inspections(StubRecord r) => SubCard(title: 'Final Inspection', children: [
        for (final x in r.inspections)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${x['plumbness_mm']} mm', style: itemTitle),
                x['passed'] == true ? const SubBadge('Pass', AppColors.successGreen) : const SubBadge('Fail', Color(0xFFDC2626)),
              ]),
              Text('Limit ${x['limit_mm']} mm · ${formatDate(x['inspected_on'])} by ${x['inspected_by_name']}', style: subMuted),
              if (x['notes'] != null) Text('${x['notes']}'),
            ]),
          ),
      ]);

  Widget _files(StubRecord r) {
    final canChange = r.stage == StubStage.records;
    return SubCard(title: 'Verification Records', children: [
      if (r.files.isEmpty) const Text('No files uploaded yet.', style: subMuted),
      for (final f in r.files)
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f['file_name'] as String, style: itemTitle),
              Text('${formatDate(f['uploaded_at'])} by ${f['uploaded_by_name']}', style: subMuted),
            ]),
          ),
          IconButton(tooltip: 'Preview', icon: const Icon(Icons.visibility_outlined, size: 20), onPressed: _busy ? null : () => _preview(f)),
          IconButton(tooltip: 'Download', icon: const Icon(Icons.download_rounded, size: 20), onPressed: _busy ? null : () => _download(f)),
          if (canChange)
            IconButton(tooltip: 'Delete File', icon: const Icon(Icons.delete_outline_rounded, size: 20), onPressed: _busy ? null : () => _deleteFile(f)),
        ]),
      if (canChange) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _run(() => StubApi.addFile(r.id, userId: AuthService().currentUser!.id)),
            icon: const Icon(Icons.upload_file_rounded, size: 18),
            label: Text(_busy ? 'Please wait...' : 'Upload File'),
          ),
          const Text('JPG, PNG, WEBP or PDF, up to 10 MB.', style: subMuted),
        ]),
      ],
    ]);
  }

  Future<void> _preview(DbRow f) => _run(() async {
        final bytes = await StubApi.download(f['file_path'] as String);
        if (!mounted) return false;
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: Colors.white,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            title: const Text('Preview', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            content: SizedBox(
              width: 640,
              child: SingleChildScrollView(child: ReceiptView(name: f['file_name'] as String, bytes: bytes)),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
          ),
        );
        return false;
      });

  Future<void> _download(DbRow f) => _run(() async {
        final name = f['file_name'] as String;
        final bytes = await StubApi.download(f['file_path'] as String);
        await XFile.fromData(bytes, name: name, mimeType: StubApi.fileTypes[BudgetApi.extensionOf(name)]).saveTo(name);
        return false;
      });

  Future<void> _deleteFile(DbRow f) => _run(() async {
        if (!await confirmStub(context, 'Delete this file?', '"${f['file_name']}" will be deleted. This cannot be undone.', 'Delete')) return false;
        await StubApi.deleteFile(widget.recordId, f['id'] as String);
        return true;
      });
}
