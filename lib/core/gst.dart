import 'format.dart';

/// GST rate slabs offered in pickers. 5, 18 and 40 are the main slabs after
/// the September 2025 rationalisation; 12 and 28 stay selectable for older
/// documents and items that still carry them.
const List<double> gstRates = [0, 0.25, 3, 5, 12, 18, 28, 40];

String rateLabel(double r) =>
    r == r.roundToDouble() ? '${r.toInt()}%' : '$r%';

/// One line of a document before tax is worked out.
class LineInput {
  const LineInput({
    required this.qty,
    required this.rate,
    this.discountPercent = 0,
    this.taxRate = 0,
    this.priceIncludesTax = false,
  });

  final double qty;
  final double rate;
  final double discountPercent;
  final double taxRate;
  final bool priceIncludesTax;
}

/// Result of a line calculation.
class LineCalc {
  const LineCalc({
    required this.gross,
    required this.discount,
    required this.taxable,
    required this.cgst,
    required this.sgst,
    required this.igst,
  });

  /// qty x rate as entered (may include tax when price is tax inclusive).
  final double gross;
  final double discount;
  final double taxable;
  final double cgst;
  final double sgst;
  final double igst;

  double get tax => round2(cgst + sgst + igst);
  double get total => round2(taxable + tax);
}

/// Whether [rate] has more than two decimals: a price converted between with
/// and without GST, or worked back from a typed line amount.
bool _isFineRate(double rate) => (rate - round2(rate)).abs() > 1e-9;

LineCalc calcLine(LineInput l, {required bool interState}) {
  final gross = round2(l.qty * l.rate);
  double discount;
  double taxable;
  double tax;
  final inclusive = l.priceIncludesTax && l.taxRate > 0;
  final factor = 1 + l.taxRate / 100;
  if (_isFineRate(l.rate)) {
    // Round once, at the end, so the amount the rate came from is kept:
    // 10 with 18% GST x 100 is exactly 1,000.
    final after = l.qty * l.rate * (1 - l.discountPercent / 100);
    if (inclusive) {
      final total = round2(after);
      taxable = round2(after / factor);
      tax = round2(total - taxable);
      discount = round2(gross - total);
    } else {
      taxable = round2(after);
      tax = round2(round2(after * factor) - taxable);
      discount = round2(gross - taxable);
    }
  } else {
    discount = round2(gross * l.discountPercent / 100);
    final afterDiscount = gross - discount;
    if (inclusive) {
      taxable = round2(afterDiscount / factor);
      tax = round2(afterDiscount - taxable);
    } else {
      taxable = round2(afterDiscount);
      tax = round2(taxable * l.taxRate / 100);
    }
  }
  if (interState) {
    return LineCalc(
        gross: gross,
        discount: discount,
        taxable: taxable,
        cgst: 0,
        sgst: 0,
        igst: tax);
  }
  // When the total is what was agreed (a price with GST, or one worked back
  // from an amount), the odd paisa goes to the taxable value. Otherwise each
  // half is its own rate of the taxable value: 9% and 9%, not half of 18%.
  final agreed = inclusive || _isFineRate(l.rate);
  final half = agreed ? halfTax(tax) : round2(taxable * l.taxRate / 200);
  if (agreed) taxable = round2(taxable + tax - 2 * half);
  return LineCalc(
      gross: gross,
      discount: discount,
      taxable: taxable,
      cgst: half,
      sgst: half,
      igst: 0);
}

/// CGST, and SGST, of [tax]: always the same amount, as the law has it.
double halfTax(double tax) => round2(tax / 2);

/// A line's [discount] without the GST inside it, so that subtotal less
/// discount is the taxable amount.
double discountBeforeTax(double discount, double taxRate, {required bool priceIncludesTax}) =>
    priceIncludesTax && taxRate > 0 ? round2(discount / (1 + taxRate / 100)) : discount;

