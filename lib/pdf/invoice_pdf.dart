import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/amount_in_words.dart';
import '../core/format.dart';
import '../core/gst.dart';
import '../core/indian_states.dart';
import '../data/books.dart';
import '../data/business.dart';
import '../data/db.dart';
import '../data/repos.dart';
import '../data/txn_type.dart';

/// Fonts that include the ₹ sign.
class PdfFonts {
  PdfFonts(this.regular, this.bold);
  final pw.Font regular;
  final pw.Font bold;

  factory PdfFonts.fromBytes(ByteData regular, ByteData bold) =>
      PdfFonts(pw.Font.ttf(regular), pw.Font.ttf(bold));

  pw.ThemeData get theme => pw.ThemeData.withFont(base: regular, bold: bold);
}

const _brand = PdfColor.fromInt(0xFF1F4FD1);
const _muted = PdfColor.fromInt(0xFF5F6B7A);
const _line = PdfColor.fromInt(0xFFD5DBE5);
const _shade = PdfColor.fromInt(0xFFF1F4FA);

String pdfTitle(TxnType type, BusinessProfile b) => switch (type) {
      TxnType.saleInvoice => b.isGstRegistered ? 'TAX INVOICE' : 'INVOICE',
      TxnType.estimate => 'ESTIMATE / QUOTATION',
      TxnType.deliveryChallan => 'DELIVERY CHALLAN',
      TxnType.saleReturn => 'CREDIT NOTE',
      TxnType.purchaseBill => 'PURCHASE BILL',
      TxnType.purchaseOrder => 'PURCHASE ORDER',
      TxnType.purchaseReturn => 'DEBIT NOTE',
      _ => type.label.toUpperCase(),
    };

/// UPI deep link used for the payment QR code.
String upiLink({required String upiId, required String payee, required double amount, required String note}) {
  final params = {
    'pa': upiId,
    'pn': payee,
    if (amount > 0) 'am': amount.toStringAsFixed(2),
    'cu': 'INR',
    'tn': note,
  };
  return 'upi://pay?${params.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';
}

