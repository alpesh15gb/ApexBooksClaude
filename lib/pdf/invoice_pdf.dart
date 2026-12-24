import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/amount_in_words.dart';
import '../core/format.dart';
import '../core/gst.dart';
import '../core/indian_states.dart';
import '../core/transport.dart';
import '../data/books.dart';
import '../data/business.dart';
import '../data/db.dart';
import '../data/repos.dart';
import '../data/txn_type.dart';

part 'invoice_pdf_gst.dart';
part 'invoice_pdf_ruled.dart';
part 'invoice_pdf_minimal.dart';

/// Fonts that include the ₹ sign.
class PdfFonts {
  PdfFonts(this.regular, this.bold);
  final pw.Font regular;
  final pw.Font bold;

  factory PdfFonts.fromBytes(ByteData regular, ByteData bold) => PdfFonts(pw.Font.ttf(regular), pw.Font.ttf(bold));

  pw.ThemeData get theme => pw.ThemeData.withFont(base: regular, bold: bold);
}

/// Setting key holding the chosen layout.
const invoiceTemplateKey = 'invoice.template';

/// Visual layout used for invoices and other documents. The order here is
/// the order of the picker in Settings; the stored value is [name], so the
/// order can change without touching saved settings.
enum InvoiceTemplate {
  classic('Classic', 'Traditional GST layout with ruled tables'),
  gstDetailed('GST detailed', 'Boxed layout with CGST and SGST columns and an HSN summary'),
  modern('Modern', 'Brand colour band and bold totals'),
  minimal('Minimal', 'Plain black and white, prints cleanly on any printer'),
  ruled('Ruled', 'Full page bill with ruled columns, in black and white'),
  ruledColour('Ruled colour', 'Full page bill with ruled columns and a navy heading'),
  compact('Thermal 80 mm', 'Receipt for 3 inch thermal roll printers'),
  thermal58('Thermal 58 mm', 'Receipt for 2 inch thermal roll printers');

  const InvoiceTemplate(this.label, this.description);
  final String label;
  final String description;

  /// True for the receipt layouts made for roll printers.
  bool get isThermal => this == compact || this == thermal58;

  /// Reads the `invoice.template` setting value; unknown or empty -> classic.
  ///
  /// Matching ignores case and surrounding spaces, so 'COMPACT' and
  /// ' Modern ' are accepted.
  static InvoiceTemplate parse(String? v) {
    final key = v?.trim().toLowerCase() ?? '';
    for (final t in InvoiceTemplate.values) {
      if (t.name.toLowerCase() == key) return t;
    }
    return InvoiceTemplate.classic;
  }

  static InvoiceTemplate fromSettings(Map<String, String> settings) => parse(settings[invoiceTemplateKey]);
}

// Palette: brand indigo with slate greys.
const _brand = PdfColor.fromInt(0xFF4F46E5);
const _violet = PdfColor.fromInt(0xFF7C3AED);
const _brandDark = PdfColor.fromInt(0xFF3730A3);
const _brandTint = PdfColor.fromInt(0xFFEEF2FF);
const _brandSoft = PdfColor.fromInt(0xFFE0E7FF);
const _ink = PdfColor.fromInt(0xFF0F172A);
const _body = PdfColor.fromInt(0xFF334155);
const _muted = PdfColor.fromInt(0xFF64748B);
const _line = PdfColor.fromInt(0xFFE2E8F0);
const _shade = PdfColor.fromInt(0xFFF8FAFC);
const _paidGreen = PdfColor.fromInt(0xFF15803D);
const _voidRed = PdfColor.fromInt(0xFFB91C1C);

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
  final params = {'pa': upiId, 'pn': payee, if (amount > 0) 'am': amount.toStringAsFixed(2), 'cu': 'INR', 'tn': note};
  return 'upi://pay?${params.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';
}

/// A stored picture (base64 PNG or JPEG), or null when it is missing or
/// damaged, so a bad picture never stops a document from printing.
pw.MemoryImage? _storedImage(String base64) {
  if (base64.isEmpty) return null;
  try {
    final bytes = base64Decode(base64);
    final png = bytes.length > 8 && bytes[0] == 0x89 && bytes[1] == 0x50;
    final jpg = bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8;
    if (!png && !jpg) return null;
    return pw.MemoryImage(bytes);
  } catch (_) {
    return null;
  }
}

/// The saved signature picture, or blank space to sign by hand.
pw.Widget _signature(BusinessProfile b, double height) {
  final img = _storedImage(b.signatureImage);
  if (img == null) return pw.SizedBox(height: height);
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 4),
    child: pw.SizedBox(height: height + 8, width: 140, child: pw.Image(img, fit: pw.BoxFit.contain)),
  );
}

/// The company logo fitted in a box, or null when there is none.
pw.Widget? _logo(BusinessProfile b, {required double height, double? width}) {
  final img = _storedImage(b.logoImage);
  if (img == null) return null;
  return pw.SizedBox(
    height: height,
    width: width ?? height * 2.4,
    child: pw.Image(img, fit: pw.BoxFit.contain, alignment: pw.Alignment.centerLeft),
  );
}

/// Whether [type] carries a vehicle number and a transporter.
bool hasTransport(TxnType type) => type == TxnType.saleInvoice || type == TxnType.deliveryChallan;

/// What is still to be paid on a document: [due] when the caller knows it
/// from the books (later payments and returns count), else the total less
/// what was paid with it. Nothing on a cancelled or deleted one.
double documentBalance(TxnWithLines doc, {double? due}) {
  final t = doc.txn;
  if (!isActive(t) || doc.type.isDraftLike) return 0;
  final left = due ?? round2(t.total - t.paid);
  return left <= 0.009 ? 0 : left;
}

/// The rows under a document's total: what was received or paid so far and
/// the balance. None when nothing was, or when nothing is payable on it.
List<(String, String)> settlementRows(TxnWithLines doc, {double? due}) {
  final t = doc.txn;
  if (!isActive(t) || doc.type.isDraftLike) return const [];
  final balance = documentBalance(doc, due: due);
  final extra = round2(t.paid - t.total);
  final settled = extra > 0.009 ? t.paid : round2(t.total - balance);
  if (settled <= 0.009) return const [];
  return [
    (doc.type.paidLabel, inr(settled)),
    if (extra > 0.009) ('Extra, kept as advance', inr(extra)),
    ('Balance', inr(balance)),
  ];
}

