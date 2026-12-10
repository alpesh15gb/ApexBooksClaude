import 'dart:io';
import 'dart:typed_data';

import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/pdf/invoice_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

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

  Txn txn({String type = 'saleInvoice', double paid = 0}) => Txn(
        id: 1,
        type: type,
        prefix: 'INV',
        number: 12,
        refNo: '',
        date: now,
        dueDate: now.add(const Duration(days: 15)),
        partyId: 1,
        partyName: 'Mehta Stores',
        partyGstin: '27AAPFU0939F1ZV',
        partyPhone: '9800000000',
        billingAddress: 'Kothrud, Pune',
        shippingAddress: '',
        placeOfSupply: '27',
        interState: false,
        gross: 1000,
        discount: 0,
        taxable: 1000,
        cgst: 90,
        sgst: 90,
        igst: 0,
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

  test('tax invoice PDF builds with UPI QR and bank details', () async {
    final bytes = await buildDocumentPdf(business, TxnWithLines(txn(paid: 180), [line]), fonts);
    expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
    expect(bytes.length, greaterThan(5000));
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
}
