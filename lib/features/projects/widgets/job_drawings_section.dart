import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../models/project_drawing.dart';
import '../services/drawing_repository.dart';
import '../services/project_repository.dart';
import '../services/project_service.dart';

/// Drawings for the current job: staff send them, an admin approves them with an
/// access code, and staff use that code to download the approved file.
class JobDrawingsSection extends StatelessWidget {
  final bool isAdmin;

  /// Called when a drawing was approved, or opened with its code.
  final VoidCallback? onOpened;

  const JobDrawingsSection({super.key, required this.isAdmin, this.onOpened});

  @override
  Widget build(BuildContext context) {
    final service = ProjectService();
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final project = service.selected;
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.borderLight),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Job Drawings',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.darkText),
              ),
              const SizedBox(height: 4),
              Text(
                project == null
                    ? 'Choose a project on the dashboard first.'
                    : 'Current job: ${project.code} - ${project.name}',
                style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
              ),
              if (project != null)
                // The key starts afresh when the job changes, so one job's
                // drawings never show under another.
                _JobDrawings(key: ValueKey(project.id), projectId: project.id, isAdmin: isAdmin, onOpened: onOpened),
            ],
          ),
        );
      },
    );
  }
}

class _JobDrawings extends StatefulWidget {
  final String projectId;
  final bool isAdmin;
  final VoidCallback? onOpened;

  const _JobDrawings({super.key, required this.projectId, required this.isAdmin, this.onOpened});

  @override
  State<_JobDrawings> createState() => _JobDrawingsState();
}

class _JobDrawingsState extends State<_JobDrawings> {
  final _repository = DrawingRepository.instance;
  final _code = TextEditingController();
  List<ProjectDrawing>? _drawings;
  ProjectDrawing? _found;
  String? _busy;
  String? _error;

  @override
  void initState() {
    super.initState();
    _run('Loading drawings...', _reload);
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final drawings = await _repository.fetchDrawings(widget.projectId);
    if (mounted) setState(() => _drawings = drawings);
  }

