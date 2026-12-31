import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:file_selector/file_selector.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../subcontractors/models/subcontractor.dart' show formatDate;
import '../models/budget.dart';

/// An amount in a report. Excel gets a real number, PDF gets "RM 1,234.50".
class Money {
  final int sen;
  const Money(this.sen);
}

class ReportTable {
  final String title;
  final List<String> headers;

  /// Cells are text, whole numbers, [Money] or null.
  final List<List<Object?>> rows;

  const ReportTable(this.title, this.headers, this.rows);
}

/// What a report says, before it becomes a PDF or Excel file.
class BudgetReport {
  final String title;
  final String subtitle;
  final List<ReportTable> tables;

  const BudgetReport(this.title, this.subtitle, this.tables);

  String get fileName => '$title $subtitle'.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
}

Money? _money(int? sen) => sen == null ? null : Money(sen);

BudgetReport monthlyReport(BudgetYear data, List<ClaimCategory> categories, int month, String? project, String projectName) {
  final review = data.review(month, project);
  // A saved review is reported as it was saved.
  final allocation = review == null ? data.allocation(month: month, project: project) : review.figures.allocation;
  final spent = review == null ? data.spent(month: month, project: project) : review.figures.verified;
  final pending = data.where(month: month, project: project).where((t) => t.status.isWaiting);
  return BudgetReport('Monthly Review', '${monthNames[month - 1]} ${data.year} - $projectName', [
    ReportTable('Summary', const ['Item', 'Value'], [
      ['Monthly budget', allocation == null ? 'Not set' : Money(allocation)],
      ['Finance-verified expenses', Money(spent)],
      ['Budget variance (remaining)', allocation == null ? null : Money(allocation - spent)],
      ['Budget used', formatPercent(allocation == null || allocation == 0 ? null : spent / allocation * 100)],
      ['Outstanding claims', review?.figures.outstandingCount ?? pending.fold<int>(0, (n, t) => n + t.count)],
      ['Outstanding amount', Money(review?.figures.outstanding ?? pending.fold<int>(0, (n, t) => n + t.sen))],
      if (review != null && review.hasChanged) ['Verified expenses today', Money(review.current.verified)],
    ]),
    ReportTable('Expense breakdown', const ['Category', 'Verified expenses'], [
      if (review != null)
        for (final c in review.figures.categories) [c.name, Money(c.sen)]
      else
        for (final (name, sen) in _byCategory(data, categories, month: month, project: project)) [name, Money(sen)],
    ]),
    if (review != null)
      ReportTable('Management review', const ['Item', 'Details'], [
        ['Unusual or excessive expenses', review.unusual ?? 'None'],
        ['Management remarks', review.remarks],
        ['Corrective actions', review.correctiveActions ?? 'None'],
        ['Reviewed by', review.reviewedBy],
        ['Review date', formatDate(review.row['review_date'])],
      ]),
  ]);
}

BudgetReport yearlyReport(BudgetYear data, List<ClaimCategory> categories, String? project, String projectName) {
  final extremes = data.extremes(project: project);
  return BudgetReport('Yearly Summary', '${data.year} - $projectName', [
    ReportTable('Summary', const ['Item', 'Value'], [
      ['Total yearly budget', _money(data.allocation(project: project)) ?? 'Not set'],
      ['Total verified expenses', Money(data.spent(project: project))],
      ['Remaining budget', _money(data.remaining(project: project))],
      ['Budget used', formatPercent(data.utilisation(project: project))],
      ['Highest spending month', extremes == null ? null : monthNames[extremes.highest - 1]],
      ['Lowest spending month', extremes == null ? null : monthNames[extremes.lowest - 1]],
    ]),
    ReportTable('Months', const ['Month', 'Budget', 'Verified expenses', 'Remaining', 'Used', 'Reviewed'], [
      for (var m = 1; m <= 12; m++)
        [
          monthNames[m - 1],
          _money(data.allocation(month: m, project: project)),
          Money(data.spent(month: m, project: project)),
          _money(data.remaining(month: m, project: project)),
          formatPercent(data.utilisation(month: m, project: project)),
          data.review(m, project) == null ? 'No' : 'Yes',
        ],
    ]),
    ReportTable('Categories', const ['Category', 'Verified expenses'], [
      for (final (name, sen) in _byCategory(data, categories, project: project)) [name, Money(sen)],
    ]),
  ]);
}