/// The UPI link for the balance of an invoice, or null when there is no UPI
/// ID to pay to or nothing left to pay.
String? documentUpiLink(BusinessProfile b, TxnWithLines doc, {double? due}) {
  final balance = documentBalance(doc, due: due);
  if (!b.showUpiQr || b.upiId.isEmpty || doc.type != TxnType.saleInvoice || balance <= 0) return null;
  return upiLink(upiId: b.upiId, payee: b.name, amount: balance, note: 'Invoice ${docNumber(doc.txn)}');
}

/// The rows above the total of a saved document, see [totalRows].
List<(String, String)> documentTotalRows(TxnWithLines doc, {required bool gst}) {
  final t = doc.txn;
  final lineDiscounts = [
    for (final l in doc.lines) discountBeforeTax(l.discount, l.taxRate, priceIncludesTax: l.priceIncludesTax),
  ];
  return totalRows(
    gst: gst,
    interState: t.interState,
    taxable: t.taxable,
    discountExTax: doc.lines.isEmpty ? t.discount : round2(lineDiscounts.fold(0.0, (a, x) => a + x)),
    discountHasGst: doc.lines.any((l) => l.discount > 0 && l.priceIncludesTax && l.taxRate > 0),
    cgst: t.cgst,
    sgst: t.sgst,
    igst: t.igst,
    charges: t.additionalCharges,
    roundOff: t.roundOff,
  );
}

/// One row of the HSN/SAC-wise tax summary.
class _HsnRow {
  _HsnRow(this.hsn, this.rate);
  final String hsn;
  final double rate;
  final TaxBucket tax = TaxBucket();
}

/// Everything the templates show, read from the stored document. No GST maths
/// happens here beyond adding up the stored per-line values by rate.
class _DocData {
  _DocData(this.b, this.doc, {double? due}) : balance = documentBalance(doc, due: due) {
    for (final l in doc.lines) {
      final bucket = byRate.putIfAbsent(l.taxRate, TaxBucket.new);
      bucket.taxable = round2(bucket.taxable + l.taxable);
      bucket.cgst = round2(bucket.cgst + l.cgst);
      bucket.sgst = round2(bucket.sgst + l.sgst);
      bucket.igst = round2(bucket.igst + l.igst);
    }
    rates = byRate.keys.toList()..sort();
  }

  final BusinessProfile b;
  final TxnWithLines doc;
  final byRate = <double, TaxBucket>{};
  late final List<double> rates;

  /// Tax grouped by HSN/SAC code and rate, in the order the codes appear.
  List<_HsnRow> get hsnRows {
    final rows = <String, _HsnRow>{};
    for (final l in lines) {
      final row = rows.putIfAbsent('${l.hsn}|${l.taxRate}', () => _HsnRow(l.hsn, l.taxRate));
      row.tax.taxable = round2(row.tax.taxable + l.taxable);
      row.tax.cgst = round2(row.tax.cgst + l.cgst);
      row.tax.sgst = round2(row.tax.sgst + l.sgst);
      row.tax.igst = round2(row.tax.igst + l.igst);
    }
    return rows.values.toList();
  }

  /// False when no line carries any tax, so tax columns can be left out.
  bool get hasTax => t.cgst + t.sgst + t.igst != 0 || lines.any((l) => l.taxRate != 0);

  /// Whether the document has anything to do with GST: the business is
  /// registered, or tax was charged when it was made. Without it no format
  /// prints a tax column, tax rows, HSN codes or the place of supply.
  bool get gst => b.isGstRegistered || hasTax;
  bool get hasHsn => gst && lines.any((l) => l.hsn.isNotEmpty);
  bool get hasLineDiscount => lines.any((l) => l.discount != 0);
  /// Place of supply as "Maharashtra (27)", the way GST returns write it.
  String get placeOfSupplyWithCode {
    if (!gst) return '';
    final st = stateByCode(t.placeOfSupply);
    return st == null ? t.placeOfSupply : '${st.name} (${t.placeOfSupply})';
  }

  Txn get t => doc.txn;
  TxnType get type => doc.type;
  List<TxnLine> get lines => doc.lines;
  String get title => pdfTitle(type, b);
  String get number => docNumber(t);
  bool get purchaseSide => type.side == TxnSide.purchase;

  /// Still to be paid, after everything received so far.
  final double balance;
  List<(String, String)> get settleRows => settlementRows(doc, due: balance);
  String? get upiData => documentUpiLink(b, doc, due: balance);
  bool get showUpi => upiData != null;

  /// Printed large across the page of a document that no longer counts.
  String? get voidMark => isDeleted(t) ? 'DELETED' : (isActive(t) ? null : 'CANCELLED');
  Transport get transport => hasTransport(type) ? Transport.parse(t.category) : const Transport();
  bool get showBank => b.showBankDetails && b.hasBankDetails && !purchaseSide;
  bool get showShipTo => !purchaseSide && t.shippingAddress.isNotEmpty && t.shippingAddress != t.billingAddress;
  String get partyHeading => purchaseSide ? 'Supplier' : 'Bill to';
  String get partyName => t.partyName.isEmpty ? 'Cash' : t.partyName;
  String get partyState => gst ? stateName(t.placeOfSupply) : '';
  String get businessState => stateByCode(b.stateCode)?.label ?? '';
  String get placeOfSupply => !gst || t.placeOfSupply.isEmpty ? '' : (stateByCode(t.placeOfSupply)?.label ?? t.placeOfSupply);
  String get dueLabel => type == TxnType.estimate ? 'Valid till' : 'Due date';
  String get contactLine =>
      [if (b.phone.isNotEmpty) 'Phone: ${b.phone}', if (b.email.isNotEmpty) b.email].join('  |  ');

