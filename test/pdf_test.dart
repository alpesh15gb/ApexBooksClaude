import 'dart:io';
import 'dart:typed_data';

import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/pdf/invoice_pdf.dart';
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
    final bytes = await buildStatementPdf(business, party, entries, fonts);
    expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
  });

  group('InvoiceTemplate.parse', () {
    test('reads known names, ignoring case and spaces', () {
      expect(InvoiceTemplate.parse('classic'), InvoiceTemplate.classic);
      expect(InvoiceTemplate.parse('modern'), InvoiceTemplate.modern);
      expect(InvoiceTemplate.parse('compact'), InvoiceTemplate.compact);
      expect(InvoiceTemplate.parse('COMPACT'), InvoiceTemplate.compact);
      expect(InvoiceTemplate.parse(' Modern '), InvoiceTemplate.modern);
    });

    test('falls back to classic', () {
      expect(InvoiceTemplate.parse(null), InvoiceTemplate.classic);
      expect(InvoiceTemplate.parse(''), InvoiceTemplate.classic);
      expect(InvoiceTemplate.parse('x'), InvoiceTemplate.classic);
    });

    test('labels', () {
      expect(InvoiceTemplate.values.map((t) => t.label), ['Classic', 'Modern', 'Compact']);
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
