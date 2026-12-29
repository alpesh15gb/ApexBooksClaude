import 'package:collection/collection.dart';

import '../core/format.dart';
import '../core/gst.dart';
import 'books.dart';
import 'db.dart';
import 'gst_reports.dart';
import 'item_costs.dart';
import 'insights.dart' show cashEffect;
import 'txn_type.dart';

// Figures behind the profit, stock, GST and cash reports. No widgets and no
// database here, so every figure is easy to test.

/// What a bill or an item brought in, what it cost, and what was left.
class ProfitRow {
  double sales = 0;
  double cost = 0;
  double qty = 0;

  /// Goods whose cost isn't known: the profit shown is too high.
  bool costMissing = false;

  double get profit => round2(sales - cost);
  double? get margin => sales <= 0 ? null : profit / sales * 100;
}

bool _isSale(Txn t) => t.type == TxnType.saleInvoice.name || t.type == TxnType.saleReturn.name;

void _addCost(ProfitRow row, TxnLine l, double sign, Item? item, ItemCosts costs) {
  if (item == null || item.itemType != 'product') return;
  final cost = costs.ofLine(l, item);
  if (cost == null) {
    row.costMissing = true;
  } else {
    row.cost = row.cost + sign * l.stockQty * cost;
  }
}

/// Profit on each sale invoice, with credit notes below zero. Extra charges
/// billed count as sales, so the total is net sales less the cost of items
/// sold in the profit and loss.
List<(Txn, ProfitRow)> billProfits(List<Txn> txns, List<TxnLine> lines, List<Item> items,
    {required DateTime from, required DateTime to, required ItemCosts costs}) {
  final linesByTxn = groupBy(lines, (TxnLine l) => l.txnId);
  final itemById = {for (final i in items) i.id: i};
  final out = <(Txn, ProfitRow)>[];
  for (final t in txns) {
    if (!isActive(t) || !_isSale(t) || !inRange(t.date, from, to)) continue;
    final sign = t.type == TxnType.saleReturn.name ? -1.0 : 1.0;
    final row = ProfitRow()..sales = round2(sign * (t.taxable + t.additionalCharges));
    for (final l in linesByTxn[t.id] ?? const <TxnLine>[]) {
      _addCost(row, l, sign, itemById[l.itemId], costs);
    }
    row.cost = round2(row.cost);
    out.add((t, row));
  }
  return out;
}

/// Profit on each item sold, net of returns. Lines typed in without an item
/// are under [typedInLines].
Map<int, ProfitRow> itemProfits(List<Txn> txns, List<TxnLine> lines, List<Item> items,
    {required DateTime from, required DateTime to, required ItemCosts costs}) {
  final sales = {
    for (final t in txns)
      if (isActive(t) && _isSale(t) && inRange(t.date, from, to)) t.id: t.type == TxnType.saleReturn.name ? -1.0 : 1.0,
  };
  final itemById = {for (final i in items) i.id: i};
  final out = <int, ProfitRow>{};
  for (final l in lines) {
    final sign = sales[l.txnId];
    if (sign == null) continue;
    final row = out.putIfAbsent(l.itemId ?? typedInLines, ProfitRow.new);
    row.sales += sign * l.taxable;
    row.qty += sign * l.stockQty;
    _addCost(row, l, sign, itemById[l.itemId], costs);
  }
  for (final r in out.values) {
    r.sales = round2(r.sales);
    r.cost = round2(r.cost);
  }
  return out;
}

/// Stock of every item at the end of [date]: the stock now, less everything
/// that moved after it.
Map<int, double> stockOn(DateTime date, Map<int, double> now, List<Txn> txns, List<TxnLine> lines,
    List<StockAdjustment> adjustments) {
  final out = {...now};
  final end = DateTime(date.year, date.month, date.day + 1);
  final later = {
    for (final t in txns)
      if (isActive(t) && typeOf(t).stockSign != 0 && !t.date.isBefore(end)) t.id: typeOf(t).stockSign,
  };
  void undo(int? itemId, double qty) {
    if (out.containsKey(itemId)) out[itemId!] = out[itemId]! - qty;
  }

  for (final l in lines) {
    if (later[l.txnId] case final sign?) undo(l.itemId, sign * l.stockQty);
  }
  for (final a in adjustments) {
    if (!a.date.isBefore(end)) undo(a.itemId, a.qty);
  }
  return out;
}

