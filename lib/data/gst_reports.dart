import 'package:collection/collection.dart';

import '../core/format.dart';
import 'books.dart';
import 'db.dart';
import 'txn_type.dart';

/// Tax amounts for a group of supplies.
class TaxAmounts {
  double taxable = 0;
  double igst = 0;
  double cgst = 0;
  double sgst = 0;
  double qty = 0;

  double get tax => round2(igst + cgst + sgst);
  double get value => round2(taxable + tax);

  void add(double sign, {double taxable = 0, double igst = 0, double cgst = 0, double sgst = 0, double qty = 0}) {
    this.taxable = round2(this.taxable + sign * taxable);
    this.igst = round2(this.igst + sign * igst);
    this.cgst = round2(this.cgst + sign * cgst);
    this.sgst = round2(this.sgst + sign * sgst);
    this.qty = this.qty + sign * qty;
  }

  void addLine(TxnLine l, [double sign = 1]) => add(sign,
      taxable: l.taxable, igst: l.igst, cgst: l.cgst, sgst: l.sgst, qty: l.qty);
}

/// One invoice (or note) row in GSTR-1, split by rate.
class Gstr1DocRow {
  Gstr1DocRow(this.txn, this.byRate);
  final Txn txn;
  final Map<double, TaxAmounts> byRate;
}

class Gstr1Report {
  Gstr1Report({
    required this.b2b,
    required this.b2cl,
    required this.b2cs,
    required this.cdnr,
    required this.hsn,
    required this.nilRated,
    required this.docCount,
  });

  final List<Gstr1DocRow> b2b;
  final List<Gstr1DocRow> b2cl;

  /// (place of supply, rate) -> amounts, net of credit notes to unregistered.
  final Map<(String, double), TaxAmounts> b2cs;
  final List<Gstr1DocRow> cdnr;

  /// (hsn, unit, rate) -> amounts
  final Map<(String, String, double), TaxAmounts> hsn;
  final TaxAmounts nilRated;
  final int docCount;

  TaxAmounts get total {
    final t = TaxAmounts();
    for (final r in [...b2b, ...b2cl]) {
      for (final a in r.byRate.values) {
        t.add(1, taxable: a.taxable, igst: a.igst, cgst: a.cgst, sgst: a.sgst);
      }
    }
    for (final a in b2cs.values) {
      t.add(1, taxable: a.taxable, igst: a.igst, cgst: a.cgst, sgst: a.sgst);
    }
    for (final r in cdnr) {
      for (final a in r.byRate.values) {
        t.add(-1, taxable: a.taxable, igst: a.igst, cgst: a.cgst, sgst: a.sgst);
      }
    }
    return t;
  }
}

/// Threshold for B2C (large) inter-state invoices to unregistered buyers.
const double b2clThreshold = 100000;

Gstr1Report buildGstr1(List<Txn> txns, List<TxnLine> lines,
    {required DateTime from, required DateTime to, required String businessState}) {
  final linesByTxn = groupBy(lines, (TxnLine l) => l.txnId);
  final b2b = <Gstr1DocRow>[];
  final b2cl = <Gstr1DocRow>[];
  final cdnr = <Gstr1DocRow>[];
  final b2cs = <(String, double), TaxAmounts>{};
  final hsn = <(String, String, double), TaxAmounts>{};
  final nil = TaxAmounts();
  var docs = 0;

  final relevant = txns.where((t) =>
      isActive(t) &&
      (t.type == TxnType.saleInvoice.name || t.type == TxnType.saleReturn.name) &&
      inRange(t.date, from, to));

  for (final t in relevant.sorted((a, b) => a.date.compareTo(b.date))) {
    final isReturn = t.type == TxnType.saleReturn.name;
    final sign = isReturn ? -1.0 : 1.0;
    final tl = linesByTxn[t.id] ?? const <TxnLine>[];
    final byRate = <double, TaxAmounts>{};
    for (final l in tl) {
      byRate.putIfAbsent(l.taxRate, TaxAmounts.new).addLine(l);
      hsn
          .putIfAbsent((l.hsn, l.unit, l.taxRate), TaxAmounts.new)
          .addLine(l, sign);
      if (l.taxRate == 0) nil.addLine(l, sign);
    }
    final registered = t.partyGstin.trim().isNotEmpty;
    final pos = t.placeOfSupply.isEmpty ? businessState : t.placeOfSupply;
    docs++;
    if (registered) {
      (isReturn ? cdnr : b2b).add(Gstr1DocRow(t, byRate));
    } else if (!isReturn && t.interState && t.total > b2clThreshold) {
      b2cl.add(Gstr1DocRow(t, byRate));
    } else {
      for (final e in byRate.entries) {
        if (e.key == 0) continue;
        b2cs.putIfAbsent((pos, e.key), TaxAmounts.new).add(sign,
            taxable: e.value.taxable,
            igst: e.value.igst,
            cgst: e.value.cgst,
            sgst: e.value.sgst);
      }
    }
  }
  return Gstr1Report(
      b2b: b2b, b2cl: b2cl, b2cs: b2cs, cdnr: cdnr, hsn: hsn, nilRated: nil, docCount: docs);
}

