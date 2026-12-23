import 'package:drift/drift.dart' show Value;

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../data/db.dart';
import '../../data/txn_type.dart';

/// Editable line of a document.
class LineDraft {
  LineDraft({
    this.itemId,
    required this.name,
    this.description = '',
    this.hsn = '',
    this.unit = '',
    this.qty = 1,
    this.rate = 0,
    this.discountPercent = 0,
    this.taxRate = 0,
    this.priceIncludesTax = false,
  });

  int? itemId;
  String name;
  String description;
  String hsn;
  String unit;
  double qty;
  double rate;
  double discountPercent;
  double taxRate;
  bool priceIncludesTax;

  LineInput get input => LineInput(
        qty: qty,
        rate: rate,
        discountPercent: discountPercent,
        taxRate: taxRate,
        priceIncludesTax: priceIncludesTax,
      );

  LineCalc calc(bool interState) => calcLine(input, interState: interState);

  Map<String, Object?> toJson() => {
        'itemId': itemId,
        'name': name,
        'description': description,
        'hsn': hsn,
        'unit': unit,
        'qty': qty,
        'rate': rate,
        'discountPercent': discountPercent,
        'taxRate': taxRate,
        'priceIncludesTax': priceIncludesTax,
      };

  factory LineDraft.fromJson(Map<String, dynamic> m) => LineDraft(
        itemId: m['itemId'] as int?,
        name: m['name'] as String? ?? '',
        description: m['description'] as String? ?? '',
        hsn: m['hsn'] as String? ?? '',
        unit: m['unit'] as String? ?? '',
        qty: (m['qty'] as num?)?.toDouble() ?? 0,
        rate: (m['rate'] as num?)?.toDouble() ?? 0,
        discountPercent: (m['discountPercent'] as num?)?.toDouble() ?? 0,
        taxRate: (m['taxRate'] as num?)?.toDouble() ?? 0,
        priceIncludesTax: m['priceIncludesTax'] as bool? ?? false,
      );

  LineDraft copy() => LineDraft(
        itemId: itemId,
        name: name,
        description: description,
        hsn: hsn,
        unit: unit,
        qty: qty,
        rate: rate,
        discountPercent: discountPercent,
        taxRate: taxRate,
        priceIncludesTax: priceIncludesTax,
      );

  factory LineDraft.fromItem(Item i, {required bool salePrice, double qty = 1}) => LineDraft(
        itemId: i.id,
        name: i.name,
        description: i.description,
        hsn: i.hsn,
        unit: i.unit,
        qty: qty,
        rate: salePrice ? i.salePrice : i.purchasePrice,
        priceIncludesTax: salePrice ? i.salePriceInclTax : i.purchasePriceInclTax,
        taxRate: i.taxRate,
      );

  /// A line for [i] whose price is expressed with or without tax, as the
  /// document's price column asks, whatever the item's own setting is.
  factory LineDraft.fromItemPriced(Item i,
      {required bool salePrice, required bool includesTax, double qty = 1}) {
    final l = LineDraft.fromItem(i, salePrice: salePrice, qty: qty);
    l.applyItem(i, salePrice: salePrice, includesTax: includesTax);
    return l;
  }

  /// Fills this line from [i] (keeping its quantity), converting the price
  /// when the item stores it the other way round (with or without tax).
  ///
  /// The item's own description fills the line's description. A line that
  /// moves to another item loses the old item's description, but a note
  /// typed before any item was picked is kept when the item has none.
  ///
  /// With [taxed] off, for a business that can't charge GST, the item's
  /// price is used as it is and no tax is added.
  void applyItem(Item i, {required bool salePrice, required bool includesTax, bool taxed = true}) {
    if (i.description.isNotEmpty || (itemId != null && itemId != i.id)) description = i.description;
    itemId = i.id;
    name = i.name;
    hsn = i.hsn;
    unit = i.unit;
    taxRate = taxed ? i.taxRate : 0;
    final price = salePrice ? i.salePrice : i.purchasePrice;
    final itemIncl = salePrice ? i.salePriceInclTax : i.purchasePriceInclTax;
    rate = convertPrice(price, taxRate, from: itemIncl, to: includesTax);
    priceIncludesTax = includesTax;
    if (qty <= 0) qty = 1;
  }

  /// True for an untouched grid row, which is skipped when saving.
  bool get isBlank => itemId == null && name.trim().isEmpty && rate == 0;