/// Name of the discount row in the totals. When prices include GST the
/// figure is smaller than the discount that was given, so it says why.
String discountLabel({required bool beforeGst}) => beforeGst ? 'Discount (before GST)' : 'Discount';

/// The rows above a document's total, the same on the form, the document
/// page and the PDF: subtotal, less discount, is the taxable amount; add
/// tax, charges and rounding for the total.
List<(String, String)> totalRows({
  required bool gst,
  required bool interState,
  required double taxable,
  required double discountExTax,
  required bool discountHasGst,
  required double cgst,
  required double sgst,
  required double igst,
  required double charges,
  required double roundOff,
}) =>
    [
      if (discountExTax > 0) ...[
        ('Subtotal', inr(round2(taxable + discountExTax))),
        (discountLabel(beforeGst: discountHasGst), '− ${inr(discountExTax)}'),
      ] else if (!gst && (charges != 0 || roundOff != 0))
        ('Subtotal', inr(taxable)),
      if (gst) ('Taxable amount', inr(taxable)),
      if (gst && interState) ('IGST', inr(igst)),
      if (gst && !interState) ...[('CGST', inr(cgst)), ('SGST', inr(sgst))],
      if (charges != 0) ('Additional charges', inr(charges)),
      if (roundOff != 0) ('Round off', inr(roundOff)),
    ];

/// Tax summary for one GST rate.
class TaxBucket {
  double taxable = 0;
  double cgst = 0;
  double sgst = 0;
  double igst = 0;
  double get tax => round2(cgst + sgst + igst);
}

class DocTotals {
  DocTotals({
    required this.gross,
    required this.discount,
    required this.taxable,
    required this.cgst,
    required this.sgst,
    required this.igst,
    required this.additionalCharges,
    required this.roundOff,
    required this.total,
    required this.byRate,
    double? discountExTax,
  }) : discountExTax = discountExTax ?? discount;

  final double gross;
  final double discount;

  /// [discount] without the GST inside it.
  final double discountExTax;
  final double taxable;
  final double cgst;
  final double sgst;
  final double igst;
  final double additionalCharges;
  final double roundOff;
  final double total;
  final Map<double, TaxBucket> byRate;

  double get tax => round2(cgst + sgst + igst);

  /// Before discount and before tax.
  double get subtotal => round2(taxable + discountExTax);
}

DocTotals calcDoc(
  List<LineInput> lines, {
  required bool interState,
  double additionalCharges = 0,
  bool roundOff = true,
}) {
  var gross = 0.0, discount = 0.0, discountExTax = 0.0, taxable = 0.0;
  var cgst = 0.0, sgst = 0.0, igst = 0.0;
  final byRate = <double, TaxBucket>{};
  for (final l in lines) {
    final c = calcLine(l, interState: interState);
    gross += c.gross;
    discount += c.discount;
    discountExTax += discountBeforeTax(c.discount, l.taxRate, priceIncludesTax: l.priceIncludesTax);
    taxable += c.taxable;
    cgst += c.cgst;
    sgst += c.sgst;
    igst += c.igst;
    final b = byRate.putIfAbsent(l.taxRate, TaxBucket.new);
    b.taxable = round2(b.taxable + c.taxable);
    b.cgst = round2(b.cgst + c.cgst);
    b.sgst = round2(b.sgst + c.sgst);
    b.igst = round2(b.igst + c.igst);
  }
  final beforeRound =
      round2(taxable + cgst + sgst + igst + additionalCharges);
  final rounded = roundOff ? beforeRound.roundToDouble() : beforeRound;
  return DocTotals(
    gross: round2(gross),
    discount: round2(discount),
    taxable: round2(taxable),
    cgst: round2(cgst),
    sgst: round2(sgst),
    igst: round2(igst),
    additionalCharges: round2(additionalCharges),
    roundOff: round2(rounded - beforeRound),
    total: round2(rounded),
    byRate: byRate,
    discountExTax: round2(discountExTax),
  );
}
