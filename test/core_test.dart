import 'package:apexbooks/core/amount_in_words.dart';
import 'package:apexbooks/core/format.dart';
import 'package:apexbooks/core/gst.dart';
import 'package:apexbooks/core/gstin.dart';
import 'package:apexbooks/pdf/invoice_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GSTIN', () {
    test('accepts a valid GSTIN and reads state and PAN', () {
      expect(Gstin.isValid('27AAPFU0939F1ZV'), isTrue);
      expect(Gstin.isValid(' 27aapfu0939f1zv '), isTrue);
      expect(Gstin.stateCodeOf('27AAPFU0939F1ZV'), '27');
      expect(Gstin.panOf('27AAPFU0939F1ZV'), 'AAPFU0939F');
    });

    test('rejects a wrong check character or format', () {
      expect(Gstin.isValid('27AAPFU0939F1ZW'), isFalse);
      expect(Gstin.isValid('27AAPFU0939F1Z'), isFalse);
      expect(Gstin.isValid('99AAPFU0939F1ZV'), isFalse);
    });
  });

  group('Amount in words', () {
    test('uses lakh and crore', () {
      expect(amountInWords(125050.5), 'Rupees One Lakh Twenty Five Thousand Fifty and Fifty Paise Only');
      expect(amountInWords(10000000), 'Rupees One Crore Only');
      expect(amountInWords(0), 'Rupees Zero Only');
      expect(amountInWords(1180), 'Rupees One Thousand One Hundred Eighty Only');
    });
  });

  group('INR format', () {
    test('groups digits the Indian way', () {
      expect(inr(1234567.8), '₹12,34,567.80');
      expect(inrPlain(100000), '1,00,000.00');
      expect(inrShort(250000), '₹2.50L');
      expect(inr(-0.0), '₹0.00');
    });
  });

  group('GST calculation', () {
    test('splits CGST and SGST within the state', () {
      final c = calcLine(const LineInput(qty: 2, rate: 500, taxRate: 18), interState: false);
      expect(c.taxable, 1000);
      expect(c.cgst, 90);
      expect(c.sgst, 90);
      expect(c.igst, 0);
      expect(c.total, 1180);
    });

    test('charges IGST across states', () {
      final c = calcLine(const LineInput(qty: 2, rate: 500, taxRate: 18), interState: true);
      expect(c.igst, 180);
      expect(c.cgst + c.sgst, 0);
    });

    test('backs tax out of an inclusive price', () {
      final c = calcLine(const LineInput(qty: 1, rate: 1180, taxRate: 18, priceIncludesTax: true), interState: false);
      expect(c.taxable, 1000);
      expect(c.tax, 180);
    });

    test('applies line discount before tax', () {
      final c = calcLine(const LineInput(qty: 1, rate: 1000, discountPercent: 10, taxRate: 5), interState: true);
      expect(c.discount, 100);
      expect(c.taxable, 900);
      expect(c.igst, 45);
    });

    test('rounds the document total and keeps the difference', () {
      final d = calcDoc(const [LineInput(qty: 1, rate: 333, taxRate: 18)], interState: false);
      expect(d.taxable, 333);
      expect(d.cgst, 29.97);
      expect(d.total, 393);
      expect(d.roundOff, 0.06);
      final noRound = calcDoc(const [LineInput(qty: 1, rate: 333, taxRate: 18)], interState: false, roundOff: false);
      expect(noRound.total, 392.94);
    });

    test('adds non-taxable additional charges', () {
      final d = calcDoc(const [LineInput(qty: 1, rate: 100, taxRate: 12)], interState: false, additionalCharges: 50);
      expect(d.total, 162);
      expect(d.byRate[12]!.taxable, 100);
    });
  });

  test('UPI link is encoded', () {
    final link = upiLink(upiId: 'shop@upi', payee: 'Shree Traders', amount: 1180, note: 'Invoice INV1');
    expect(link, 'upi://pay?pa=shop%40upi&pn=Shree%20Traders&am=1180.00&cu=INR&tn=Invoice%20INV1');
  });
}
