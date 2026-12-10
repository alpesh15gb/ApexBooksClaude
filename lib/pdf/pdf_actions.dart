import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../data/books.dart';
import '../data/business.dart';
import '../data/db.dart';
import '../data/repos.dart';
import 'invoice_pdf.dart';

PdfFonts? _fonts;

Future<PdfFonts> loadPdfFonts() async => _fonts ??= PdfFonts.fromBytes(
      await rootBundle.load('assets/fonts/DejaVuSans.ttf'),
      await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf'),
    );

String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');

String documentFileName(TxnWithLines doc) =>
    '${_safe(doc.type.shortLabel)}_${_safe(docNumber(doc.txn))}.pdf';

Future<void> shareDocumentPdf(BusinessProfile b, TxnWithLines doc) async {
  final bytes = await buildDocumentPdf(b, doc, await loadPdfFonts());
  await Printing.sharePdf(bytes: bytes, filename: documentFileName(doc));
}

Future<void> printDocumentPdf(BusinessProfile b, TxnWithLines doc) async {
  final fonts = await loadPdfFonts();
  await Printing.layoutPdf(
    name: documentFileName(doc),
    onLayout: (format) => buildDocumentPdf(b, doc, fonts, format: format),
  );
}

Future<void> sharePartyStatement(BusinessProfile b, Party p, List<LedgerEntry> entries) async {
  final bytes = await buildStatementPdf(b, p, entries, await loadPdfFonts());
  await Printing.sharePdf(bytes: bytes, filename: 'Statement_${_safe(p.name)}.pdf');
}

String _csvCell(Object? v) {
  final s = v?.toString() ?? '';
  if (s.contains(',') || s.contains('"') || s.contains('\n')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

String toCsv(List<List<Object?>> rows) =>
    rows.map((r) => r.map(_csvCell).join(',')).join('\n');

Future<void> shareTextFile(String filename, String content, {String mime = 'text/csv'}) async {
  final bytes = Uint8List.fromList(utf8.encode(content));
  await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(bytes, mimeType: mime, name: filename)],
    fileNameOverrides: [filename],
    subject: filename,
  ));
}