class Gstr3bReport {
  Gstr3bReport({
    required this.outward,
    required this.nilExempt,
    required this.interStateUnregistered,
    required this.itc,
    required this.ineligibleItc,
    required this.payable,
    required this.itcCarryForward,
  });

  /// 3.1(a) Outward taxable supplies (other than zero rated, nil and exempt).
  final TaxAmounts outward;

  /// 3.1(c) Nil rated and exempted.
  final TaxAmounts nilExempt;

  /// 3.2 Inter-state supplies to unregistered persons, by place of supply.
  final Map<String, TaxAmounts> interStateUnregistered;

  /// 4(A)(5) All other ITC (purchases from registered suppliers, net of
  /// purchase returns).
  final TaxAmounts itc;

  /// Tax on purchases from unregistered suppliers (not claimable).
  final TaxAmounts ineligibleItc;

  /// 6.1 Tax payable in cash after using ITC: igst, cgst, sgst.
  final ({double igst, double cgst, double sgst}) payable;
  final ({double igst, double cgst, double sgst}) itcCarryForward;
}

Gstr3bReport buildGstr3b(List<Txn> txns, List<TxnLine> lines,
    {required DateTime from, required DateTime to, required String businessState}) {
  final linesByTxn = groupBy(lines, (TxnLine l) => l.txnId);
  final outward = TaxAmounts();
  final nil = TaxAmounts();
  final inter = <String, TaxAmounts>{};
  final itc = TaxAmounts();
  final inelig = TaxAmounts();

  for (final t in txns) {
    if (!isActive(t) || !inRange(t.date, from, to)) continue;
    final type = typeOf(t);
    final tl = linesByTxn[t.id] ?? const <TxnLine>[];
    switch (type) {
      case TxnType.saleInvoice:
      case TxnType.saleReturn:
        final sign = type == TxnType.saleReturn ? -1.0 : 1.0;
        for (final l in tl) {
          (l.taxRate == 0 ? nil : outward).addLine(l, sign);
          if (t.interState && t.partyGstin.isEmpty && l.taxRate > 0) {
            final pos = t.placeOfSupply.isEmpty ? businessState : t.placeOfSupply;
            inter.putIfAbsent(pos, TaxAmounts.new).addLine(l, sign);
          }
        }
      case TxnType.purchaseBill:
      case TxnType.purchaseReturn:
        final sign = type == TxnType.purchaseReturn ? -1.0 : 1.0;
        for (final l in tl) {
          (t.partyGstin.trim().isNotEmpty ? itc : inelig).addLine(l, sign);
        }
      case TxnType.expense:
        // Expenses keep their GST on the document itself (no lines).
        if (t.cgst + t.sgst + t.igst > 0.009) {
          (t.partyGstin.trim().isNotEmpty ? itc : inelig)
              .add(1, taxable: t.taxable, igst: t.igst, cgst: t.cgst, sgst: t.sgst);
        }
      default:
        break;
    }
  }

  // Set off ITC against output tax as the GST rules order it:
  // IGST credit -> IGST, then CGST, then SGST; CGST credit -> CGST, then IGST;
  // SGST credit -> SGST, then IGST.
  var outI = outward.igst, outC = outward.cgst, outS = outward.sgst;
  var crI = itc.igst > 0 ? itc.igst : 0.0;
  var crC = itc.cgst > 0 ? itc.cgst : 0.0;
  var crS = itc.sgst > 0 ? itc.sgst : 0.0;
  double use(double credit, double liability, void Function(double) setLiability) {
    if (credit <= 0 || liability <= 0) return credit;
    final u = credit < liability ? credit : liability;
    setLiability(liability - u);
    return credit - u;
  }

  crI = use(crI, outI, (v) => outI = v);
  crI = use(crI, outC, (v) => outC = v);
  crI = use(crI, outS, (v) => outS = v);
  crC = use(crC, outC, (v) => outC = v);
  crC = use(crC, outI, (v) => outI = v);
  crS = use(crS, outS, (v) => outS = v);
  crS = use(crS, outI, (v) => outI = v);

  return Gstr3bReport(
    outward: outward,
    nilExempt: nil,
    interStateUnregistered: inter,
    itc: itc,
    ineligibleItc: inelig,
    payable: (igst: round2(outI < 0 ? 0 : outI), cgst: round2(outC < 0 ? 0 : outC), sgst: round2(outS < 0 ? 0 : outS)),
    itcCarryForward: (igst: round2(crI), cgst: round2(crC), sgst: round2(crS)),
  );
}

