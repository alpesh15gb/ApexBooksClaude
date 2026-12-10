import 'package:drift/drift.dart' show Value;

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
        hsn: i.hsn,
        unit: i.unit,
        qty: qty,
        rate: salePrice ? i.salePrice : i.purchasePrice,
        priceIncludesTax: salePrice ? i.salePriceInclTax : i.purchasePriceInclTax,
        taxRate: i.taxRate,
      );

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
      partyPhone: Value(party?.phone ?? ''),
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
