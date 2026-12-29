import 'dart:io';
import 'dart:typed_data';

import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/pdf/invoice_pdf.dart';
import 'package:apexbooks/pdf/statement_pdf.dart';
import 'package:apexbooks/pdf/sample_document.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';

ByteData _font(String name) => ByteData.sublistView(File('assets/fonts/$name').readAsBytesSync());

void main() {
  final fonts = PdfFonts.fromBytes(_font('DejaVuSans.ttf'), _font('DejaVuSans-Bold.ttf'));
  const business = BusinessProfile(
    name: 'Shree Traders',
    gstin: '27AAPFU0939F1ZV',
    stateCode: '27',
    address: 'Shop 4, MG Road, Pune',
    upiId: 'shree@upi',
    bankName: 'State Bank of India',
    accountNo: '12345678901',
    ifsc: 'SBIN0000123',
  );
  final now = DateTime(2026, 11, 5);

  Txn txn({
    String type = 'saleInvoice',
    double paid = 0,
    bool interState = false,
    String shippingAddress = '',
    String refNo = '',
  }) => Txn(
    id: 1,
    type: type,
    prefix: 'INV',
    number: 12,
    refNo: refNo,
    date: now,
    dueDate: now.add(const Duration(days: 15)),
    partyId: 1,
    partyName: 'Mehta Stores',
    partyGstin: '27AAPFU0939F1ZV',
    partyPhone: '9800000000',
    billingAddress: 'Kothrud, Pune',
    shippingAddress: shippingAddress,
    placeOfSupply: interState ? '29' : '27',
    interState: interState,
    gross: 1000,
    discount: 0,
    taxable: 1000,
    cgst: interState ? 0 : 90,
    sgst: interState ? 0 : 90,
    igst: interState ? 180 : 0,
    additionalCharges: 0,
    roundOff: 0,
    total: 1180,
    paid: paid,
    accountId: null,
    toAccountId: null,
    paymentMode: 'Cash',
    category: '',
    notes: 'Thank you for your business',
    terms: 'Goods once sold will not be taken back.',
    status: 'active',
    linkedTxnId: null,
    createdAt: now,
    updatedAt: now,
  );

  final line = TxnLine(
    unitFactor: 1,
    id: 1,
    txnId: 1,
    itemId: 1,
    sortOrder: 0,
    name: 'Steel bottle',
    description: '1 litre',
    hsn: '7323',
    unit: 'PCS',
    qty: 2,
    rate: 500,
    discountPercent: 0,
    discount: 0,
    taxRate: 18,
    priceIncludesTax: false,
    taxable: 1000,
    cgst: 90,
    sgst: 90,
    igst: 0,
    total: 1180,
  );

  final igstLine = line.copyWith(cgst: 0, sgst: 0, igst: 180);

  bool isPdf(Uint8List bytes) => String.fromCharCodes(bytes.sublist(0, 5)) == '%PDF-';

  test('tax invoice PDF builds with UPI QR and bank details', () async {
    final bytes = await buildDocumentPdf(business, TxnWithLines(txn(paid: 180), [line]), fonts);
    expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
    expect(bytes.length, greaterThan(5000));
  });

  test('signature picture prints on every template, and a damaged one is skipped', () async {
    // 1x1 transparent PNG.
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
    for (final sig in [png, 'bm90IGFuIGltYWdl']) {
      for (final template in InvoiceTemplate.values) {
        final bytes = await buildDocumentPdf(
            business.copyWith(signatureImage: sig), TxnWithLines(txn(), [line]), fonts,
            template: template);
        expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
      }
    }
  });

  test('long invoices flow onto more pages', () async {
    final bytes = await buildDocumentPdf(business, TxnWithLines(txn(), List.filled(80, line)), fonts);
    expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
  });

  test('party statement PDF builds', () async {
    final party = Party(
      id: 1,
      name: 'Mehta Stores',
      partyType: 'customer',
      phone: '',
      email: '',
      gstin: '',
      stateCode: '27',
      billingAddress: '',
      shippingAddress: '',
      openingBalance: 0,
      openingDate: now,
      creditLimit: 0,
      creditDays: 0,
      isActive: true,
      createdAt: now,
    );
    final entries = partyLedger(party, [txn()]);
    final account = Account(
      id: 1,
      name: 'HDFC Current',
      kind: 'bank',
      bankName: 'HDFC',
      accountNumber: '',
      ifsc: '',
      upiId: '',
      openingBalance: -2500,
      isActive: true,
    );
    for (final bytes in [
      await buildStatementPdf(business, party, entries, fonts),
      await buildStatementPdf(business, party, const [], fonts, period: '01 Jul 2026 to 31 Jul 2026'),
      await buildAccountStatementPdf(business, account, entries, fonts, period: 'Up to 31 Jul 2026'),
    ]) {
      expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
    }
  });

  group('InvoiceTemplate.parse', () {
    test('reads known names, ignoring case and spaces', () {
      expect(InvoiceTemplate.parse('classic'), InvoiceTemplate.classic);
      expect(InvoiceTemplate.parse('modern'), InvoiceTemplate.modern);
      expect(InvoiceTemplate.parse('compact'), InvoiceTemplate.compact);
      expect(InvoiceTemplate.parse('COMPACT'), InvoiceTemplate.compact);
      expect(InvoiceTemplate.parse(' Modern '), InvoiceTemplate.modern);
      expect(InvoiceTemplate.parse('gstDetailed'), InvoiceTemplate.gstDetailed);
      expect(InvoiceTemplate.parse('GSTDETAILED'), InvoiceTemplate.gstDetailed);
      expect(InvoiceTemplate.parse('minimal'), InvoiceTemplate.minimal);
      expect(InvoiceTemplate.parse('thermal58'), InvoiceTemplate.thermal58);
      expect(InvoiceTemplate.fromSettings({invoiceTemplateKey: 'minimal'}), InvoiceTemplate.minimal);
    });

    test('falls back to classic', () {
      expect(InvoiceTemplate.parse(null), InvoiceTemplate.classic);
      expect(InvoiceTemplate.parse(''), InvoiceTemplate.classic);
      expect(InvoiceTemplate.parse('x'), InvoiceTemplate.classic);
    });

    test('labels', () {
      expect(InvoiceTemplate.values.map((t) => t.label), [
        'Classic',
        'GST detailed',
        'Modern',
        'Minimal',
        'Ruled',
        'Ruled colour',
        'Thermal 80 mm',
        'Thermal 58 mm',
      ]);
      expect(InvoiceTemplate.values.where((t) => t.isThermal), [InvoiceTemplate.compact, InvoiceTemplate.thermal58]);
    });
  });

  for (final template in InvoiceTemplate.values) {
    group('${template.label} template', () {
      test('sale invoice with UPI, bank details and ship-to', () async {
        final bytes = await buildDocumentPdf(
          business,
          TxnWithLines(txn(paid: 180, shippingAddress: 'Warehouse 2, Hinjewadi, Pune', refNo: 'PO-77'), [line]),
          fonts,
          template: template,
        );
        expect(isPdf(bytes), isTrue);
        expect(bytes.length, greaterThan(5000));
      });

      test('fully paid sale invoice', () async {
        final bytes = await buildDocumentPdf(
          business,
          TxnWithLines(txn(paid: 1180), [line]),
          fonts,
          template: template,
        );
        expect(isPdf(bytes), isTrue);
      });

      test('inter-state IGST invoice', () async {
        final bytes = await buildDocumentPdf(
          business,
          TxnWithLines(txn(interState: true), [igstLine]),
          fonts,
          template: template,
        );
        expect(isPdf(bytes), isTrue);
      });

      test('estimate', () async {
        final bytes = await buildDocumentPdf(
          business,
          TxnWithLines(txn(type: 'estimate'), [line]),
          fonts,
          template: template,
        );
        expect(isPdf(bytes), isTrue);
      });

      test('purchase bill', () async {
        final bytes = await buildDocumentPdf(
          business,
          TxnWithLines(txn(type: 'purchaseBill', paid: 500), [line]),
          fonts,
          template: template,
        );
        expect(isPdf(bytes), isTrue);
      });

      test('80-line invoice flows without throwing', () async {
        final bytes = await buildDocumentPdf(
          business,
          TxnWithLines(txn(), List.filled(80, line)),
          fonts,
          template: template,
        );
        expect(isPdf(bytes), isTrue);
      });

      test('prints the company logo, and skips a damaged one', () async {
        // 1x1 transparent PNG.
        const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
        final plain = await buildDocumentPdf(business, TxnWithLines(txn(), [line]), fonts, template: template);
        final withLogo = await buildDocumentPdf(
            business.copyWith(logoImage: png), TxnWithLines(txn(), [line]), fonts,
            template: template);
        expect(isPdf(withLogo), isTrue);
        expect(String.fromCharCodes(withLogo), contains('/Image'));
        expect(String.fromCharCodes(plain).contains('/Subtype /Image'), isFalse);
        final damaged = await buildDocumentPdf(
            business.copyWith(logoImage: 'bm90IGFuIGltYWdl'), TxnWithLines(txn(), [line]), fonts,
            template: template);
        expect(isPdf(damaged), isTrue);
      });

      test('document with no tax and a line discount', () async {
        final bytes = await buildDocumentPdf(
          const BusinessProfile(name: 'Small Shop', stateCode: '27'),
          TxnWithLines(
            txn().copyWith(cgst: 0, sgst: 0, taxable: 900, total: 900),
            [line.copyWith(taxRate: 0, cgst: 0, sgst: 0, discount: 100, taxable: 900, total: 900, hsn: '')],
          ),
          fonts,
          template: template,
        );
        expect(isPdf(bytes), isTrue);
      });

      test('builds with a letter page format', () async {
        final bytes = await buildDocumentPdf(
          business,
          TxnWithLines(txn(), [line]),
          fonts,
          format: PdfPageFormat.letter,
          template: template,
        );
        expect(isPdf(bytes), isTrue);
      });
    });
  }

  group('Thermal page widths', () {
    double firstPageWidth(Uint8List bytes) {
      final m = RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)').firstMatch(String.fromCharCodes(bytes))!;
      return double.parse(m.group(1)!);
    }

    test('80 mm and 58 mm receipts use their roll widths on A4', () async {
      final doc = TxnWithLines(txn(), [line]);
      final w80 = firstPageWidth(await buildDocumentPdf(business, doc, fonts, template: InvoiceTemplate.compact));
      final w58 = firstPageWidth(await buildDocumentPdf(business, doc, fonts, template: InvoiceTemplate.thermal58));
      expect(w80, closeTo(PdfPageFormat.roll80.width, 0.5));
      expect(w58, closeTo(PdfPageFormat.roll57.width, 0.5));
    });

    test('a 58 mm receipt follows the printer paper when it is narrow', () async {
      final bytes = await buildDocumentPdf(
        business,
        TxnWithLines(txn(), List.filled(40, line)),
        fonts,
        format: PdfPageFormat.roll80.copyWith(height: 150 * PdfPageFormat.mm),
        template: InvoiceTemplate.thermal58,
      );
      expect(firstPageWidth(bytes), closeTo(PdfPageFormat.roll80.width, 0.5));
    });
  });

  group('what is left to pay', () {
    TxnWithLines invoice({double paid = 0, String status = 'active', String type = 'saleInvoice'}) =>
        TxnWithLines(txn(paid: paid, type: type).copyWith(status: status), const []);
    const upi = BusinessProfile(name: 'Shree', upiId: 'shree@upi');

    test('later payments count, in the balance and in the UPI amount', () {
      final doc = invoice(paid: 180);
      expect(settlementRows(doc, due: 400), [('Received', '₹780.00'), ('Balance', '₹400.00')]);
      expect(documentUpiLink(upi, doc, due: 400), contains('am=400.00'));
      // Without the books only the amount paid with the invoice is known.
      expect(settlementRows(doc), [('Received', '₹180.00'), ('Balance', '₹1,000.00')]);
    });

    test('nothing due means no QR, and nothing received means no rows', () {
      expect(documentUpiLink(upi, invoice(paid: 1180), due: 0), isNull);
      expect(settlementRows(invoice(paid: 1180), due: 0), [('Received', '₹1,180.00'), ('Balance', '₹0.00')]);
      expect(settlementRows(invoice(), due: 1180), isEmpty);
    });

    test('money above the total is shown as an advance', () {
      expect(settlementRows(invoice(paid: 1200), due: 0),
          [('Received', '₹1,200.00'), ('Extra, kept as advance', '₹20.00'), ('Balance', '₹0.00')]);
    });

    test('a cancelled or deleted invoice asks for no money, and prints in every format', () async {
      for (final status in ['cancelled', 'deleted:active']) {
        final doc = invoice(status: status);
        expect(documentUpiLink(upi, doc), isNull);
        expect(settlementRows(doc), isEmpty);
        for (final t in InvoiceTemplate.values) {
          expect((await buildDocumentPdf(upi, doc, fonts, template: t)).length, greaterThan(1000));
        }
      }
    });
  });

  test('sample invoice adds up and prints in every format', () async {
    final doc = sampleDocument(business);
    final t = doc.txn;
    expect(t.taxable, doc.lines.fold<double>(0, (a, l) => a + l.taxable));
    expect(t.total, closeTo(t.taxable + t.cgst + t.sgst, 0.001));
    expect(t.placeOfSupply, business.stateCode);
    expect(doc.lines.any((l) => l.description.isNotEmpty), isTrue);
    for (final template in InvoiceTemplate.values) {
      expect(isPdf(await buildDocumentPdf(business, doc, fonts, template: template)), isTrue);
    }
  });

  group('Compact template page size', () {
    test('uses one continuous 80 mm page for long receipts', () async {
      final bytes = await buildDocumentPdf(
        business,
        TxnWithLines(txn(), List.filled(80, line)),
        fonts,
        template: InvoiceTemplate.compact,
      );
      expect(isPdf(bytes), isTrue);
      expect(RegExp(r'/Type\s*/Page\b').allMatches(String.fromCharCodes(bytes)).length, 1);
    });

    test('honours a narrow printer format with a fixed height', () async {
      final bytes = await buildDocumentPdf(
        business,
        TxnWithLines(txn(), List.filled(80, line)),
        fonts,
        format: PdfPageFormat.roll57.copyWith(height: 200 * PdfPageFormat.mm),
        template: InvoiceTemplate.compact,
      );
      expect(isPdf(bytes), isTrue);
    });

    test('very long receipts flow over fixed-height roll pages', () async {
      final bytes = await buildDocumentPdf(
        business,
        TxnWithLines(txn(), List.filled(300, line)),
        fonts,
        template: InvoiceTemplate.compact,
      );
      expect(isPdf(bytes), isTrue);
    });
  });
}
