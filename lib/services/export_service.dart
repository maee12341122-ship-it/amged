
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'package:archive/archive.dart';
import 'package:share_plus/share_plus.dart';

class ExportService {
  Future<File> exportExcel(String fileName, List<String> headers, List<List<Object?>> rows) async {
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
    final file = File('${(await getApplicationDocumentsDirectory()).path}/$fileName.xlsx');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<File> exportPdf(String fileName, String title, List<String> headers, List<List<Object?>> rows) async {
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      build: (_) => [
        pw.Text(title, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 12),
        pw.TableHelper.fromTextArray(
          headers: headers,
          data: rows.map((r) => r.map((v) => v?.toString() ?? '').toList()).toList(),
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          cellStyle: const pw.TextStyle(fontSize: 8),
        ),
      ],
    ));
    final file = File('${(await getApplicationDocumentsDirectory()).path}/$fileName.pdf');
    await file.writeAsBytes(await doc.save(), flush: true);
    return file;
  }

  Future<File> exportWord(String fileName, String title, List<String> headers, List<List<Object?>> rows) async {
    // A minimal DOCX is an Open Packaging Convention ZIP containing WordprocessingML.
    String esc(Object? v) => (v?.toString() ?? '').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;');
    String paragraph(String text, {bool bold = false}) =>
      '<w:p><w:r>${bold ? '<w:rPr><w:b/></w:rPr>' : ''}<w:t xml:space="preserve">${esc(text)}</w:t></w:r></w:p>';
    final tableRows = <String>[];
    for (final row in [headers, ...rows.map((r) => r.map((v) => v?.toString() ?? '').toList())]) {
      tableRows.add('<w:tr>${row.map((v) => '<w:tc><w:tcPr><w:tcW w:w="2400" w:type="dxa"/></w:tcPr>${paragraph(v)}</w:tc>').join()}</w:tr>');
    }
    final documentXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
${paragraph(title, bold:true)}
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
    final file = File('${(await getApplicationDocumentsDirectory()).path}/$fileName.docx');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<void> share(File file) async {
    await Share.shareXFiles([XFile(file.path)]);
  }
}
