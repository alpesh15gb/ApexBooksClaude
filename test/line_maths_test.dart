import 'package:apexbooks/core/format.dart';
import 'package:apexbooks/core/gst.dart';
import 'package:apexbooks/features/transactions/doc_draft.dart';
import 'package:flutter_test/flutter_test.dart';

LineDraft line(double qty, double rate, {double tax = 18, bool incl = false, double disc = 0}) =>
    LineDraft(name: 'x', qty: qty, rate: rate, taxRate: tax, priceIncludesTax: incl, discountPercent: disc);

void main() {
  test('a price converted to without GST still adds up to the price it came from', () {
    final l = line(100, convertPrice(10, 18, from: true, to: false));
    expect(l.calc(false).total, 1000);
    expect(l.calc(true).total, 1000);
    // And back again.
    final back = line(100, convertPrice(l.rate, 18, from: false, to: true), incl: true);
    expect(back.calc(false).total, 1000);
  });

  test('two-decimal rates are worked out as before', () {
    final c = line(3, 33.33, disc: 7.5).calc(false);
    expect(c.gross, 99.99);
    expect(c.discount, 7.5);
    expect(c.taxable, 92.49);
    expect((c.cgst, c.sgst, c.tax), (8.32, 8.32, 16.64)); // 9% each
  });

  test('a typed line amount is honoured exactly', () {
    for (final incl in [true, false]) {
      for (final (qty, disc, amount) in [(3.0, 0.0, 100.0), (7.0, 10.0, 999.99), (1.375, 2.5, 250.01), (144.0, 0.0, 1234.56)]) {
        final l = line(qty, 1, incl: incl, disc: disc);
        l.rate = rateForAmount(l, amount);
        expect(l.calc(false).total, amount, reason: 'qty $qty incl $incl');
      }
    }
  });

  test('subtotal less discount is the taxable amount, with or without GST in the price', () {
    for (final incl in [true, false]) {
      final t = totalsFor([line(2, 118, incl: incl, disc: 10), line(1, 50, tax: 5, incl: incl)], interState: false);
      expect(round2(t.subtotal - t.discountExTax), t.taxable);
      expect(round2(t.taxable + t.tax + t.roundOff), t.total);
    }
  });

  test('a whole-bill discount spreads to the paisa and keeps each GST rate right', () {
    final lines = [line(3, 33.33), line(1, 99.99, tax: 5, disc: 5), line(7, 14.29, tax: 0)];
    final before = calcDoc([for (final l in lines) l.input], interState: false, roundOff: false);
    final after = withBillDiscount(lines, 50, percent: false);
    final t = calcDoc([for (final l in after) l.input], interState: false, roundOff: false);
    expect(round2(t.discount - before.discount), 50);
    expect(round2(before.taxable - t.taxable), 50);
    expect(t.byRate[18]!.taxable, lessThan(before.byRate[18]!.taxable));
    expect(lines.first.discountPercent, 0, reason: 'the lines on screen are not touched');
  });

  test('a whole-bill discount on prices with GST comes off the total', () {
    final lines = [line(2, 118, incl: true), line(1, 105, tax: 5, incl: true)];
    final t = calcDoc([for (final l in withBillDiscount(lines, 41, percent: false)) l.input],
        interState: false, roundOff: false);
    expect(t.total, 300);
  });

  test('a whole-bill discount in percent, and one larger than the bill', () {
    final lines = [line(1, 200), line(1, 100)];
    expect(billDiscountAmount(lines, 10, percent: true), 30);
    expect(billDiscountAmount(lines, 900, percent: false), 300);
    final t = totalsFor(withBillDiscount(lines, 900, percent: false), interState: false);
    expect(t.total, 0);
  });

  test('quantities keep three decimals', () {
    expect(qtyInput(1.375), '1.375');
    expect(qtyInput(10), '10');
    expect(qtyInput(2.5), '2.5');
    expect(qtyInput(0), '');
  });
}
