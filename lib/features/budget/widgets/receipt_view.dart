import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/colors.dart';
import '../../subcontractors/widgets/sub_widgets.dart';
import '../services/budget_api.dart';

/// Shows a receipt photo, or a button that opens a PDF.
class ReceiptView extends StatelessWidget {
  final String name;
  final Uint8List bytes;

  const ReceiptView({super.key, required this.name, required this.bytes});

  bool get _isPdf => BudgetApi.extensionOf(name) == 'pdf';

  Future<void> _open(BuildContext context) async {
    final file = XFile.fromData(bytes, name: name, mimeType: BudgetApi.receiptTypes[BudgetApi.extensionOf(name)]);
    var opened = false;
    try {
      // On the web the file has its own address, which the browser can show.
      if (kIsWeb) {
        opened = await launchUrl(Uri.parse(file.path), webOnlyWindowName: '_blank');
      } else {
        await file.saveTo(name);
        opened = true;
      }
    } catch (_) {}
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('This device could not open the file.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(name, style: subMuted),
      const SizedBox(height: 8),
      if (!_isPdf)
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 460),
            color: AppColors.offWhite,
            child: InteractiveViewer(
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                semanticLabel: 'Receipt $name',
                errorBuilder: (_, _, _) => const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('This image cannot be shown. It may be damaged.', style: subMuted),
                ),
              ),
            ),
          ),
        ),
      TextButton.icon(
        onPressed: () => _open(context),
        icon: Icon(_isPdf ? Icons.picture_as_pdf_rounded : Icons.open_in_new_rounded, size: 18),
        label: Text(_isPdf ? 'Open PDF' : 'Open Full Size'),
      ),
    ]);
  }
}
