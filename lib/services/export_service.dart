import 'dart:convert';
import 'dart:io';
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'package:archive/archive.dart';
import 'package:share_plus/share_plus.dart';

class ExportService {
  /// التصدير البسيط (للتوافق مع التقارير العامة)
  Future<File> exportExcel(
    String fileName,
    List<String> headers,
    List<List<Object?>> rows,
  ) async {
    final book = Excel.createExcel();
    final sheet = book['التقرير'];
    sheet.appendRow(headers.map<CellValue?>((e) => TextCellValue(e)).toList());
    for (final row in rows) {
      sheet.appendRow(row.map<CellValue?>((v) {
        if (v == null) return TextCellValue('');
        if (v is num) return DoubleCellValue(v.toDouble());
        return TextCellValue(v.toString());
      }).toList());
    }
    final bytes = book.encode();
    if (bytes == null) throw StateError('تعذر إنشاء ملف Excel');
    final file = File(
      '${(await getApplicationDocumentsDirectory()).path}/$fileName.xlsx',
    );
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// تصدير إكسل مطابق تماماً لنظام الكشف الأسبوعي:
  /// - ورقة لكل أسبوع: (مشتريات + أجور وتيسير العمل + خلاصة الأسبوع + تراكمي)
  /// - ورقة ختامية: (ملخص المرحلة) مع تحويل اليمني إلى السعودي بسعر الصرف المحدد
  Future<File> exportProjectExcelReport({
    required String fileName,
    required String projectName,
    required List<Map<String, Object?>> periods,
    required List<Map<String, Object?>> transactions,
    double sarExchangeRate = 410.0,
  }) async {
    final book = Excel.createExcel();
    final defaultSheet = book.getDefaultSheet();

    double cumulativeYer = 0;
    double cumulativeSar = 0;
    double cumulativeIncomeYer = 0;
    double cumulativeIncomeSar = 0;

    final summaryRows = <List<CellValue?>>[];

    for (final period in periods) {
      final periodId = period['id']?.toString() ?? '';
      final periodNo = period['period_no']?.toString() ?? '';
      final startDate = period['start_date']?.toString() ?? '';
      final endDate = period['end_date']?.toString() ?? '';
      final sheetName = 'الاسبوع ($periodNo)';
      final sheet = book[sheetName];

      // ترويسة الأسبوع
      sheet.appendRow([
        TextCellValue('المشروع: $projectName'),
        TextCellValue('التصفية الأسبوعية رقم ($periodNo)'),
        TextCellValue('من: $startDate'),
        TextCellValue('إلى: $endDate'),
      ]);
      sheet.appendRow([]);

      // فصل حركات هذا الأسبوع إلى: مشتريات، أجور، إيرادات/عهد
      final periodTx = transactions.where((t) {
        if (t['period_id']?.toString() == periodId) return true;
        final d = t['transaction_date']?.toString() ?? '';
        return t['period_id'] == null &&
            d.compareTo(startDate) >= 0 &&
            d.compareTo(endDate) <= 0;
      }).toList();

      final purchases = <Map<String, Object?>>[];
      final wages = <Map<String, Object?>>[];
      final incomes = <Map<String, Object?>>[];

      for (final tx in periodTx) {
        final txType = tx['transaction_type']?.toString() ?? 'expense';
        final desc = tx['description']?.toString() ?? '';
        if (txType == 'income') {
          incomes.add(tx);
        } else if (desc.startsWith('أجرة')) {
          wages.add(tx);
        } else {
          purchases.add(tx);
        }
      }

      // 1) جدول المشتريات
      sheet.appendRow([TextCellValue('أولاً: المشتريات والمواد')]);
      sheet.appendRow([
        TextCellValue('م'),
        TextCellValue('مبلغ يمني (YER)'),
        TextCellValue('مبلغ سعودي (SAR)'),
        TextCellValue('التاريخ'),
        TextCellValue('البيان'),
        TextCellValue('المرجع / ملاحظة'),
      ]);

      double purYer = 0, purSar = 0;
      for (var i = 0; i < purchases.length; i++) {
        final tx = purchases[i];
        final amount = (tx['amount'] as num?)?.toDouble() ?? 0;
        final curr = tx['currency_code']?.toString() ?? 'YER';
        final yer = curr == 'YER' ? amount : 0.0;
        final sar = curr == 'SAR' ? amount : 0.0;
        purYer += yer;
        purSar += sar;

        sheet.appendRow([
          IntCellValue(i + 1),
          DoubleCellValue(yer),
          DoubleCellValue(sar),
          TextCellValue(tx['transaction_date']?.toString() ?? ''),
          TextCellValue(tx['description']?.toString() ?? ''),
          TextCellValue(tx['reference_no']?.toString() ?? ''),
        ]);
      }
      sheet.appendRow([
        TextCellValue('إجمالي المشتريات'),
        DoubleCellValue(purYer),
        DoubleCellValue(purSar),
      ]);
      sheet.appendRow([]);

      // 2) جدول الأجور وتيسير العمل
      sheet.appendRow([TextCellValue('ثانياً: الأجور وتيسير العمل')]);
      sheet.appendRow([
        TextCellValue('م'),
        TextCellValue('مبلغ يمني (YER)'),
        TextCellValue('مبلغ سعودي (SAR)'),
        TextCellValue('التاريخ'),
        TextCellValue('البيان (العدد × الفئة × المدة)'),
        TextCellValue('ملاحظة'),
      ]);

      double wageYer = 0, wageSar = 0;
      for (var i = 0; i < wages.length; i++) {
        final tx = wages[i];
        final amount = (tx['amount'] as num?)?.toDouble() ?? 0;
        final curr = tx['currency_code']?.toString() ?? 'YER';
        final yer = curr == 'YER' ? amount : 0.0;
        final sar = curr == 'SAR' ? amount : 0.0;
        wageYer += yer;
        wageSar += sar;

        sheet.appendRow([
          IntCellValue(i + 1),
          DoubleCellValue(yer),
          DoubleCellValue(sar),
          TextCellValue(tx['transaction_date']?.toString() ?? ''),
          TextCellValue(tx['description']?.toString() ?? ''),
          TextCellValue(tx['reference_no']?.toString() ?? ''),
        ]);
      }
      sheet.appendRow([
        TextCellValue('إجمالي الأجور'),
        DoubleCellValue(wageYer),
        DoubleCellValue(wageSar),
      ]);
      sheet.appendRow([]);

      // حسابات الأسبوع والتراكمي
      double incYer = 0, incSar = 0;
      for (final tx in incomes) {
        final amount = (tx['amount'] as num?)?.toDouble() ?? 0;
        final curr = tx['currency_code']?.toString() ?? 'YER';
        if (curr == 'YER') incYer += amount;
        if (curr == 'SAR') incSar += amount;
      }

      final weekExpYer = purYer + wageYer;
      final weekExpSar = purSar + wageSar;
      cumulativeYer += weekExpYer;
      cumulativeSar += weekExpSar;
      cumulativeIncomeYer += incYer;
      cumulativeIncomeSar += incSar;

      // 3) الخلاصة المالية والتراكمي
      sheet.appendRow([TextCellValue('ثالثاً: الخلاصة المالية للأسبوع')]);
      sheet.appendRow([
        TextCellValue('البيان'),
        TextCellValue('ريال يمني (YER)'),
        TextCellValue('ريال سعودي (SAR)'),
      ]);
      sheet.appendRow([
        TextCellValue('إجمالي مصروفات الأسبوع (مشتريات + أجور)'),
        DoubleCellValue(weekExpYer),
        DoubleCellValue(weekExpSar),
      ]);
      sheet.appendRow([
        TextCellValue('المودوع في الصندوق / الإيراد خلال الأسبوع'),
        DoubleCellValue(incYer),
        DoubleCellValue(incSar),
      ]);
      sheet.appendRow([
        TextCellValue('التراكمي حتى نهاية الأسبوع'),
        DoubleCellValue(cumulativeYer),
        DoubleCellValue(cumulativeSar),
      ]);

      summaryRows.add([
        TextCellValue('الأسبوع ($periodNo)'),
        TextCellValue(startDate),
        TextCellValue(endDate),
        DoubleCellValue(purYer),
        DoubleCellValue(wageYer),
        DoubleCellValue(weekExpYer),
        DoubleCellValue(weekExpSar),
        DoubleCellValue(cumulativeYer),
        DoubleCellValue(cumulativeSar),
      ]);
    }

    // ورقة ملخص المرحلة الختامية
    final summarySheet = book['ملخص المرحلة'];
    summarySheet.appendRow([
      TextCellValue('ملخص المرحلة - مشروع: $projectName'),
    ]);
    summarySheet.appendRow([
      TextCellValue('سعر الصرف المعتمد (ريال يمني / ريال سعودي)'),
      DoubleCellValue(sarExchangeRate),
    ]);
    summarySheet.appendRow([]);
    summarySheet.appendRow([
      TextCellValue('الأسبوع'),
      TextCellValue('من تاريخ'),
      TextCellValue('إلى تاريخ'),
      TextCellValue('مشتريات يمني'),
      TextCellValue('أجور يمني'),
      TextCellValue('إجمالي الأسبوع يمني'),
      TextCellValue('إجمالي الأسبوع سعودي'),
      TextCellValue('تراكمي يمني'),
      TextCellValue('تراكمي سعودي'),
    ]);
    for (final r in summaryRows) {
      summarySheet.appendRow(r);
    }

    final yerInSar =
        sarExchangeRate > 0 ? (cumulativeYer / sarExchangeRate) : 0.0;
    final grandTotalSar = yerInSar + cumulativeSar;

    summarySheet.appendRow([]);
    summarySheet.appendRow([
      TextCellValue('إجمالي المصروفات بالريال اليمني'),
      DoubleCellValue(cumulativeYer),
    ]);
    summarySheet.appendRow([
      TextCellValue('ما يعادله بالريال السعودي (قسمة على $sarExchangeRate)'),
      DoubleCellValue(yerInSar),
    ]);
    summarySheet.appendRow([
      TextCellValue('إجمالي المصروفات بالريال السعودي'),
      DoubleCellValue(cumulativeSar),
    ]);
    summarySheet.appendRow([
      TextCellValue('الإجمالي العام للمرحلة بالريال السعودي'),
      DoubleCellValue(grandTotalSar),
    ]);
    summarySheet.appendRow([
      TextCellValue('إجمالي المودوع / الإيرادات (يمني / سعودي)'),
      DoubleCellValue(cumulativeIncomeYer),
      DoubleCellValue(cumulativeIncomeSar),
    ]);

    if (defaultSheet != null && defaultSheet != 'ملخص المرحلة') {
      book.delete(defaultSheet);
    }

    final bytes = book.encode();
    if (bytes == null) throw StateError('تعذر إنشاء ملف Excel');
    final file = File(
      '${(await getApplicationDocumentsDirectory()).path}/$fileName.xlsx',
    );
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<File> exportPdf(
    String fileName,
    String title,
    List<String> headers,
    List<List<Object?>> rows,
  ) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        build: (_) => [
          pw.Text(
            title,
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: rows
                .map((r) => r.map((v) => v?.toString() ?? '').toList())
                .toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 8),
          ),
        ],
      ),
    );
    final file = File(
      '${(await getApplicationDocumentsDirectory()).path}/$fileName.pdf',
    );
    await file.writeAsBytes(await doc.save(), flush: true);
    return file;
  }

  Future<File> exportWord(
    String fileName,
    String title,
    List<String> headers,
    List<List<Object?>> rows,
  ) async {
    String esc(Object? v) => (v?.toString() ?? '')
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    String paragraph(String text, {bool bold = false}) =>
        '<w:p><w:r>${bold ? '<w:rPr><w:b/></w:rPr>' : ''}<w:t xml:space="preserve">${esc(text)}</w:t></w:r></w:p>';
    final tableRows = <String>[];
    for (final row in [
      headers,
      ...rows.map((r) => r.map((v) => v?.toString() ?? '').toList()),
    ]) {
      tableRows.add(
        '<w:tr>${row.map((v) => '<w:tc><w:tcPr><w:tcW w:w="2400" w:type="dxa"/></w:tcPr>${paragraph(v)}</w:tc>').join()}</w:tr>',
      );
    }
    final documentXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
${paragraph(title, bold: true)}
<w:tbl><w:tblPr><w:tblBorders>
<w:top w:val="single" w:sz="4"/><w:left w:val="single" w:sz="4"/><w:bottom w:val="single" w:sz="4"/><w:right w:val="single" w:sz="4"/>
<w:insideH w:val="single" w:sz="4"/><w:insideV w:val="single" w:sz="4"/>
</w:tblBorders></w:tblPr>${tableRows.join()}</w:tbl>
<w:sectPr><w:pgSz w:w="16838" w:h="11906" w:orient="landscape"/><w:pgMar w:top="720" w:right="720" w:bottom="720" w:left="720"/></w:sectPr>
</w:body></w:document>''';
    final archive = Archive();
    void add(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    add('[Content_Types].xml', '''<?xml version="1.0" encoding="UTF-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>''');
    add('_rels/.rels', '''<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''');
    add('word/document.xml', documentXml);
    final bytes = ZipEncoder().encode(archive);
    if (bytes == null) throw StateError('تعذر إنشاء ملف Word');
    final file = File(
      '${(await getApplicationDocumentsDirectory()).path}/$fileName.docx',
    );
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<void> share(File file) async {
    await Share.shareXFiles([XFile(file.path)]);
  }
}
