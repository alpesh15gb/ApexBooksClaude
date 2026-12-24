import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../data/books.dart';
import '../data/business.dart';
import '../data/db.dart';
import '../data/repos.dart';
import 'invoice_pdf.dart';
import 'statement_pdf.dart';

PdfFonts? _fonts;

Future<PdfFonts> loadPdfFonts() async => _fonts ??= PdfFonts.fromBytes(
      await rootBundle.load('assets/fonts/DejaVuSans.ttf'),
      await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf'),
    );

String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');

String documentFileName(TxnWithLines doc) =>
    '${_safe(doc.type.shortLabel)}_${_safe(docNumber(doc.txn))}.pdf';

/// True on Windows, macOS and Linux, where files are saved instead of shared.
bool get isDesktop =>
    !kIsWeb &&
    const {TargetPlatform.linux, TargetPlatform.macOS, TargetPlatform.windows}.contains(defaultTargetPlatform);

/// Label for the share action: desktop saves the file, a computer's browser
/// downloads it, mobile opens the share sheet.
String get shareVerb => isDesktop
    ? 'Save'
    : kIsWeb && !const {TargetPlatform.android, TargetPlatform.iOS}.contains(defaultTargetPlatform)
        ? 'Download'
        : 'Share';

/// Hands a generated file to the user: a save dialog on desktop, the share
/// sheet on mobile and a download on the web.
///
/// Returns false when the user cancelled the save dialog or share sheet
/// (where the platform tells us), true otherwise.
Future<bool> deliverFile(Uint8List bytes, String filename, String mime) async {
  if (isDesktop) {
    final ext = filename.contains('.') ? filename.split('.').last : null;
    final path = await FilePicker.saveFile(
      fileName: filename,
      bytes: bytes,
      mimeType: mime,
      dialogTitle: 'Save $filename',
      darwinOptions: DarwinOptions(saveExtensions: ext == null ? null : [ext]),
      windowsOptions: WindowsOptions(saveExtensions: ext == null ? null : [ext]),
      linuxOptions: LinuxOptions(saveExtensions: ext == null ? null : [ext]),
    );
    return path != null;
  }
  if (mime == 'application/pdf') {
    return Printing.sharePdf(bytes: bytes, filename: filename);
  }
  final result = await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(bytes, mimeType: mime, name: filename)],
    fileNameOverrides: [filename],
    subject: filename,
  ));
  return result.status != ShareResultStatus.dismissed;
}

Future<void> shareDocumentPdf(BusinessProfile b, TxnWithLines doc) async {
  final bytes = await buildDocumentPdf(b, doc, await loadPdfFonts());
  await deliverFile(bytes, documentFileName(doc), 'application/pdf');
}

Future<void> printDocumentPdf(BusinessProfile b, TxnWithLines doc) async {
  final fonts = await loadPdfFonts();
  await Printing.layoutPdf(
    name: documentFileName(doc),
    onLayout: (format) => buildDocumentPdf(b, doc, fonts, format: format),
  );
}

String statementFileName(String name) => 'Statement_${_safe(name)}.pdf';

Future<Uint8List> partyStatementPdf(BusinessProfile b, Party p, List<LedgerEntry> entries, {String? period}) async =>
    buildStatementPdf(b, p, entries, await loadPdfFonts(), period: period);

Future<void> sharePartyStatement(BusinessProfile b, Party p, List<LedgerEntry> entries, {String? period}) async =>
    deliverFile(await partyStatementPdf(b, p, entries, period: period), statementFileName(p.name), 'application/pdf');

Future<void> shareAccountStatement(BusinessProfile b, Account a, List<LedgerEntry> entries, {String? period}) async =>
    deliverFile(await buildAccountStatementPdf(b, a, entries, await loadPdfFonts(), period: period),
        statementFileName(a.name), 'application/pdf');

String _csvCell(Object? v) {
  final s = v?.toString() ?? '';
  if (s.contains(',') || s.contains('"') || s.contains('\n')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

String toCsv(List<List<Object?>> rows) =>
    rows.map((r) => r.map(_csvCell).join(',')).join('\n');

Future<bool> shareTextFile(String filename, String content, {String mime = 'text/csv'}) =>
    deliverFile(Uint8List.fromList(utf8.encode(content)), filename, mime);
