import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format.dart';
import '../../data/business.dart';
import '../../pdf/invoice_pdf.dart' show PdfFonts;

const _brand = PdfColor.fromInt(0xFF4F46E5);
const _muted = PdfColor.fromInt(0xFF64748B);
const _line = PdfColor.fromInt(0xFFE5E7EF);
const _head = PdfColor.fromInt(0xFFF3F4F8);

/// A block of export rows: an optional heading and a table.
class ReportBlock {
  String? heading;
  final rows = <List<String>>[];
  bool hasHeader = false;
}

/// Splits CSV-style rows into blocks. An empty row ends a block; a block
/// whose first row has one cell uses it as a heading, and the next row is
/// the table header. The first block has a header even without a heading.
List<ReportBlock> reportBlocks(List<List<Object?>> rows) {
  final out = <ReportBlock>[];
  var cur = ReportBlock()..hasHeader = true;
  for (final r in rows) {
    final cells = [for (final c in r) c?.toString() ?? ''];
    if (cells.every((c) => c.isEmpty)) {
      if (cur.rows.isNotEmpty || cur.heading != null) out.add(cur);
      cur = ReportBlock();
      continue;
    }
    if (cur.rows.isEmpty && cur.heading == null && cells.length == 1) {
      cur.heading = cells.first;
      cur.hasHeader = true;
      continue;
    }
    cur.rows.add(cells);
  }
  if (cur.rows.isNotEmpty || cur.heading != null) out.add(cur);
  return out;
}

bool _numeric(String s) => RegExp(r'^-?[\d,]+(\.\d+)?%?$').hasMatch(s.trim());

/// A printable report: business name, title, period and every table of the
/// export, with numbers right aligned.
Future<Uint8List> buildReportPdf({
  required BusinessProfile business,
  required String title,
  required String period,
  required List<List<Object?>> rows,
  required PdfFonts fonts,
}) async {
  final blocks = reportBlocks(rows);
  final widest = blocks.fold<int>(0, (m, b) => b.rows.fold<int>(m, (n, r) => r.length > n ? r.length : n));
  final format = widest > 6 ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;
  final doc = pw.Document(theme: fonts.theme, title: title, author: business.name);

  pw.Widget table(ReportBlock b) {
    final cols = b.rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
    final data = [for (final r in b.rows) [...r, for (var i = r.length; i < cols; i++) '']];
    bool bold(int i) => (i == 0 && b.hasHeader) || (i == data.length - 1 && data[i][0].startsWith('Total'));
    // Room by the longest text in the column, so amounts stay on one line and
    // only long names wrap.
    double width(int c) => data.map((r) => r[c].length).fold(5, math.max).clamp(5, 22) + 3;
    return pw.Table(
      border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.5)),
      columnWidths: {for (var c = 0; c < cols; c++) c: pw.FlexColumnWidth(width(c))},
      children: [
        for (var i = 0; i < data.length; i++)
          pw.TableRow(
            decoration: i == 0 && b.hasHeader ? const pw.BoxDecoration(color: _head) : null,
            repeat: i == 0 && b.hasHeader,
            children: [
              for (var c = 0; c < cols; c++)
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: pw.Text(
                    data[i][c],
                    // A column title sits over its numbers.
                    textAlign: c > 0 && _numeric(i == 0 && b.hasHeader ? data.last[c] : data[i][c]) ? pw.TextAlign.right : pw.TextAlign.left,
                    style: pw.TextStyle(
                      fontSize: cols > 11 ? 6 : 8,
                      fontWeight: bold(i) ? pw.FontWeight.bold : pw.FontWeight.normal,
                      color: i == 0 && b.hasHeader ? _muted : PdfColors.black,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  doc.addPage(pw.MultiPage(
    pageFormat: format,
    margin: const pw.EdgeInsets.all(28),
    header: (ctx) => pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 10),
      margin: const pw.EdgeInsets.only(bottom: 10),
      decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _brand, width: 1.5))),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(business.name.isEmpty ? 'ApexBooks' : business.name,
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            if (business.gstin.isNotEmpty)
              pw.Text('GSTIN ${business.gstin}', style: const pw.TextStyle(fontSize: 8, color: _muted)),
          ]),
        ),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text(title, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: _brand)),
          pw.Text(period, style: const pw.TextStyle(fontSize: 8, color: _muted)),
        ]),
      ]),
    ),
    footer: (ctx) => pw.Row(children: [
      pw.Text('Generated by ApexBooks on ${dateFmt(DateTime.now())}',
          style: const pw.TextStyle(fontSize: 7, color: _muted)),
      pw.Spacer(),
      pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 7, color: _muted)),
    ]),
    build: (ctx) => [
      for (final b in blocks) ...[
        if (b.heading != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 8, bottom: 4),
            child: pw.Text(b.heading!, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          ),
        if (b.rows.isNotEmpty) table(b),
        pw.SizedBox(height: 10),
      ],
    ],
  ));
  return doc.save();
}