List<(String, int)> _byCategory(BudgetYear data, List<ClaimCategory> categories, {int? month, String? project}) => [
      for (final c in categories)
        if (data.spent(month: month, project: project, category: c.id) case final sen when sen > 0) (c.name, sen),
    ]..sort((a, b) => b.$2.compareTo(a.$2));

/// The PDF's built-in font covers Latin letters only.
String _pdfText(Object? cell) {
  final text = switch (cell) { null => '-', Money(:final sen) => formatRm(sen), _ => '$cell' }
      .replaceAll(RegExp('[\u2018\u2019]'), "'")
      .replaceAll(RegExp('[\u201C\u201D]'), '"')
      .replaceAll(RegExp('[\u2013\u2014]'), '-')
      .replaceAll('\u2026', '...');
  return String.fromCharCodes([for (final r in text.runes) r < 256 ? r : 0x3F]);
}

Future<Uint8List> buildPdf(BudgetReport report) {
  final doc = pw.Document(title: report.title);
  const orange = PdfColor.fromInt(0xFFD1450B);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    footer: (context) => pw.Text(
      'InsideTeam - ${formatDate(DateTime.now())} - page ${context.pageNumber} of ${context.pagesCount}',
      style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
    ),
    build: (_) => [
      pw.Text(_pdfText(report.title), style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: orange)),
      pw.Text(_pdfText(report.subtitle), style: const pw.TextStyle(fontSize: 12)),
      for (final t in report.tables) ...[
        pw.SizedBox(height: 16),
        pw.Text(_pdfText(t.title), style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 6),
        if (t.rows.isEmpty)
          pw.Text('None', style: const pw.TextStyle(fontSize: 10))
        else
          pw.TableHelper.fromTextArray(
            headers: t.headers,
            data: [for (final r in t.rows) [for (final c in r) _pdfText(c)]],
            headerStyle: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: orange),
            cellStyle: const pw.TextStyle(fontSize: 9.5),
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            cellAlignment: pw.Alignment.centerLeft,
          ),
      ],
    ],
  ));
  return doc.save();
}

Uint8List buildExcel(BudgetReport report) {
  final book = Excel.createExcel();
  final money = CellStyle(numberFormat: NumFormat.standard_4);
  final bold = CellStyle(bold: true);
  for (final (i, t) in report.tables.indexed) {
    if (i == 0) book.rename(book.getDefaultSheet()!, t.title);
    final sheet = book[t.title];
    sheet.appendRow([TextCellValue('${report.title}: ${report.subtitle}')]);
    final hasMoney = t.rows.any((r) => r.any((c) => c is Money));
    sheet.appendRow([TextCellValue(hasMoney ? 'Amounts in RM' : '')]);
    sheet.appendRow([for (final h in t.headers) TextCellValue(h)]);
    for (final r in t.rows) {
      sheet.appendRow([
        for (final c in r)
          switch (c) {
            null => null,
            Money(:final sen) => DoubleCellValue(sen / 100),
            int() => IntCellValue(c),
            _ => TextCellValue('$c'),
          },
      ]);
    }
    for (var col = 0; col < t.headers.length; col++) {
      sheet.setColumnWidth(col, col == 0 ? 32 : 22);
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 2)).cellStyle = bold;
      for (final (row, r) in t.rows.indexed) {
        if (r[col] is Money) {
          sheet.cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row + 3)).cellStyle = money;
        }
      }
    }
  }
  return Uint8List.fromList(book.encode()!);
}

Future<void> saveBudgetReport(BudgetReport report, {required bool asPdf}) async {
  final name = '${report.fileName}.${asPdf ? 'pdf' : 'xlsx'}';
  await XFile.fromData(
    asPdf ? await buildPdf(report) : buildExcel(report),
    name: name,
    mimeType: asPdf ? 'application/pdf' : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  ).saveTo(name);
}
