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

LineCalc calcLine(LineInput l, {required bool interState}) {
  final gross = round2(l.qty * l.rate);
  final discount = round2(gross * l.discountPercent / 100);
  final afterDiscount = gross - discount;
  double taxable;
  double tax;
  if (l.priceIncludesTax && l.taxRate > 0) {
    taxable = round2(afterDiscount / (1 + l.taxRate / 100));
    tax = round2(afterDiscount - taxable);
  } else {
    taxable = round2(afterDiscount);
    tax = round2(taxable * l.taxRate / 100);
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
  final half = round2(tax / 2);
  return LineCalc(
      gross: gross,
      discount: discount,
      taxable: taxable,
      cgst: half,
      sgst: round2(tax - half),
      igst: 0);
}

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
  });

  final double gross;
  final double discount;
  final double taxable;
  final double cgst;
  final double sgst;
  final double igst;
  final double additionalCharges;
  final double roundOff;
  final double total;
  final Map<double, TaxBucket> byRate;

  double get tax => round2(cgst + sgst + igst);
}

DocTotals calcDoc(
  List<LineInput> lines, {
  required bool interState,
  double additionalCharges = 0,
  bool roundOff = true,
}) {
  var gross = 0.0, discount = 0.0, taxable = 0.0;
  var cgst = 0.0, sgst = 0.0, igst = 0.0;
  final byRate = <double, TaxBucket>{};
  for (final l in lines) {
    final c = calcLine(l, interState: interState);
    gross += c.gross;
    discount += c.discount;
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
  );
}