  factory LineDraft.fromLine(TxnLine l) => LineDraft(
        itemId: l.itemId,
        name: l.name,
        description: l.description,
        hsn: l.hsn,
        unit: l.unit,
        qty: l.qty,
        rate: l.rate,
        discountPercent: l.discountPercent,
        taxRate: l.taxRate,
        priceIncludesTax: l.priceIncludesTax,
      );

  TxnLinesCompanion toCompanion(bool interState) {
    final c = calc(interState);
    return TxnLinesCompanion.insert(
      txnId: 0,
      itemId: Value(itemId),
      name: name,
      description: Value(description),
      hsn: Value(hsn),
      unit: Value(unit),
      qty: Value(qty),
      rate: Value(rate),
      discountPercent: Value(discountPercent),
      discount: Value(c.discount),
      taxRate: Value(taxRate),
      priceIncludesTax: Value(priceIncludesTax),
      taxable: Value(c.taxable),
      cgst: Value(c.cgst),
      sgst: Value(c.sgst),
      igst: Value(c.igst),
      total: Value(c.total),
    );
  }
}

/// Moves a line within [lines] from one place to another.
void moveLine(List<LineDraft> lines, int from, int to) {
  if (from < 0 || from >= lines.length) return;
  final l = lines.removeAt(from);
  lines.insert(to.clamp(0, lines.length), l);
}

/// Converts a unit price between tax-inclusive and tax-exclusive.
double convertPrice(double price, double taxRate, {required bool from, required bool to}) {
  if (from == to || taxRate <= 0) return price;
  final f = 1 + taxRate / 100;
  return round2(to ? price * f : price / f);
}

/// Unit price that gives a line [amount] (after discount, with tax).
double rateForAmount(LineDraft l, double amount) {
  if (l.qty <= 0 || l.discountPercent >= 100) return l.rate;
  final afterDisc = l.qty * (1 - l.discountPercent / 100);
  final f = l.priceIncludesTax || l.taxRate <= 0 ? 1.0 : 1 + l.taxRate / 100;
  return round2(amount / afterDisc / f);
}

/// Whether a supply is inter-state: different business and supply states.
bool isInterState(String businessState, String placeOfSupply) =>
    placeOfSupply.isNotEmpty && businessState.isNotEmpty && placeOfSupply != businessState;

DocTotals totalsFor(List<LineDraft> lines,
        {required bool interState, double additionalCharges = 0, bool roundOff = true}) =>
    calcDoc([for (final l in lines) l.input],
        interState: interState, additionalCharges: additionalCharges, roundOff: roundOff);

/// Builds the header row for a document with items.
TxnsCompanion docCompanion({
  int? id,
  required TxnType type,
  required String prefix,
  required int number,
  required String refNo,
  required DateTime date,
  DateTime? dueDate,
  Party? party,
  required String partyName,
  required String placeOfSupply,
  required bool interState,
  required DocTotals totals,
  required double paid,
  int? accountId,
  required String paymentMode,
  required String notes,
  required String terms,
  String? billingAddress,
  String? shippingAddress,
  String partyPhone = '',
}) =>
    TxnsCompanion(
      id: id == null ? const Value.absent() : Value(id),
      type: Value(type.name),
      prefix: Value(prefix),
      number: Value(number),
      refNo: Value(refNo),
      date: Value(date),
      dueDate: Value(dueDate),
      partyId: Value(party?.id),
      partyName: Value(party?.name ?? partyName),
      partyGstin: Value(party?.gstin ?? ''),
      partyPhone: Value(party?.phone ?? partyPhone),
      billingAddress: Value(billingAddress ?? party?.billingAddress ?? ''),
      shippingAddress: Value(shippingAddress ??
          ((party?.shippingAddress.isNotEmpty ?? false) ? party!.shippingAddress : party?.billingAddress ?? '')),
      placeOfSupply: Value(placeOfSupply),
      interState: Value(interState),
      gross: Value(totals.gross),
      discount: Value(totals.discount),
      taxable: Value(totals.taxable),
      cgst: Value(totals.cgst),
      sgst: Value(totals.sgst),
      igst: Value(totals.igst),
      additionalCharges: Value(totals.additionalCharges),
      roundOff: Value(totals.roundOff),
      total: Value(totals.total),
      paid: Value(type.isDraftLike ? 0 : paid),
      accountId: Value(type.isDraftLike ? null : accountId),
      paymentMode: Value(paymentMode),
      notes: Value(notes),
      terms: Value(terms),
    );