Future<Uint8List> buildDocumentPdf(BusinessProfile b, TxnWithLines doc, PdfFonts fonts,
    {PdfPageFormat format = PdfPageFormat.a4}) async {
  final t = doc.txn;
  final type = doc.type;
  final pdf = pw.Document(title: '${pdfTitle(type, b)} ${docNumber(t)}', author: b.name);
  final small = pw.TextStyle(fontSize: 8, color: _muted);
  const body = pw.TextStyle(fontSize: 9);
  final bold = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold);
  final purchaseSide = type.side == TxnSide.purchase;
  final balance = round2(t.total - t.paid);
  final showUpi = b.showUpiQr && b.upiId.isNotEmpty && type == TxnType.saleInvoice;

  // Rate-wise tax summary.
  final byRate = <double, TaxBucket>{};
  for (final l in doc.lines) {
    final bucket = byRate.putIfAbsent(l.taxRate, TaxBucket.new);
    bucket.taxable = round2(bucket.taxable + l.taxable);
    bucket.cgst = round2(bucket.cgst + l.cgst);
    bucket.sgst = round2(bucket.sgst + l.sgst);
    bucket.igst = round2(bucket.igst + l.igst);
  }
  final rates = byRate.keys.toList()..sort();

  pw.Widget partyBox(String heading, String name, String address, String gstin, String phone, String state) =>
      pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(4)),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(heading, style: small),
              pw.SizedBox(height: 2),
              pw.Text(name.isEmpty ? 'Cash' : name, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
              if (address.isNotEmpty) pw.Text(address, style: body),
              if (phone.isNotEmpty) pw.Text('Phone: $phone', style: body),
              if (gstin.isNotEmpty) pw.Text('GSTIN: $gstin', style: bold),
              if (state.isNotEmpty) pw.Text('State: $state', style: body),
            ],
          ),
        ),
      );

  final headers = ['#', 'Item', 'HSN/SAC', 'Qty', 'Rate', 'Disc.', 'Taxable', 'GST', 'Amount'];
  final rows = <List<String>>[
    for (var i = 0; i < doc.lines.length; i++)
      [
        '${i + 1}',
        doc.lines[i].description.isEmpty ? doc.lines[i].name : '${doc.lines[i].name}\n${doc.lines[i].description}',
        doc.lines[i].hsn,
        '${qtyFmt(doc.lines[i].qty)} ${doc.lines[i].unit}',
        inrPlain(doc.lines[i].rate),
        doc.lines[i].discount == 0 ? '-' : inrPlain(doc.lines[i].discount),
        inrPlain(doc.lines[i].taxable),
        '${rateLabel(doc.lines[i].taxRate)}\n${inrPlain(doc.lines[i].cgst + doc.lines[i].sgst + doc.lines[i].igst)}',
        inrPlain(doc.lines[i].total),
      ],
  ];

  pw.Widget totalRow(String label, String value, {bool strong = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
        child: pw.Row(children: [
          pw.Expanded(child: pw.Text(label, style: strong ? pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold) : body)),
          pw.Text(value, style: strong ? pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold) : body),
        ]),
      );

  pdf.addPage(
    pw.MultiPage(
      pageFormat: format,
      theme: fonts.theme,
      margin: const pw.EdgeInsets.all(28),
      footer: (ctx) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('Generated with ApexBooks', style: small),
          pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: small),
        ],
      ),
      build: (ctx) => [
        // Header
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(b.name, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: _brand)),
                  if (b.address.isNotEmpty) pw.Text(b.address, style: body),
                  if (b.phone.isNotEmpty || b.email.isNotEmpty)
                    pw.Text([if (b.phone.isNotEmpty) 'Phone: ${b.phone}', if (b.email.isNotEmpty) b.email].join('  |  '), style: body),
                  if (b.gstin.isNotEmpty) pw.Text('GSTIN: ${b.gstin}', style: bold),
                  pw.Text('State: ${stateByCode(b.stateCode)?.label ?? ''}', style: body),
                ],
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(pdfTitle(type, b), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                if (type == TxnType.saleInvoice) pw.Text('Original for recipient', style: small),
                pw.SizedBox(height: 6),
                pw.Text('No: ${docNumber(t)}', style: bold),
                pw.Text('Date: ${dateShort(t.date)}', style: body),
                if (t.dueDate != null)
                  pw.Text('${type == TxnType.estimate ? 'Valid till' : 'Due date'}: ${dateShort(t.dueDate!)}', style: body),
                if (t.refNo.isNotEmpty) pw.Text('Ref: ${t.refNo}', style: body),
                if (t.placeOfSupply.isNotEmpty)
                  pw.Text('Place of supply: ${stateByCode(t.placeOfSupply)?.label ?? t.placeOfSupply}', style: body),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 12),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            partyBox(purchaseSide ? 'Supplier' : 'Bill to', t.partyName, t.billingAddress, t.partyGstin, t.partyPhone,
                stateName(t.placeOfSupply)),
            if (!purchaseSide && t.shippingAddress.isNotEmpty && t.shippingAddress != t.billingAddress) ...[
              pw.SizedBox(width: 8),
              partyBox('Ship to', t.partyName, t.shippingAddress, '', '', ''),
            ],
          ],
        ),
        pw.SizedBox(height: 12),
        pw.TableHelper.fromTextArray(
          headers: headers,
          data: rows,
          headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: _brand),
          cellStyle: const pw.TextStyle(fontSize: 8),
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          border: pw.TableBorder.symmetric(inside: const pw.BorderSide(color: _line, width: 0.5)),
          oddRowDecoration: const pw.BoxDecoration(color: _shade),
          columnWidths: {
            0: const pw.FixedColumnWidth(18),
            1: const pw.FlexColumnWidth(3.2),
            2: const pw.FlexColumnWidth(1.2),
            3: const pw.FlexColumnWidth(1.2),
            4: const pw.FlexColumnWidth(1.3),
            5: const pw.FlexColumnWidth(1),
            6: const pw.FlexColumnWidth(1.4),
            7: const pw.FlexColumnWidth(1.2),
            8: const pw.FlexColumnWidth(1.5),
          },
          cellAlignments: {
            0: pw.Alignment.centerLeft,
            1: pw.Alignment.centerLeft,
            2: pw.Alignment.centerLeft,
            3: pw.Alignment.centerRight,
            4: pw.Alignment.centerRight,
            5: pw.Alignment.centerRight,
            6: pw.Alignment.centerRight,
            7: pw.Alignment.centerRight,
            8: pw.Alignment.centerRight,
          },
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 6,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Tax summary', style: bold),
                  pw.SizedBox(height: 4),
                  pw.TableHelper.fromTextArray(
                    headers: t.interState
                        ? ['Rate', 'Taxable', 'IGST', 'Total tax']
                        : ['Rate', 'Taxable', 'CGST', 'SGST', 'Total tax'],
                    data: [
                      for (final r in rates)
                        t.interState
                            ? [rateLabel(r), inrPlain(byRate[r]!.taxable), inrPlain(byRate[r]!.igst), inrPlain(byRate[r]!.tax)]
                            : [
                                rateLabel(r),
                                inrPlain(byRate[r]!.taxable),
                                inrPlain(byRate[r]!.cgst),
                                inrPlain(byRate[r]!.sgst),
                                inrPlain(byRate[r]!.tax),
                              ],
                    ],
                    headerStyle: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                    headerDecoration: const pw.BoxDecoration(color: _shade),
                    cellStyle: const pw.TextStyle(fontSize: 7.5),
                    cellPadding: const pw.EdgeInsets.all(3),
                    border: pw.TableBorder.all(color: _line, width: 0.5),
                    cellAlignment: pw.Alignment.centerRight,
                  ),
                  pw.SizedBox(height: 8),
                  pw.Text('Amount in words', style: small),
                  pw.Text(amountInWords(t.total), style: bold),
                ],
              ),
            ),
            pw.SizedBox(width: 16),
            pw.Expanded(
              flex: 4,
              child: pw.Column(
                children: [
                  if (t.discount > 0) totalRow('Discount', '- ${inr(t.discount)}'),
                  totalRow('Taxable amount', inr(t.taxable)),
                  if (t.interState)
                    totalRow('IGST', inr(t.igst))
                  else ...[
                    totalRow('CGST', inr(t.cgst)),
                    totalRow('SGST', inr(t.sgst)),
                  ],
                  if (t.additionalCharges != 0) totalRow('Additional charges', inr(t.additionalCharges)),
                  if (t.roundOff != 0) totalRow('Round off', inr(t.roundOff)),
                  pw.Divider(color: _line),
                  totalRow('Total', inr(t.total), strong: true),
                  if (!type.isDraftLike && t.paid > 0) totalRow(type.paidLabel, inr(t.paid)),
                  if (!type.isDraftLike && t.paid > 0) totalRow('Balance', inr(balance), strong: true),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 14),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  if (b.showBankDetails && b.hasBankDetails && !purchaseSide) ...[
                    pw.Text('Bank details', style: bold),
                    if (b.accountHolder.isNotEmpty) pw.Text('Name: ${b.accountHolder}', style: body),
                    if (b.bankName.isNotEmpty) pw.Text('Bank: ${b.bankName}', style: body),
                    pw.Text('A/c no: ${b.accountNo}', style: body),
                    if (b.ifsc.isNotEmpty) pw.Text('IFSC: ${b.ifsc}', style: body),
                    pw.SizedBox(height: 8),
                  ],
                  if (t.notes.isNotEmpty) ...[
                    pw.Text('Notes', style: bold),
                    pw.Text(t.notes, style: body),
                    pw.SizedBox(height: 8),
                  ],
                  if (t.terms.isNotEmpty) ...[
                    pw.Text('Terms and conditions', style: bold),
                    pw.Text(t.terms, style: small),
                  ],
                ],
              ),
            ),
            if (showUpi)
              pw.Container(
                margin: const pw.EdgeInsets.symmetric(horizontal: 12),
                child: pw.Column(
                  children: [
                    pw.BarcodeWidget(
                      barcode: pw.Barcode.qrCode(),
                      drawText: false,
                      data: upiLink(
                          upiId: b.upiId,
                          payee: b.name,
                          amount: balance > 0 ? balance : t.total,
                          note: 'Invoice ${docNumber(t)}'),
                      width: 80,
                      height: 80,
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text('Scan to pay via UPI', style: small),
                    pw.Text(b.upiId, style: small),
                  ],
                ),
              ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text('For ${b.name}', style: bold),
                pw.SizedBox(height: 36),
                if (b.signatory.isNotEmpty) pw.Text(b.signatory, style: body),
                pw.Text('Authorised signatory', style: small),
              ],
            ),
          ],
        ),
      ],
    ),
  );
  return pdf.save();
}