  List<String> get taxHeaders =>
      t.interState ? ['Rate', 'Taxable', 'IGST', 'Total tax'] : ['Rate', 'Taxable', 'CGST', 'SGST', 'Total tax'];

  List<List<String>> get taxRows => [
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
  ];

  /// Columns to print, as places in the full table: tax ones only with GST.
  late final List<int> _cols = [
    for (var i = 0; i < _allHeaders.length; i++)
      if (gst || (i != 2 && i != 6 && i != 7)) i,
  ];

  static const _allHeaders = ['#', 'Item', 'HSN/SAC', 'Qty', 'Rate', 'Disc.', 'Taxable', 'GST', 'Amount'];

  List<String> get itemHeaders => [for (final c in _cols) _allHeaders[c]];
  Map<int, pw.TableColumnWidth> get itemWidths => {for (final (i, c) in _cols.indexed) i: _itemWidths[c]!};
  Map<int, pw.Alignment> get itemAlignments => {for (final (i, c) in _cols.indexed) i: _itemAlignments[c]!};

  List<List<String>> get itemRows => [
    for (var i = 0; i < lines.length; i++) [for (final c in _cols) _itemRow(i)[c]],
  ];

  List<String> _itemRow(int i) => [
        '${i + 1}',
        lines[i].description.isEmpty ? lines[i].name : '${lines[i].name}\n${lines[i].description}',
        lines[i].hsn,
        '${qtyFmt(lines[i].qty)} ${lines[i].unit}',
        inrPlain(lines[i].rate),
        lines[i].discount == 0 ? '-' : inrPlain(lines[i].discount),
        inrPlain(lines[i].taxable),
        '${rateLabel(lines[i].taxRate)}\n${inrPlain(lines[i].cgst + lines[i].sgst + lines[i].igst)}',
        inrPlain(lines[i].total),
      ];

  /// Rows shown above the grand total.
  late final List<(String, String)> subtotalRows = documentTotalRows(doc, gst: gst);

  /// Bank detail lines, label first.
  List<(String, String)> get bankRows => [
    if (b.accountHolder.isNotEmpty) ('Name', b.accountHolder),
    if (b.bankName.isNotEmpty) ('Bank', b.bankName),
    ('A/c no', b.accountNo),
    if (b.ifsc.isNotEmpty) ('IFSC', b.ifsc),
  ];

  static const _itemWidths = {
    0: pw.FixedColumnWidth(26),
    1: pw.FlexColumnWidth(3.2),
    2: pw.FlexColumnWidth(1.2),
    3: pw.FlexColumnWidth(1.2),
    4: pw.FlexColumnWidth(1.3),
    5: pw.FlexColumnWidth(1),
    6: pw.FlexColumnWidth(1.4),
    7: pw.FlexColumnWidth(1.2),
    8: pw.FlexColumnWidth(1.5),
  };

  static const _itemAlignments = {
    0: pw.Alignment.centerLeft,
    1: pw.Alignment.centerLeft,
    2: pw.Alignment.centerLeft,
    3: pw.Alignment.centerRight,
    4: pw.Alignment.centerRight,
    5: pw.Alignment.centerRight,
    6: pw.Alignment.centerRight,
    7: pw.Alignment.centerRight,
    8: pw.Alignment.centerRight,
  };
}

/// Prints [doc] in one of the layouts. [due] is what the books say is still
/// to be paid on it; pass it, so payments recorded later are on the paper.
Future<Uint8List> buildDocumentPdf(
  BusinessProfile b,
  TxnWithLines doc,
  PdfFonts fonts, {
  PdfPageFormat format = PdfPageFormat.a4,
  InvoiceTemplate template = InvoiceTemplate.classic,
  double? due,
}) async {
  final d = _DocData(b, doc, due: due);
  final pdf = pw.Document(title: '${d.title} ${d.number}', author: b.name);
  if (template == InvoiceTemplate.ruled || template == InvoiceTemplate.ruledColour) {
    for (final page in _ruledPages(d, fonts, format, colour: template == InvoiceTemplate.ruledColour)) {
      pdf.addPage(page);
    }
    return pdf.save();
  }
  pdf.addPage(switch (template) {
    InvoiceTemplate.ruled || InvoiceTemplate.ruledColour => throw StateError('Ruled layouts are paged above'),
    InvoiceTemplate.classic => _classicPage(d, fonts, format),
    InvoiceTemplate.modern => _modernPage(d, fonts, format),
    InvoiceTemplate.gstDetailed => _gstDetailedPage(d, fonts, format),
    InvoiceTemplate.minimal => _minimalPage(d, fonts, format),
    InvoiceTemplate.compact => _compactPage(d, fonts, format, rollWidth: PdfPageFormat.roll80.width),
    InvoiceTemplate.thermal58 => _compactPage(d, fonts, format, rollWidth: PdfPageFormat.roll57.width),
  });
  return pdf.save();
}

/// Page settings with the CANCELLED or DELETED mark over every page.
pw.PageTheme _pageTheme(
  _DocData d,
  PdfFonts fonts,
  PdfPageFormat format,
  pw.EdgeInsets margin, {
  pw.BuildCallback? background,
}) => pw.PageTheme(
  pageFormat: format,
  theme: fonts.theme,
  margin: margin,
  buildBackground: background,
  buildForeground: d.voidMark == null
      ? null
      : (ctx) => pw.FullPage(ignoreMargins: true, child: _voidMark(d.voidMark!, format.width)),
);

/// Large red words at a slant, see-through so the document stays readable.
pw.Widget _voidMark(String text, double pageWidth) => pw.Center(
  child: pw.Opacity(
    opacity: 0.3,
    child: pw.Transform.rotateBox(
      angle: 0.6,
      child: pw.Container(
        padding: pw.EdgeInsets.symmetric(horizontal: pageWidth * 0.03, vertical: pageWidth * 0.012),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _voidRed, width: pageWidth * 0.007)),
        child: pw.Text(
          text,
          style: pw.TextStyle(fontSize: pageWidth * 0.125, fontWeight: pw.FontWeight.bold, color: _voidRed),
        ),
      ),
    ),
  ),
);

pw.Widget _qr(String data, double size) =>
    pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), drawText: false, data: data, width: size, height: size);