/// Sales and purchases of a period by GST rate, net of notes.
class GstByRate {
  final sales = <double, TaxAmounts>{};

  /// From suppliers with a GSTIN, whose tax can be claimed. Expenses with
  /// GST count too.
  final purchases = <double, TaxAmounts>{};

  /// From suppliers without a GSTIN.
  final unclaimed = <double, TaxAmounts>{};
}

GstByRate gstByRate(List<Txn> txns, List<TxnLine> lines, {required DateTime from, required DateTime to}) {
  final linesByTxn = groupBy(lines, (TxnLine l) => l.txnId);
  final out = GstByRate();
  for (final t in txns) {
    if (!isActive(t) || !inRange(t.date, from, to)) continue;
    final type = typeOf(t);
    final claimable = t.partyGstin.trim().isNotEmpty;
    final into = switch (type) {
      TxnType.saleInvoice || TxnType.saleReturn => out.sales,
      TxnType.purchaseBill || TxnType.purchaseReturn || TxnType.expense => claimable ? out.purchases : out.unclaimed,
      _ => null,
    };
    if (into == null) continue;
    if (type == TxnType.expense) {
      // An expense has its GST on the document and no lines.
      final tax = t.igst + t.cgst + t.sgst;
      if (tax <= 0.009 || t.taxable <= 0) continue;
      into.putIfAbsent(_slab(tax / t.taxable * 100), TaxAmounts.new).add(1,
          taxable: t.taxable, igst: t.igst, cgst: t.cgst, sgst: t.sgst);
      continue;
    }
    final sign = type == TxnType.saleReturn || type == TxnType.purchaseReturn ? -1.0 : 1.0;
    for (final l in linesByTxn[t.id] ?? const <TxnLine>[]) {
      into.putIfAbsent(l.taxRate, TaxAmounts.new).addLine(l, sign);
    }
  }
  return out;
}

/// The GST slab a rate worked out from rounded amounts belongs to.
double _slab(double rate) =>
    gstRates.firstWhereOrNull((r) => r > 0 && (r - rate).abs() < 0.2) ?? round2(rate);

/// Bills of one supplier that should be in the GSTR-2B of the period.
class SupplierGst {
  SupplierGst(this.gstin, this.name);
  final String gstin;
  final String name;

  /// Oldest first; debit notes count below zero.
  final docs = <Txn>[];
  final total = TaxAmounts();
}

double gstSign(Txn t) => t.type == TxnType.purchaseReturn.name ? -1 : 1;

/// Purchases with GST by supplier, by name, to compare with GSTR-2B.
List<SupplierGst> purchaseGstBySupplier(List<Txn> txns, {required DateTime from, required DateTime to}) {
  final out = <String, SupplierGst>{};
  final docs = txns.where((t) =>
      isActive(t) &&
      const [TxnType.purchaseBill, TxnType.purchaseReturn, TxnType.expense].contains(typeOf(t)) &&
      t.partyGstin.trim().isNotEmpty &&
      t.igst + t.cgst + t.sgst > 0.009 &&
      inRange(t.date, from, to));
  for (final t in docs.sorted((a, b) => a.date.compareTo(b.date))) {
    final gstin = t.partyGstin.trim().toUpperCase();
    final s = out.putIfAbsent(gstin, () => SupplierGst(gstin, t.partyName));
    s.docs.add(t);
    s.total.add(gstSign(t), taxable: t.taxable, igst: t.igst, cgst: t.cgst, sgst: t.sgst);
  }
  return out.values.sortedBy((s) => s.name.toLowerCase());
}

/// Cash and bank together when [from] starts, and when [to] has ended.
({double opening, double closing}) cashBetween(List<Account> accounts, List<Txn> txns,
    {required DateTime from, required DateTime to}) {
  var opening = accounts.map((a) => a.openingBalance).sum, moved = 0.0;
  final start = dateOnly(from);
  for (final t in txns) {
    if (t.date.isBefore(start)) {
      opening += cashEffect(t);
    } else if (inRange(t.date, from, to)) {
      moved += cashEffect(t);
    }
  }
  return (opening: round2(opening), closing: round2(opening + moved));
}