class ProfitLoss {
  ProfitLoss({
    required this.sales,
    required this.saleReturns,
    required this.otherCharges,
    required this.costOfGoodsSold,
    required this.directCosts,
    required this.purchases,
    required this.purchaseReturns,
    required this.expenses,
    required this.otherIncome,
  });

  /// Taxable value of sale invoices.
  final double sales;
  final double saleReturns;

  /// Additional (non-taxable) charges collected on invoices, net of returns.
  final double otherCharges;

  /// Quantity sold (net of returns) at each item's purchase price, excl. tax.
  final double costOfGoodsSold;

  /// Purchase bill lines that never become stock (services, and lines typed in
  /// without a saved item), net of returns, excl. tax. No sale brings these
  /// in later, so they count in full on the bill's date.
  final double directCosts;
  final double purchases;
  final double purchaseReturns;
  final Map<String, double> expenses;
  final Map<String, double> otherIncome;

  double get netSales => round2(sales - saleReturns + otherCharges);
  double get grossProfit => round2(netSales - costOfGoodsSold - directCosts);
  double get totalExpenses => round2(expenses.values.sum);
  double get totalOtherIncome => round2(otherIncome.values.sum);
  double get netProfit => round2(grossProfit - totalExpenses + totalOtherIncome);
}

double purchaseCostExTax(Item i) => i.purchasePriceInclTax && i.taxRate > 0
    ? i.purchasePrice / (1 + i.taxRate / 100)
    : i.purchasePrice;

ProfitLoss buildProfitLoss(List<Txn> txns, List<TxnLine> lines, List<Item> items,
    {required DateTime from, required DateTime to}) {
  final itemById = {for (final i in items) i.id: i};
  final linesByTxn = groupBy(lines, (TxnLine l) => l.txnId);
  var sales = 0.0, returns = 0.0, charges = 0.0, cogs = 0.0, direct = 0.0;
  var purchases = 0.0, pReturns = 0.0;
  final expenses = <String, double>{};
  final income = <String, double>{};

  bool isStock(TxnLine l) => l.itemId != null && itemById[l.itemId]?.itemType == 'product';
  double nonStock(Txn t) =>
      (linesByTxn[t.id] ?? const <TxnLine>[]).where((l) => !isStock(l)).map((l) => l.taxable).sum;

  for (final t in txns) {
    if (!isActive(t) || !inRange(t.date, from, to)) continue;
    switch (typeOf(t)) {
      case TxnType.saleInvoice:
      case TxnType.saleReturn:
        final sign = t.type == TxnType.saleReturn.name ? -1.0 : 1.0;
        if (sign > 0) {
          sales += t.taxable;
        } else {
          returns += t.taxable;
        }
        charges += sign * t.additionalCharges;
        for (final l in linesByTxn[t.id] ?? const <TxnLine>[]) {
          final item = l.itemId == null ? null : itemById[l.itemId];
          if (item != null && item.itemType == 'product') {
            cogs += sign * l.qty * purchaseCostExTax(item);
          }
        }
      case TxnType.purchaseBill:
        purchases += t.taxable;
        direct += nonStock(t);
      case TxnType.purchaseReturn:
        pReturns += t.taxable;
        direct -= nonStock(t);
      case TxnType.expense:
        final k = t.category.isEmpty ? 'Other' : t.category;
        expenses[k] = round2((expenses[k] ?? 0) + t.total);
      case TxnType.otherIncome:
        final k = t.category.isEmpty ? 'Other' : t.category;
        income[k] = round2((income[k] ?? 0) + t.total);
      default:
        break;
    }
  }
  return ProfitLoss(
    sales: round2(sales),
    saleReturns: round2(returns),
    otherCharges: round2(charges),
    costOfGoodsSold: round2(cogs),
    directCosts: round2(direct),
    purchases: round2(purchases),
    purchaseReturns: round2(pReturns),
    expenses: expenses,
    otherIncome: income,
  );
}

/// Sales or purchases per item over a period, net of returns.
class ItemMovement {
  double qty = 0;
  double amount = 0;
}

Map<int, ItemMovement> itemWiseTotals(List<Txn> txns, List<TxnLine> lines,
    {required TxnSide side, required DateTime from, required DateTime to}) {
  final main = side == TxnSide.sale ? TxnType.saleInvoice : TxnType.purchaseBill;
  final ret = side == TxnSide.sale ? TxnType.saleReturn : TxnType.purchaseReturn;
  final txnById = {for (final t in txns) t.id: t};
  final m = <int, ItemMovement>{};
  for (final l in lines) {
    final t = txnById[l.txnId];
    if (t == null || l.itemId == null || !isActive(t) || !inRange(t.date, from, to)) {
      continue;
    }
    final sign = t.type == main.name ? 1.0 : (t.type == ret.name ? -1.0 : 0.0);
    if (sign == 0) continue;
    final mv = m.putIfAbsent(l.itemId!, ItemMovement.new);
    mv.qty += sign * l.qty;
    mv.amount = round2(mv.amount + sign * l.taxable);
  }
  return m;
}
