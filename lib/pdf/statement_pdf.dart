import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/format.dart';
import '../data/books.dart';
import '../data/business.dart';
import '../data/db.dart';
import 'invoice_pdf.dart' show PdfFonts;

const _brand = PdfColor.fromInt(0xFF4F46E5);
const _ink = PdfColor.fromInt(0xFF0F172A);
const _line = PdfColor.fromInt(0xFFE2E8F0);
const _shade = PdfColor.fromInt(0xFFF8FAFC);

/// "01 Nov 2026 to 30 Nov 2026", or up to today without a period.
String statementPeriod(DateTime? from, DateTime? to, {DateTime? now}) => from == null || to == null
    ? 'All dates up to ${dateFmt(now ?? DateTime.now())}'
    : '${dateFmt(from)} to ${dateFmt(to)}';

/// Statement of one party with a running balance. The first entry is the
/// opening balance.
Future<Uint8List> buildStatementPdf(BusinessProfile b, Party p, List<LedgerEntry> entries, PdfFonts fonts,
    {String? period}) {
  final closing = entries.isEmpty ? 0.0 : entries.last.balance;
  final us = b.name.trim().isEmpty ? 'us' : b.name.trim();
  return _statement(
    b,
    fonts,
    heading: 'Party statement',
    name: p.name,
    details: [if (p.gstin.isNotEmpty) 'GSTIN: ${p.gstin}', if (p.phone.isNotEmpty) 'Phone: ${p.phone}'],
    period: period,
    columns: const ['Debit', 'Credit'],
    entries: entries,
    balance: (v) => v.abs() < 0.005 ? inrPlain(0) : '${inrPlain(v.abs())} ${v > 0 ? 'Dr' : 'Cr'}',
    closing: closing > 0.009
        ? 'Closing balance: ${inr(closing)} receivable from ${p.name}'
        : closing < -0.009
            ? 'Closing balance: ${inr(-closing)} payable to ${p.name}'
            : 'Account settled',
    key: 'Dr: ${p.name} owes $us. Cr: $us owes ${p.name}.',
  );
}

/// Statement of a cash or bank account.
Future<Uint8List> buildAccountStatementPdf(
        BusinessProfile b, Account a, List<LedgerEntry> entries, PdfFonts fonts, {String? period}) =>
    _statement(
      b,
      fonts,
      heading: a.kind == 'cash' ? 'Cash statement' : 'Account statement',
      name: a.name,
      details: [
        if (a.bankName.isNotEmpty) a.bankName,
        if (a.accountNumber.isNotEmpty) 'Account number: ${a.accountNumber}',
      ],
      period: period,
      columns: const ['Money in', 'Money out'],
      entries: entries,
      balance: inrPlain,
      closing: 'Closing balance: ${inr(entries.isEmpty ? 0 : entries.last.balance)}',
    );

Future<Uint8List> _statement(
  BusinessProfile b,
  PdfFonts fonts, {
  required String heading,
  required String name,
  required List<String> details,
  required String? period,
  required List<String> columns,
  required List<LedgerEntry> entries,
  required String Function(double) balance,
  required String closing,
  String? key,
}) {
  final pdf = pw.Document(title: 'Statement $name', author: b.name);
  const body = pw.TextStyle(fontSize: 9, color: _ink);
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: fonts.theme,
      margin: const pw.EdgeInsets.all(28),
      // The default stops at 20 pages, which a long statement passes.
      maxPages: 1000,
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 7.5)),
      ),
      build: (ctx) => [
        pw.Text(b.name, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: _brand)),
        if (b.gstin.isNotEmpty) pw.Text('GSTIN: ${b.gstin}', style: body),
        pw.SizedBox(height: 10),
        pw.Text(heading, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
        pw.Text(name, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        for (final d in details) pw.Text(d, style: body),
        pw.Text(period ?? statementPeriod(null, null), style: body),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headers: ['Date', 'Particulars', ...columns, 'Balance'],
          data: [
            for (final e in entries)
              [
                dateShort(e.date),
                e.label,
                e.debit == 0 ? '' : inrPlain(e.debit),
                e.credit == 0 ? '' : inrPlain(e.credit),
                balance(e.balance),
              ],
          ],
          headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: _brand),
          cellStyle: const pw.TextStyle(fontSize: 8.5, color: _ink),
          border: pw.TableBorder.symmetric(inside: const pw.BorderSide(color: _line, width: 0.5)),
          oddRowDecoration: const pw.BoxDecoration(color: _shade),
          columnWidths: {
            0: const pw.FlexColumnWidth(1.4),
            1: const pw.FlexColumnWidth(4),
            2: const pw.FlexColumnWidth(1.6),
            3: const pw.FlexColumnWidth(1.6),
            4: const pw.FlexColumnWidth(2),
          },
          cellAlignments: {
            2: pw.Alignment.centerRight,
            3: pw.Alignment.centerRight,
            4: pw.Alignment.centerRight,
          },
        ),
        pw.SizedBox(height: 10),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(closing, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        ),
        if (key != null) ...[
          pw.SizedBox(height: 6),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(key, style: const pw.TextStyle(fontSize: 8, color: _ink)),
          ),
        ],
      ],
    ),
  );
  return pdf.save();
}