  /// Runs one action at a time and shows its progress and any problem.
  Future<void> _run(String label, Future<void> Function() action) async {
    if (_busy != null) return;
    setState(() {
      _busy = label;
      _error = null;
    });
    try {
      await action();
    } on ProjectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _notify(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _send() => _run('Sending drawing...', () async {
        final file = await openFile();
        if (file == null) return;
        if (!ProjectDrawing.allowedExtensions.contains(ProjectDrawing.extensionOf(file.name))) {
          throw const ProjectException('Choose a PDF, DWG, DXF, PNG or JPG file.');
        }
        if (await file.length() > ProjectDrawing.maxBytes) {
          throw const ProjectException('The file is larger than 50 MB.');
        }
        await _repository.send(widget.projectId, file.name, await file.readAsBytes());
        _notify('Drawing sent for approval.');
        await _reload();
      });

  Future<void> _search() => _run('Searching...', () async {
        setState(() => _found = null);
        if (_code.text.trim().isEmpty) throw const ProjectException('Enter the access code.');
        final found = await _repository.findByCode(widget.projectId, _code.text);
        if (found == null) {
          throw const ProjectException('No approved drawing in this job has that access code.');
        }
        if (!mounted) return;
        setState(() => _found = found);
        widget.onOpened?.call();
      });

  Future<void> _download(ProjectDrawing drawing) => _run('Downloading ${drawing.fileName}...', () async {
        final Uint8List bytes = await _repository.download(drawing);
        try {
          await XFile.fromData(bytes, name: drawing.fileName, mimeType: 'application/octet-stream')
              .saveTo(drawing.fileName);
        } catch (_) {
          throw const ProjectException('This device could not save the file.');
        }
      });

  Future<void> _approve(ProjectDrawing drawing) async {
    final approved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ApproveDialog(drawing: drawing),
    );
    if (approved != true || !mounted) return;
    widget.onOpened?.call();
    await _run('Loading drawings...', _reload);
  }

  @override
  Widget build(BuildContext context) {
    final drawings = _drawings;
    final found = _found;
    final isBusy = _busy != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.isAdmin) ...[
          const SizedBox(height: 16),
          TextField(
            controller: _code,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: 'Access Code',
              suffixIcon: IconButton(
                tooltip: 'Find drawing',
                icon: const Icon(Icons.search_rounded),
                onPressed: isBusy ? null : _search,
              ),
            ),
          ),
          if (found != null) ...[
            const SizedBox(height: 10),
            _DrawingRow(
              drawing: found,
              actions: [
                ElevatedButton.icon(
                  onPressed: isBusy ? null : () => _download(found),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('Download for Site'),
                ),
              ],
            ),
          ],
        ],
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: isBusy ? null : _send,
          icon: const Icon(Icons.upload_file_rounded, size: 18),
          label: const Text('Send Drawing'),
        ),
        if (_busy != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_busy!, style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _error!,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.errorRed),
            ),
          ),
        if (drawings == null && !isBusy)
          TextButton(onPressed: () => _run('Loading drawings...', _reload), child: const Text('Try Again')),
        if (drawings != null) ...[
          const SizedBox(height: 16),
          Text(
            widget.isAdmin ? 'Drawings in this job' : 'Drawings you sent',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.darkText),
          ),
          if (drawings.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('None yet.', style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
            ),
          for (final drawing in drawings) ...[
            const SizedBox(height: 10),
            _DrawingRow(
              drawing: drawing,
              actions: [
                if (widget.isAdmin)
                  TextButton.icon(
                    onPressed: isBusy ? null : () => _download(drawing),
                    icon: const Icon(Icons.download_rounded, size: 16),
                    label: const Text('Download'),
                  ),
                if (widget.isAdmin && !drawing.isApproved)
                  TextButton.icon(
                    onPressed: isBusy ? null : () => _approve(drawing),
                    icon: const Icon(Icons.verified_outlined, size: 16),
                    label: const Text('Approve'),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}

class _DrawingRow extends StatelessWidget {
  final ProjectDrawing drawing;
  final List<Widget> actions;

  const _DrawingRow({required this.drawing, required this.actions});

  @override
  Widget build(BuildContext context) {
    final color = drawing.isApproved ? AppColors.brand : const Color(0xFFD97706);
    final sent = drawing.submittedAt;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.offWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            drawing.isApproved ? 'Approved' : 'Waiting for approval',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color),
          ),
          const SizedBox(height: 3),
          Text(
            drawing.fileName,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.darkText),
          ),
          const SizedBox(height: 3),
          Text(
            'Sent ${sent.day}/${sent.month}/${sent.year}'
            '${drawing.submittedByName == null ? '' : ' by ${drawing.submittedByName}'}',
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          if (drawing.accessCode != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: SelectableText(
                'Access code: ${drawing.accessCode}',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.darkText),
              ),
            ),
          if (actions.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 4, children: actions)),
        ],
      ),
    );
  }
}

class _ApproveDialog extends StatefulWidget {
  final ProjectDrawing drawing;

  const _ApproveDialog({required this.drawing});

  @override
  State<_ApproveDialog> createState() => _ApproveDialogState();
}

class _ApproveDialogState extends State<_ApproveDialog> {
  final _formKey = GlobalKey<FormState>();
  final _code = TextEditingController();
  bool _isSaving = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await DrawingRepository.instance.approve(widget.drawing, _code.text.trim());
      if (mounted) Navigator.pop(context, true);
    } on ProjectException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      title: const Text('Approve Drawing', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${widget.drawing.fileName}\n\nStaff on this job need the access code to download it. '
                'Check the file first: approval cannot be undone here.',
                style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _code,
                maxLength: 40,
                onFieldSubmitted: (_) => _submit(),
                decoration: const InputDecoration(labelText: 'Access Code', counterText: ''),
                validator: (v) => v!.trim().length < 6 ? 'Use at least 6 characters' : null,
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_error!, style: const TextStyle(color: AppColors.errorRed, fontWeight: FontWeight.w600)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _isSaving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _isSaving ? null : _submit,
          child: Text(_isSaving ? 'Approving...' : 'Approve Drawing'),
        ),
      ],
    );
  }
}