Future<Uint8List> buildStatementPdf(BusinessProfile b, Party p, List<LedgerEntry> entries, PdfFonts fonts) async {
  final pdf = pw.Document(title: 'Statement ${p.name}', author: b.name);
  const body = pw.TextStyle(fontSize: 9);
  final closing = entries.isEmpty ? 0.0 : entries.last.balance;
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: fonts.theme,
      margin: const pw.EdgeInsets.all(28),
      build: (ctx) => [
        pw.Text(b.name, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: _brand)),
        if (b.gstin.isNotEmpty) pw.Text('GSTIN: ${b.gstin}', style: body),
        pw.SizedBox(height: 10),
        pw.Text('Party statement', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
        pw.Text(p.name, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        if (p.gstin.isNotEmpty) pw.Text('GSTIN: ${p.gstin}', style: body),
        if (p.phone.isNotEmpty) pw.Text('Phone: ${p.phone}', style: body),
        pw.Text('As of ${dateFmt(DateTime.now())}', style: body),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headers: ['Date', 'Particulars', 'Debit', 'Credit', 'Balance'],
          data: [
            for (final e in entries)
              [
                dateShort(e.date),
                e.label,
                e.debit == 0 ? '' : inrPlain(e.debit),
                e.credit == 0 ? '' : inrPlain(e.credit),
                '${inrPlain(e.balance.abs())} ${e.balance >= 0 ? 'Dr' : 'Cr'}',
              ],
          ],
          headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: _brand),
          cellStyle: const pw.TextStyle(fontSize: 8.5),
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
          child: pw.Text(
            closing > 0
                ? 'Closing balance: ${inr(closing)} receivable from ${p.name}'
                : closing < 0
                    ? 'Closing balance: ${inr(-closing)} payable to ${p.name}'
                    : 'Account settled',
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
        ),
      ],
    ),
  );
  return pdf.save();
}