// ---------------------------------------------------------------------------
// Classic: the original layout in the brand palette.
// ---------------------------------------------------------------------------

pw.Page _classicPage(_DocData d, PdfFonts fonts, PdfPageFormat format) {
  final b = d.b;
  final t = d.t;
  final type = d.type;
  const small = pw.TextStyle(fontSize: 8, color: _muted);
  const body = pw.TextStyle(fontSize: 9, color: _ink);
  final bold = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _ink);
  final strong = pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _ink);

  pw.Widget partyBox(String heading, String name, String address, String gstin, String phone, String state) =>
      pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _line),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                heading.toUpperCase(),
                style: pw.TextStyle(fontSize: 7, color: _brand, letterSpacing: 0.6, fontWeight: pw.FontWeight.bold),
              ),
              pw.SizedBox(height: 3),
              pw.Text(name, style: strong),
              if (address.isNotEmpty) pw.Text(address, style: body),
              if (phone.isNotEmpty) pw.Text('Phone: $phone', style: body),
              if (gstin.isNotEmpty) pw.Text('GSTIN: $gstin', style: bold),
              if (state.isNotEmpty) pw.Text('State: $state', style: body),
            ],
          ),
        ),
      );

  pw.Widget totalRow(String label, String value, {bool isStrong = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
    child: pw.Row(
      children: [
        pw.Expanded(child: pw.Text(label, style: isStrong ? strong : body)),
        pw.Text(value, style: isStrong ? strong : body),
      ],
    ),
  );

  return pw.MultiPage(
    pageTheme: _pageTheme(d, fonts, format, const pw.EdgeInsets.all(28)),
    maxPages: 100,
    footer: (ctx) => pw.Container(
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _line, width: 0.5)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('Generated with ApexBooks', style: small),
          pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: small),
        ],
      ),
    ),
    build: (ctx) => [
      // Header
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          if (_logo(b, height: 52, width: 110) case final logo?) ...[logo, pw.SizedBox(width: 12)],
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  b.name,
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: _brand),
                ),
                if (b.address.isNotEmpty) pw.Text(b.address, style: body),
                if (d.contactLine.isNotEmpty) pw.Text(d.contactLine, style: body),
                if (b.gstin.isNotEmpty) pw.Text('GSTIN: ${b.gstin}', style: bold),
                pw.Text('State: ${d.businessState}', style: body),
              ],
            ),
          ),
          pw.SizedBox(width: 12),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                d.title,
                style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: _ink),
              ),
              if (type == TxnType.saleInvoice) pw.Text('Original for recipient', style: small),
              pw.SizedBox(height: 6),
              pw.Text('No: ${d.number}', style: bold),
              pw.Text('Date: ${dateShort(t.date)}', style: body),
              if (t.dueDate != null) pw.Text('${d.dueLabel}: ${dateShort(t.dueDate!)}', style: body),
              if (t.refNo.isNotEmpty) pw.Text('Ref: ${t.refNo}', style: body),
              if (d.placeOfSupply.isNotEmpty) pw.Text('Place of supply: ${d.placeOfSupply}', style: body),
              for (final r in d.transport.rows) pw.Text('${r.$1}: ${r.$2}', style: body),
            ],
          ),
        ],
      ),
      pw.SizedBox(height: 8),
      pw.Container(height: 2, color: _brand),
      pw.SizedBox(height: 10),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          partyBox(d.partyHeading, d.partyName, t.billingAddress, t.partyGstin, t.partyPhone, d.partyState),
          if (d.showShipTo) ...[pw.SizedBox(width: 8), partyBox('Ship to', d.partyName, t.shippingAddress, '', '', '')],
        ],
      ),
      pw.SizedBox(height: 12),
      pw.TableHelper.fromTextArray(
        headers: d.itemHeaders,
        data: d.itemRows,
        headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
        headerDecoration: const pw.BoxDecoration(color: _brand),
        cellStyle: const pw.TextStyle(fontSize: 8, color: _ink),
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        border: pw.TableBorder.symmetric(inside: const pw.BorderSide(color: _line, width: 0.5)),
        oddRowDecoration: const pw.BoxDecoration(color: _shade),
        columnWidths: d.itemWidths,
        cellAlignments: d.itemAlignments,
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
                if (d.gst) pw.Text('Tax summary', style: bold),
                if (d.gst) pw.SizedBox(height: 4),
                if (d.gst) pw.TableHelper.fromTextArray(
                  headers: d.taxHeaders,
                  data: d.taxRows,
                  headerStyle: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: _ink),
                  headerDecoration: const pw.BoxDecoration(color: _shade),
                  cellStyle: const pw.TextStyle(fontSize: 7.5, color: _ink),
                  cellPadding: const pw.EdgeInsets.all(3),
                  border: pw.TableBorder.all(color: _line, width: 0.5),
                  cellAlignment: pw.Alignment.centerRight,
                ),
                if (d.gst) pw.SizedBox(height: 8),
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
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 6),
                  child: pw.Column(children: [for (final r in d.subtotalRows) totalRow(r.$1, r.$2)]),
                ),
                pw.SizedBox(height: 4),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: pw.BoxDecoration(color: _brandTint, borderRadius: pw.BorderRadius.circular(4)),
                  child: totalRow('Total', inr(t.total), isStrong: true),
                ),
                if (d.settleRows.isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 6),
                    child: pw.Column(
                      children: [
                        for (final r in d.settleRows) totalRow(r.$1, r.$2, isStrong: r.$1 == 'Balance'),
                      ],
                    ),
                  ),
                ],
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
                if (d.showBank) ...[
                  pw.Text('Bank details', style: bold),
                  for (final r in d.bankRows) pw.Text('${r.$1}: ${r.$2}', style: body),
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
          if (d.showUpi)
            pw.Container(
              margin: const pw.EdgeInsets.symmetric(horizontal: 12),
              child: pw.Column(
                children: [
                  _qr(d.upiData!, 80),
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
              _signature(b, 36),
              if (b.signatory.isNotEmpty) pw.Text(b.signatory, style: body),
              pw.Text('Authorised signatory', style: small),
            ],
          ),
        ],
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Modern: brand band, cards and soft tables.
// ---------------------------------------------------------------------------

pw.Page _modernPage(_DocData d, PdfFonts fonts, PdfPageFormat format) {
  final b = d.b;
  final t = d.t;
  final type = d.type;
  const margin = 32.0;
  const bandHeight = 120.0;
  const onBrand = _brandSoft;
  const small = pw.TextStyle(fontSize: 7.5, color: _muted);
  const body = pw.TextStyle(fontSize: 8.5, color: _body, lineSpacing: 1.5);
  final bold = pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _ink);
  final radius = pw.BorderRadius.circular(10);

  pw.Widget eyebrow(String text, {PdfColor color = _muted}) => pw.Text(
    text.toUpperCase(),
    style: pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: color, letterSpacing: 0.9),
  );

  pw.Widget card({required pw.Widget child, PdfColor color = PdfColors.white, PdfColor border = _line}) => pw.Container(
    padding: const pw.EdgeInsets.all(12),
    decoration: pw.BoxDecoration(
      color: color,
      borderRadius: radius,
      border: pw.Border.all(color: border, width: 0.8),
    ),
    child: child,
  );

  pw.Widget partyCard(String heading, String name, List<String> lines, {String gstin = ''}) => pw.Expanded(
    child: card(
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          eyebrow(heading, color: _brand),
          pw.SizedBox(height: 5),
          pw.Text(
            name,
            style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: _ink),
          ),
          pw.SizedBox(height: 3),
          for (final l in lines)
            if (l.isNotEmpty) pw.Text(l, style: body),
          if (gstin.isNotEmpty) ...[pw.SizedBox(height: 3), pw.Text('GSTIN $gstin', style: bold)],
        ],
      ),
    ),
  );

  pw.Widget meta(String label, String value, {int flex = 1}) => pw.Expanded(
    flex: flex,
    child: pw.Padding(
      padding: const pw.EdgeInsets.only(right: 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          eyebrow(label),
          pw.SizedBox(height: 4),
          if (flex == 1)
            pw.FittedBox(
              fit: pw.BoxFit.scaleDown,
              alignment: pw.Alignment.centerLeft,
              child: pw.Text(
                value,
                maxLines: 1,
                style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _ink),
              ),
            )
          else
            pw.Text(
              value,
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _ink),
            ),
        ],
      ),
    ),
  );

  pw.Widget totalRow(String label, String value, {pw.TextStyle? style}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
    child: pw.Row(
      children: [
        pw.Expanded(
          child: pw.Text(label, style: style ?? const pw.TextStyle(fontSize: 8.5, color: _muted)),
        ),
        pw.Text(
          value,
          style: style ?? pw.TextStyle(fontSize: 8.5, color: _ink, fontWeight: pw.FontWeight.bold),
        ),
      ],
    ),
  );

  final plainTotal = type.isDraftLike || d.voidMark != null;
  final highlightLabel = plainTotal ? 'Total' : (d.purchaseSide ? 'Balance payable' : 'Amount due');
  final highlightAmount = plainTotal ? t.total : d.balance;
  final highlightNote = d.voidMark != null
      ? (isDeleted(t) ? 'Deleted' : 'Cancelled')
      : !type.isDraftLike && d.balance <= 0 && t.total > 0
      ? 'Paid in full'
      : t.dueDate != null
      ? '${d.dueLabel} ${dateShort(t.dueDate!)}'
      : 'Dated ${dateShort(t.date)}';

  final metaItems = [
    meta('Issue date', dateShort(t.date)),
    if (t.dueDate != null) meta(d.dueLabel, dateShort(t.dueDate!)),
    if (t.refNo.isNotEmpty) meta('Reference', t.refNo),
    if (d.placeOfSupply.isNotEmpty) meta('Place of supply', d.placeOfSupply, flex: 2),
  ];

  return pw.MultiPage(
    pageTheme: _pageTheme(
      d,
      fonts,
      format,
      const pw.EdgeInsets.fromLTRB(margin, 28, margin, 24),
      background: (ctx) => ctx.pageNumber != 1
          ? pw.SizedBox()
          : pw.FullPage(
              ignoreMargins: true,
              child: pw.Align(
                alignment: pw.Alignment.topCenter,
                child: pw.Container(
                  height: bandHeight,
                  decoration: const pw.BoxDecoration(
                    gradient: pw.LinearGradient(
                      colors: [_brand, _violet],
                      begin: pw.Alignment.centerLeft,
                      end: pw.Alignment.centerRight,
                    ),
                  ),
                ),
              ),
            ),
    ),
    maxPages: 100,
    header: (ctx) => ctx.pageNumber == 1
        ? pw.SizedBox()
        : pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 12),
            padding: const pw.EdgeInsets.only(bottom: 6),
            decoration: const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: _brand, width: 1.2)),
            ),
            child: pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Text(
                    b.name,
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _brand),
                  ),
                ),
                pw.Text('${d.title}  ${d.number}', style: small),
              ],
            ),
          ),
    footer: (ctx) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 12),
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _line, width: 0.6)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.RichText(
            text: pw.TextSpan(
              style: small,
              children: [
                const pw.TextSpan(text: 'Generated with '),
                pw.TextSpan(
                  text: 'ApexBooks',
                  style: pw.TextStyle(color: _brand, fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
          ),
          pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: small),
        ],
      ),
    ),
    build: (ctx) => [
      // Content sitting on the brand band.
      pw.Container(
        height: bandHeight - 28,
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            if (_logo(b, height: 46, width: 96) case final logo?) ...[
              pw.Container(
                padding: const pw.EdgeInsets.all(6),
                decoration: pw.BoxDecoration(color: PdfColors.white, borderRadius: pw.BorderRadius.circular(8)),
                child: logo,
              ),
              pw.SizedBox(width: 14),
            ],
            pw.Expanded(
              child: pw.Column(
                mainAxisSize: pw.MainAxisSize.min,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    b.name,
                    maxLines: 2,
                    overflow: pw.TextOverflow.clip,
                    style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    [
                      if (b.gstin.isNotEmpty) 'GSTIN ${b.gstin}',
                      if (d.businessState.isNotEmpty) d.businessState,
                    ].join('   ·   '),
                    style: const pw.TextStyle(fontSize: 8.5, color: onBrand),
                  ),
                ],
              ),
            ),
            pw.SizedBox(width: 16),
            pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  d.title,
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: onBrand, letterSpacing: 1.6),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  d.number,
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                ),
                pw.SizedBox(height: 2),
                pw.Text(dateShort(t.date), style: const pw.TextStyle(fontSize: 9, color: PdfColors.white)),
                if (type == TxnType.saleInvoice) ...[
                  pw.SizedBox(height: 3),
                  pw.Text('Original for recipient', style: const pw.TextStyle(fontSize: 7, color: onBrand)),
                ],
              ],
            ),
          ],
        ),
      ),
      pw.SizedBox(height: 20),
      // Key dates and the amount highlight.
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Container(
              height: 60,
              padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: pw.BoxDecoration(
                color: _shade,
                borderRadius: radius,
                border: pw.Border.all(color: _line, width: 0.8),
              ),
              child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: metaItems),
            ),
          ),
          pw.SizedBox(width: 12),
          pw.Container(
            width: 168,
            height: 60,
            padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: pw.BoxDecoration(
              color: _brandTint,
              borderRadius: radius,
              border: pw.Border.all(color: _brandSoft),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                eyebrow(highlightLabel, color: _brand),
                pw.Text(
                  inr(highlightAmount),
                  style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: _brandDark),
                ),
                pw.Text(
                  highlightNote,
                  style: pw.TextStyle(
                    fontSize: 7.5,
                    color: highlightNote == 'Paid in full' ? _paidGreen : _muted,
                    fontWeight: highlightNote == 'Paid in full' ? pw.FontWeight.bold : pw.FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      if (d.transport.rows.isNotEmpty) ...[
        pw.SizedBox(height: 8),
        pw.Text([for (final r in d.transport.rows) '${r.$1}: ${r.$2}'].join('   ·   '), style: body),
      ],
      pw.SizedBox(height: 12),
      // Parties.
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          partyCard(d.purchaseSide ? 'Buyer' : 'From', b.name, [
            b.address,
            if (b.phone.isNotEmpty) 'Phone: ${b.phone}',
            b.email,
            if (d.businessState.isNotEmpty) 'State: ${d.businessState}',
          ], gstin: b.gstin),
          pw.SizedBox(width: 12),
          partyCard(d.partyHeading, d.partyName, [
            t.billingAddress,
            if (t.partyPhone.isNotEmpty) 'Phone: ${t.partyPhone}',
            if (d.partyState.isNotEmpty) 'State: ${d.partyState}',
          ], gstin: t.partyGstin),
          if (d.showShipTo) ...[
            pw.SizedBox(width: 12),
            partyCard('Ship to', d.partyName, [t.shippingAddress]),
          ],
        ],
      ),
      pw.SizedBox(height: 16),
      // Items.
      pw.TableHelper.fromTextArray(
        headers: [for (final h in d.itemHeaders) h.toUpperCase()],
        data: d.itemRows,
        headerStyle: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold, color: _ink, letterSpacing: 0.4),
        headerDecoration: pw.BoxDecoration(color: _shade, borderRadius: pw.BorderRadius.circular(6)),
        cellStyle: const pw.TextStyle(fontSize: 8, color: _ink, lineSpacing: 1.2),
        headerPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 7),
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
        border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.6)),
        columnWidths: d.itemWidths,
        cellAlignments: d.itemAlignments,
        headerAlignments: d.itemAlignments,
      ),
      pw.Container(height: 0.6, color: _line),
      pw.SizedBox(height: 16),
      // Tax summary and totals.
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 11,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (d.gst) eyebrow('Tax summary'),
                if (d.gst) pw.SizedBox(height: 6),
                if (d.gst) pw.Container(
                  decoration: pw.BoxDecoration(
                    borderRadius: pw.BorderRadius.circular(8),
                    border: pw.Border.all(color: _line, width: 0.8),
                  ),
                  child: pw.ClipRRect(
                    horizontalRadius: 8,
                    verticalRadius: 8,
                    child: pw.TableHelper.fromTextArray(
                      headers: d.taxHeaders,
                      data: d.taxRows,
                      headerStyle: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: _ink),
                      headerDecoration: const pw.BoxDecoration(color: _shade),
                      cellStyle: const pw.TextStyle(fontSize: 7.5, color: _body),
                      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                      border: const pw.TableBorder(
                        horizontalInside: pw.BorderSide(color: _line, width: 0.6),
                        verticalInside: pw.BorderSide(color: _line, width: 0.6),
                      ),
                      cellAlignment: pw.Alignment.centerRight,
                    ),
                  ),
                ),
                if (d.gst) pw.SizedBox(height: 10),
                pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.all(10),
                  decoration: pw.BoxDecoration(color: _shade, borderRadius: pw.BorderRadius.circular(8)),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      eyebrow('Amount in words'),
                      pw.SizedBox(height: 3),
                      pw.Text(amountInWords(t.total), style: bold),
                    ],
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 16),
          pw.Expanded(
            flex: 9,
            child: card(
              child: pw.Column(
                children: [
                  for (final r in d.subtotalRows) totalRow(r.$1, r.$2),
                  pw.SizedBox(height: 6),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    decoration: pw.BoxDecoration(color: _brandTint, borderRadius: pw.BorderRadius.circular(8)),
                    child: pw.Row(
                      children: [
                        pw.Expanded(
                          child: pw.Text(
                            'Total',
                            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _brandDark),
                          ),
                        ),
                        pw.Text(
                          inr(t.total),
                          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: _brandDark),
                        ),
                      ],
                    ),
                  ),
                  if (d.settleRows.isNotEmpty) ...[
                    pw.SizedBox(height: 4),
                    for (final r in d.settleRows)
                      totalRow(
                        r.$1,
                        r.$2,
                        style: r.$1 == 'Balance'
                            ? pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: _ink)
                            : null,
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
      // Payment details.
      if (d.showBank || d.showUpi) ...[
        pw.SizedBox(height: 14),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 11,
              child: !d.showBank
                  ? pw.SizedBox()
                  : card(
                      color: _shade,
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          eyebrow('Bank details', color: _brand),
                          pw.SizedBox(height: 5),
                          for (final r in d.bankRows)
                            pw.Padding(
                              padding: const pw.EdgeInsets.symmetric(vertical: 1),
                              child: pw.Row(
                                children: [
                                  pw.SizedBox(width: 48, child: pw.Text(r.$1, style: small)),
                                  pw.Expanded(child: pw.Text(r.$2, style: bold)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
            pw.SizedBox(width: 16),
            pw.Expanded(
              flex: 9,
              child: !d.showUpi
                  ? pw.SizedBox()
                  : card(
                      child: pw.Row(
                        children: [
                          _qr(d.upiData!, 64),
                          pw.SizedBox(width: 12),
                          pw.Expanded(
                            child: pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                                eyebrow('Scan to pay', color: _brand),
                                pw.SizedBox(height: 4),
                                pw.Text('Pay with any UPI app', style: body),
                                pw.SizedBox(height: 2),
                                pw.Text(b.upiId, style: bold),
                                pw.SizedBox(height: 2),
                                pw.Text(inr(d.balance), style: small),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ],
      pw.SizedBox(height: 14),
      // Notes, terms and signature.
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 11,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (t.notes.isNotEmpty) ...[
                  eyebrow('Notes'),
                  pw.SizedBox(height: 3),
                  pw.Text(t.notes, style: body),
                  pw.SizedBox(height: 8),
                ],
                if (t.terms.isNotEmpty) ...[
                  eyebrow('Terms and conditions'),
                  pw.SizedBox(height: 3),
                  pw.Text(t.terms, style: small),
                ],
              ],
            ),
          ),
          pw.SizedBox(width: 16),
          pw.Expanded(
            flex: 9,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text('For ${b.name}', style: bold, textAlign: pw.TextAlign.right),
                _signature(b, 30),
                pw.Container(width: 140, height: 0.8, color: _muted),
                pw.SizedBox(height: 4),
                if (b.signatory.isNotEmpty) pw.Text(b.signatory, style: body),
                pw.Text('Authorised signatory', style: small),
              ],
            ),
          ),
        ],
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Compact: narrow thermal-roll receipt.
// ---------------------------------------------------------------------------

/// Documents longer than this flow over fixed-height roll pages instead of
/// one continuous page, which keeps the page within PDF size limits.
const _compactContinuousMaxLines = 250;

pw.Page _compactPage(_DocData d, PdfFonts fonts, PdfPageFormat format, {required double rollWidth}) {
  final b = d.b;
  final t = d.t;
  final type = d.type;
  const mm = PdfPageFormat.mm;
  // A printer's own narrow paper wins; on A4 or Letter the roll width is used.
  final width = format.width <= 250 ? format.width : rollWidth;
  final narrow = width < 180;
  final margin = pw.EdgeInsets.symmetric(horizontal: width < 180 ? 3 * mm : 4 * mm, vertical: 4 * mm);
  // A narrow format with a real height (from a printer) is honoured; otherwise
  // the receipt is one continuous page sized to its content.
  final double height = format.width <= 250 && format.height.isFinite
      ? format.height
      : d.lines.length > _compactContinuousMaxLines
      ? 1000 * mm
      : double.infinity;
  final pageFormat = PdfPageFormat(width, height);

  const small = pw.TextStyle(fontSize: 6.5, color: _muted);
  const body = pw.TextStyle(fontSize: 7.5, color: _ink);
  final bold = pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: _ink);
  // A fresh widget each time: pdf widgets keep their layout box, so one
  // instance cannot appear twice.
  pw.Widget dash() => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 4),
    child: pw.Divider(height: 1, thickness: 0.6, color: _muted, borderStyle: pw.BorderStyle.dashed),
  );

  pw.Widget kv(String label, String value, {pw.TextStyle? style}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 0.6),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(child: pw.Text(label, style: style ?? body)),
        pw.SizedBox(width: 6),
        pw.Text(value, style: style ?? body),
      ],
    ),
  );

  pw.Widget centred(String text, pw.TextStyle style) => pw.Center(
    child: pw.Text(text, style: style, textAlign: pw.TextAlign.center),
  );

  pw.Widget footer(pw.Context ctx) => pw.Column(
    children: [
      dash(),
      centred('Generated with ApexBooks', small),
      centred('Page ${ctx.pageNumber} of ${ctx.pagesCount}', small),
    ],
  );

  final logo = _logo(b, height: narrow ? 26 : 32, width: narrow ? 90 : 120);
  final children = <pw.Widget>[
    if (logo != null) ...[pw.Center(child: logo), pw.SizedBox(height: 3)],
    centred(b.name, pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _ink)),
    if (b.address.isNotEmpty) centred(b.address, body),
    if (b.phone.isNotEmpty) centred('Phone: ${b.phone}', body),
    if (b.email.isNotEmpty) centred(b.email, body),
    if (b.gstin.isNotEmpty) centred('GSTIN: ${b.gstin}', bold),
    if (d.businessState.isNotEmpty) centred('State: ${d.businessState}', body),
    dash(),
    centred(d.title, pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _ink, letterSpacing: 0.8)),
    if (type == TxnType.saleInvoice) centred('Original for recipient', small),
    if (d.voidMark != null) centred(d.voidMark!, pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _ink)),
    pw.SizedBox(height: 3),
    kv('No', d.number, style: bold),
    kv('Date', dateShort(t.date)),
    if (t.dueDate != null) kv(d.dueLabel, dateShort(t.dueDate!)),
    if (t.refNo.isNotEmpty) kv('Ref', t.refNo),
    if (d.placeOfSupply.isNotEmpty) kv('Place of supply', d.placeOfSupply),
    for (final r in d.transport.rows) kv(r.$1, r.$2),
    dash(),
    pw.Text('${d.partyHeading}: ${d.partyName}', style: bold),
    if (t.billingAddress.isNotEmpty) pw.Text(t.billingAddress, style: body),
    if (t.partyPhone.isNotEmpty) pw.Text('Phone: ${t.partyPhone}', style: body),
    if (t.partyGstin.isNotEmpty) pw.Text('GSTIN: ${t.partyGstin}', style: body),
    if (d.partyState.isNotEmpty) pw.Text('State: ${d.partyState}', style: body),
    if (d.showShipTo) ...[pw.SizedBox(height: 2), pw.Text('Ship to: ${t.shippingAddress}', style: body)],
    dash(),
    pw.Row(
      children: [
        pw.Expanded(
          child: pw.Text(
            'ITEM',
            style: pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: _muted),
          ),
        ),
        pw.Text(
          'AMOUNT',
          style: pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: _muted),
        ),
      ],
    ),
    pw.SizedBox(height: 2),
    for (var i = 0; i < d.lines.length; i++)
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('${i + 1}. ${d.lines[i].name}', style: bold),
            if (d.lines[i].description.isNotEmpty) pw.Text(d.lines[i].description, style: small),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Text(
                    '${qtyFmt(d.lines[i].qty)} ${d.lines[i].unit} x ${inrPlain(d.lines[i].rate)}'
                    '${narrow ? '' : ' = ${inrPlain(round2(d.lines[i].qty * d.lines[i].rate))}'}',
                    style: body,
                  ),
                ),
                pw.SizedBox(width: 4),
                pw.Text(inrPlain(d.lines[i].total), style: bold),
              ],
            ),
            if (d.gst || d.lines[i].discount != 0) pw.Text(
              [
                if (d.gst) 'GST ${rateLabel(d.lines[i].taxRate)}',
                if (d.gst && d.lines[i].hsn.isNotEmpty) 'HSN ${d.lines[i].hsn}',
                if (d.lines[i].discount != 0) 'Disc ${inrPlain(d.lines[i].discount)}',
                if (d.gst) 'Taxable ${inrPlain(d.lines[i].taxable)}',
              ].join(' · '),
              style: small,
            ),
          ],
        ),
      ),
    if (d.gst) dash(),
    if (d.gst) pw.Text('Tax summary', style: bold),
    if (d.gst) pw.SizedBox(height: 2),
    // Five columns do not fit a 2 inch roll, so each rate gets its own lines.
    if (d.gst && narrow)
      for (final r in d.rates)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 2),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              kv('GST ${rateLabel(r)} on ${inrPlain(d.byRate[r]!.taxable)}', inrPlain(d.byRate[r]!.tax), style: small),
              pw.Text(
                t.interState
                    ? 'IGST ${inrPlain(d.byRate[r]!.igst)}'
                    : 'CGST ${inrPlain(d.byRate[r]!.cgst)} · SGST ${inrPlain(d.byRate[r]!.sgst)}',
                style: small,
              ),
            ],
          ),
        )
    else if (d.gst)
      pw.TableHelper.fromTextArray(
        headers: d.taxHeaders,
        data: d.taxRows,
        headerStyle: pw.TextStyle(fontSize: 6, fontWeight: pw.FontWeight.bold, color: _ink),
        cellStyle: const pw.TextStyle(fontSize: 6, color: _ink),
        headerDecoration: const pw.BoxDecoration(color: _shade),
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 1.5, vertical: 1.5),
        headerPadding: const pw.EdgeInsets.symmetric(horizontal: 1.5, vertical: 1.5),
        border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.4)),
        cellAlignment: pw.Alignment.centerRight,
        headerAlignment: pw.Alignment.centerRight,
      ),
    if (d.gst || d.subtotalRows.isNotEmpty) dash(),
    for (final r in d.subtotalRows) kv(r.$1, r.$2),
    pw.SizedBox(height: 2),
    kv(
      'TOTAL',
      inr(t.total),
      style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _ink),
    ),
    for (final r in d.settleRows) kv(r.$1, r.$2, style: r.$1 == 'Balance' ? bold : null),
    pw.SizedBox(height: 3),
    pw.Text('Amount in words', style: small),
    pw.Text(amountInWords(t.total), style: bold),
    if (d.showBank) ...[
      dash(),
      pw.Text('Bank details', style: bold),
      for (final r in d.bankRows) pw.Text('${r.$1}: ${r.$2}', style: body),
    ],
    if (d.showUpi) ...[
      dash(),
      pw.Center(child: _qr(d.upiData!, 60)),
      pw.SizedBox(height: 2),
      centred('Scan to pay via UPI', small),
      centred(b.upiId, body),
    ],
    if (t.notes.isNotEmpty) ...[dash(), pw.Text('Notes', style: bold), pw.Text(t.notes, style: body)],
    if (t.terms.isNotEmpty) ...[
      pw.SizedBox(height: 3),
      pw.Text('Terms and conditions', style: bold),
      pw.Text(t.terms, style: small),
    ],
    dash(),
    pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Text('For ${b.name}', style: bold, textAlign: pw.TextAlign.right),
          _signature(b, 24),
          if (b.signatory.isNotEmpty) pw.Text(b.signatory, style: body),
          pw.Text('Authorised signatory', style: small),
        ],
      ),
    ),
  ];

  if (height.isInfinite) {
    return pw.Page(
      pageFormat: pageFormat,
      theme: fonts.theme,
      margin: margin,
      build: (ctx) => pw.Stack(
        children: [
          pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [...children, footer(ctx)],
          ),
          // The page grows with its content, so it can't take a page theme's
          // foreground.
          if (d.voidMark != null) pw.Positioned.fill(child: _voidMark(d.voidMark!, width)),
        ],
      ),
    );
  }
  return pw.MultiPage(
    pageTheme: _pageTheme(d, fonts, pageFormat, margin),
    maxPages: 1000,
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    footer: footer,
    build: (ctx) => children,
  );
}

Future<Uint8List> buildStatementPdf(BusinessProfile b, Party p, List<LedgerEntry> entries, PdfFonts fonts) async {
  final pdf = pw.Document(title: 'Statement ${p.name}', author: b.name);
  const body = pw.TextStyle(fontSize: 9, color: _ink);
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
