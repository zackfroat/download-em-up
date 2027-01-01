import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../budget/widgets/receipt_view.dart';
import '../../projects/services/project_repository.dart';
import '../../subcontractors/models/subcontractor.dart' show DbRow, formatDate;
import '../../subcontractors/widgets/sub_widgets.dart';
import '../models/meeting.dart';
import '../services/meeting_api.dart';
import 'meeting_lists.dart';

/// The uploaded minutes of a meeting.
class MinutesCard extends StatefulWidget {
  final Meeting meeting;
  final String userId;

  /// Called after a file was added or replaced.
  final Future<void> Function() onChanged;
  final ValueChanged<DbRow> onDelete;

  const MinutesCard({super.key, required this.meeting, required this.userId, required this.onChanged, required this.onDelete});

  @override
  State<MinutesCard> createState() => _MinutesCardState();
}

class _MinutesCardState extends State<MinutesCard> {
  String? _busy;
  String? _error;

  Future<void> _run(String label, Future<void> Function() action) async {
    if (_busy != null) return;
    setState(() {
      _busy = label;
      _error = null;
    });
    String? error;
    try {
      await action();
    } on ProjectException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'This device could not open or save the file.';
    }
    if (!mounted) return;
    setState(() {
      _busy = null;
      _error = error;
    });
  }

  Future<void> _upload([DbRow? replaces]) => _run('Uploading...', () async {
        final file = await MeetingApi.pickMinutes();
        if (file == null) return;
        await MeetingApi.saveDocument(widget.meeting.id, file, userId: widget.userId, replaces: replaces?['id'] as String?);
        await widget.onChanged();
      });

  Future<void> _download(DbRow document) => _run('Downloading...', () async {
        final name = document['file_name'] as String;
        final bytes = await MeetingApi.download(document['file_path'] as String);
        await XFile.fromData(bytes, name: name, mimeType: MeetingApi.fileTypes[MeetingApi.extensionOf(name)]).saveTo(name);
      });

  Future<void> _preview(DbRow document) => _run('Opening...', () async {
        final bytes = await MeetingApi.download(document['file_path'] as String);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (_) => MinutesPreview(name: document['file_name'] as String, bytes: bytes),
        );
      });

  @override
  Widget build(BuildContext context) {
    final documents = widget.meeting.documents;
    return SubCard(title: 'Meeting Minutes', children: [
      if (documents.isEmpty) const Text('No minutes uploaded yet.', style: subMuted),
      for (final d in documents) _document(d),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(_error!, style: const TextStyle(color: AppColors.errorRed, fontWeight: FontWeight.w600)),
        ),
      const SizedBox(height: 10),
      Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        OutlinedButton.icon(
          onPressed: _busy != null ? null : _upload,
          icon: const Icon(Icons.upload_file_rounded, size: 18),
          label: Text(_busy ?? 'Upload Minutes'),
        ),
        const Text('PDF, DOC or DOCX, up to 20 MB.', style: subMuted),
      ]),
    ]);
  }

  Widget _document(DbRow d) {
    Widget button(IconData icon, String tooltip, VoidCallback onPressed) => IconButton(
          onPressed: _busy != null ? null : onPressed,
          tooltip: tooltip,
          icon: Icon(icon, size: 20),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(
            MeetingApi.extensionOf(d['file_name'] as String) == 'pdf' ? Icons.picture_as_pdf_rounded : Icons.description_rounded,
            color: AppColors.brand,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d['file_name'] as String, style: itemTitle),
              Text('${formatDate(d['uploaded_at'])} by ${d['uploaded_by']}', style: subMuted),
            ]),
          ),
        ]),
        Wrap(children: [
          button(Icons.visibility_outlined, 'Preview', () => _preview(d)),
          button(Icons.download_rounded, 'Download', () => _download(d)),
          button(Icons.swap_horiz_rounded, 'Replace', () => _upload(d)),
          button(Icons.delete_outline_rounded, 'Delete Document', () => widget.onDelete(d)),
        ]),
      ]),
    );
  }
}

/// Opens a PDF in the browser, and shows the text of a DOCX file.
class MinutesPreview extends StatelessWidget {
  final String name;
  final Uint8List bytes;

  const MinutesPreview({super.key, required this.name, required this.bytes});

  @override
  Widget build(BuildContext context) {
    final type = MeetingApi.extensionOf(name);
    final text = type == 'docx' ? MeetingApi.docxText(bytes) : null;
    return AlertDialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: Text(type == 'pdf' ? 'Preview' : name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: switch (type) {
            'pdf' => ReceiptView(name: name, bytes: bytes),
            'docx' when text != null => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Text only. Download the file to see its layout and pictures.', style: subMuted),
                const SizedBox(height: 12),
                SelectableText(text.join('\n')),
              ]),
            'docx' => const Text('The text of this file could not be read. Download it to open it in Word.'),
            _ => const Text('Older DOC files cannot be previewed here. Download it to open it in Word, or upload it as DOCX or PDF.'),
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}
