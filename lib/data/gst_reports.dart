import 'package:collection/collection.dart';

import '../core/format.dart';
import '../core/gstin.dart';
import '../core/indian_states.dart';
import 'books.dart';
import 'db.dart';
import 'item_costs.dart';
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

/// Nil rated and exempt sales, split the way table 8 asks for them.
enum NilKind {
  interRegistered('Inter-state to registered'),
  intraRegistered('Within the state to registered'),
  interUnregistered('Inter-state to unregistered'),
  intraUnregistered('Within the state to unregistered');

  const NilKind(this.label);
  final String label;
}

/// One run of document numbers for table 13.
class DocSeries {
  DocSeries(this.type, this.prefix);
  final TxnType type;
  final String prefix;
  int first = 0;
  int last = 0;
  int total = 0;

  /// Cancelled documents and those in the recycle bin.
  int cancelled = 0;

  int get net => total - cancelled;
  String get firstNumber => '$prefix$first';
  String get lastNumber => '$prefix$last';
  String get label => switch (type) {
        TxnType.saleInvoice => 'Invoices',
        TxnType.saleReturn => 'Credit notes',
        _ => 'Delivery challans',
      };
}

typedef HsnTotals = Map<(String, String, double), TaxAmounts>;

class Gstr1Report {
  Gstr1Report({
    required this.b2b,
    required this.b2cl,
    required this.b2cs,
    required this.cdnr,
    required this.cdnur,
    required this.hsnB2b,
    required this.hsnB2c,
    required this.nil,
    required this.series,
    required this.booksTaxable,
    required this.booksTax,
    required this.untaxedCharges,
  });

  /// Taxed invoices and notes. What they hold at 0% is in [nil] instead, so
  /// each sale is counted once.
  final List<Gstr1DocRow> b2b;
  final List<Gstr1DocRow> b2cl;

  /// (place of supply, rate) -> amounts, net of credit notes to unregistered.
  final Map<(String, double), TaxAmounts> b2cs;
  final List<Gstr1DocRow> cdnr;

  /// Credit notes against B2C large invoices, which table 9B lists one by
  /// one rather than taking them out of B2C small.
  final List<Gstr1DocRow> cdnur;

  /// (hsn, unit, rate) -> amounts, for registered and other buyers. The
  /// portal asks for the two lists separately.
  final HsnTotals hsnB2b;
  final HsnTotals hsnB2c;

  /// Nil rated and exempt sales, net of credit notes.
  final Map<NilKind, double> nil;

  /// Numbers used in the period, one row for each run.
  final List<DocSeries> series;

  /// The same sales added up from the invoices themselves, to check the
  /// sections against.
  final double booksTaxable;
  final double booksTax;

  /// Extra charges billed without GST. They are in no section.
  final double untaxedCharges;

  double get nilTotal => round2(nil.values.sum);
  int get docCount => series.map((s) => s.total).sum;

  TaxAmounts get total {
    final t = TaxAmounts();
    void addAll(Iterable<Gstr1DocRow> rows, double sign) {
      for (final a in rows.expand((r) => r.byRate.values)) {
        t.add(sign, taxable: a.taxable, igst: a.igst, cgst: a.cgst, sgst: a.sgst);
      }
    }

    addAll(b2b, 1);
    addAll(b2cl, 1);
    for (final a in b2cs.values) {
      t.add(1, taxable: a.taxable, igst: a.igst, cgst: a.cgst, sgst: a.sgst);
    }
    addAll(cdnr, -1);
    addAll(cdnur, -1);
    t.add(1, taxable: nilTotal);
    return t;
  }

  /// Whether the sections add up to the invoices in the books.
  bool get matchesBooks =>
      (total.taxable - booksTaxable).abs() < 0.05 && (total.tax - booksTax).abs() < 0.05;
}

/// Threshold for B2C (large) inter-state invoices to unregistered buyers.
const double b2clThreshold = 100000;

/// Builds GSTR-1. [deleted] are the documents in the recycle bin: they count
/// nowhere, but their numbers were used, so table 13 shows them as cancelled.
Gstr1Report buildGstr1(List<Txn> txns, List<TxnLine> lines,
    {required DateTime from, required DateTime to, required String businessState, List<Txn> deleted = const []}) {
  final linesByTxn = groupBy(lines, (TxnLine l) => l.txnId);
  final b2b = <Gstr1DocRow>[];
  final b2cl = <Gstr1DocRow>[];
  final cdnr = <Gstr1DocRow>[];
  final cdnur = <Gstr1DocRow>[];
  final b2cs = <(String, double), TaxAmounts>{};
  final hsnB2b = <(String, String, double), TaxAmounts>{};
  final hsnB2c = <(String, String, double), TaxAmounts>{};
  final nil = <NilKind, double>{};
  var booksTaxable = 0.0, booksTax = 0.0, charges = 0.0;

  bool registered(Txn t) => t.partyGstin.trim().isNotEmpty;
  bool isLarge(Txn t) => t.interState && !registered(t) && t.total > b2clThreshold;
  // Numbers of large invoices of any date: their notes can come months later.
  final largeNumbers = {
    for (final t in txns)
      if (t.type == TxnType.saleInvoice.name && isActive(t) && isLarge(t)) docNumber(t),
  };

  final relevant = txns.where((t) =>
      isActive(t) &&
      (t.type == TxnType.saleInvoice.name || t.type == TxnType.saleReturn.name) &&
      inRange(t.date, from, to));

  for (final t in relevant.sorted((a, b) => a.date.compareTo(b.date))) {
    final isReturn = t.type == TxnType.saleReturn.name;
    final sign = isReturn ? -1.0 : 1.0;
    final reg = registered(t);
    final tl = linesByTxn[t.id] ?? const <TxnLine>[];
    booksTaxable += sign * t.taxable;
    booksTax += sign * (t.igst + t.cgst + t.sgst);
    charges += sign * t.additionalCharges;
    final byRate = <double, TaxAmounts>{};
    for (final l in tl) {
      (reg ? hsnB2b : hsnB2c).putIfAbsent((l.hsn, l.unit, l.taxRate), TaxAmounts.new).addLine(l, sign);
      if (l.taxRate == 0) {
        final kind = reg
            ? (t.interState ? NilKind.interRegistered : NilKind.intraRegistered)
            : (t.interState ? NilKind.interUnregistered : NilKind.intraUnregistered);
        nil[kind] = round2((nil[kind] ?? 0) + sign * l.taxable);
      } else {
        byRate.putIfAbsent(l.taxRate, TaxAmounts.new).addLine(l);
      }
    }
    if (byRate.isEmpty) continue;
    final row = Gstr1DocRow(t, byRate);
    if (reg) {
      (isReturn ? cdnr : b2b).add(row);
    } else if (!isReturn && isLarge(t)) {
      b2cl.add(row);
    } else if (isReturn && t.interState && (largeNumbers.contains(t.refNo.trim()) || isLarge(t))) {
      cdnur.add(row);
    } else {
      final pos = t.placeOfSupply.isEmpty ? businessState : t.placeOfSupply;
      for (final e in byRate.entries) {
        b2cs.putIfAbsent((pos, e.key), TaxAmounts.new).add(sign,
            taxable: e.value.taxable,
            igst: e.value.igst,
            cgst: e.value.cgst,
            sgst: e.value.sgst);
      }
    }
  }
  return Gstr1Report(
    b2b: b2b,
    b2cl: b2cl,
    b2cs: b2cs,
    cdnr: cdnr,
    cdnur: cdnur,
    hsnB2b: hsnB2b,
    hsnB2c: hsnB2c,
    nil: nil,
    series: documentSeries([...txns, ...deleted], from: from, to: to),
    booksTaxable: round2(booksTaxable),
    booksTax: round2(booksTax),
    untaxedCharges: round2(charges),
  );
}

/// The runs of numbers used for invoices, credit notes and challans.
List<DocSeries> documentSeries(List<Txn> txns, {required DateTime from, required DateTime to}) {
  final runs = <(TxnType, String), DocSeries>{};
  for (final t in txns) {
    final type = typeOf(t);
    if (type != TxnType.saleInvoice && type != TxnType.saleReturn && type != TxnType.deliveryChallan) continue;
    if (t.number == 0 || !inRange(t.date, from, to)) continue;
    final s = runs.putIfAbsent((type, t.prefix), () => DocSeries(type, t.prefix)..first = t.number);
    if (t.number < s.first) s.first = t.number;
    if (t.number > s.last) s.last = t.number;
    s.total++;
    if (t.status == 'cancelled' || isDeleted(t)) s.cancelled++;
  }
  const order = [TxnType.saleInvoice, TxnType.saleReturn, TxnType.deliveryChallan];
  return runs.values.sorted((a, b) {
    final c = order.indexOf(a.type).compareTo(order.indexOf(b.type));
    return c != 0 ? c : a.prefix.compareTo(b.prefix);
  });
}

/// Something to put right on an invoice before GSTR-1 is filed.
class GstIssue {
  GstIssue(this.txn, this.problem);
  final Txn txn;
  final String problem;
}

/// Sales in the period with details the portal will ask about.
List<GstIssue> gstr1Issues(List<Txn> txns, List<TxnLine> lines, {required DateTime from, required DateTime to}) {
  final linesByTxn = groupBy(lines, (TxnLine l) => l.txnId);
  final out = <GstIssue>[];
  for (final t in txns) {
    if (!isActive(t) || !inRange(t.date, from, to)) continue;
    if (t.type != TxnType.saleInvoice.name && t.type != TxnType.saleReturn.name) continue;
    final noHsn = {
      for (final l in linesByTxn[t.id] ?? const <TxnLine>[])
        if (l.hsn.trim().isEmpty) l.name,
    };
    if (noHsn.isNotEmpty) out.add(GstIssue(t, 'No HSN or SAC code: ${noHsn.join(', ')}'));
    final gstin = t.partyGstin.trim().toUpperCase();
    if (gstin.isEmpty) continue;
    if (Gstin.validate(gstin) case final problem?) {
      out.add(GstIssue(t, 'Check the GSTIN $gstin: $problem'));
    } else if (t.placeOfSupply.isNotEmpty && !gstin.startsWith(t.placeOfSupply)) {
      out.add(GstIssue(t,
          'The GSTIN is from ${stateName(gstin.substring(0, 2))}, but the place of supply is ${stateName(t.placeOfSupply)}'));
    }
  }
  return out;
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
    this.outputCarryForward = noCredit,
    this.opening = noCredit,
    this.openingOutput = noCredit,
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
  final TaxHeads payable;
  final TaxHeads itcCarryForward;

  /// Output tax below zero, when credit notes come to more than the sales.
  /// It lowers the output tax of the next return, tax by tax.
  final TaxHeads outputCarryForward;

  /// Credit brought forward from the return before.
  final TaxHeads opening;

  /// Negative output tax brought forward from the return before.
  final TaxHeads openingOutput;
}

typedef TaxHeads = ({double igst, double cgst, double sgst});
const TaxHeads noCredit = (igst: 0, cgst: 0, sgst: 0);

double sumHeads(TaxHeads t) => round2(t.igst + t.cgst + t.sgst);

/// Pays [out]put tax with [credit] in the order the GST rules set, leaving
/// the least to pay in cash.
///
/// IGST credit goes to IGST first and is used up before any other credit.
/// What is left of it may be split between CGST and SGST in any way (rule
/// 88A), so it goes where their own credit falls short. CGST and SGST credit
/// pay their own tax, then IGST, never each other.
({TaxHeads payable, TaxHeads left}) setOffCredit(TaxHeads out, TaxHeads credit) {
  double pos(double v) => v > 0 ? v : 0;
  double least(double a, double b) => a < b ? a : b;
  var outI = pos(out.igst), outC = pos(out.cgst), outS = pos(out.sgst);
  var crI = pos(credit.igst), crC = pos(credit.cgst), crS = pos(credit.sgst);

  final toI = least(crI, outI);
  crI -= toI;
  outI -= toI;
  // First the shortfalls, then whatever CGST and SGST remain.
  for (final own in [(crC, crS), (0.0, 0.0)]) {
    final toC = least(crI, pos(outC - own.$1));
    crI -= toC;
    outC -= toC;
    final toS = least(crI, pos(outS - own.$2));
    crI -= toS;
    outS -= toS;
  }
  final c = least(crC, outC);
  crC -= c;
  outC -= c;
  final s = least(crS, outS);
  crS -= s;
  outS -= s;
  final ci = least(crC, outI);
  crC -= ci;
  outI -= ci;
  final si = least(crS, outI);
  crS -= si;
  outI -= si;
  return (
    payable: (igst: round2(outI), cgst: round2(outC), sgst: round2(outS)),
    left: (igst: round2(crI), cgst: round2(crC), sgst: round2(crS)),
  );
}

Gstr3bReport buildGstr3b(List<Txn> txns, List<TxnLine> lines,
        {required DateTime from,
        required DateTime to,
        required String businessState,
        TaxHeads opening = noCredit,
        TaxHeads openingOutput = noCredit}) =>
    gstr3bOf(txns, groupBy(lines, (TxnLine l) => l.txnId),
        from: from, to: to, businessState: businessState, opening: opening, openingOutput: openingOutput);

/// [buildGstr3b] with the lines already grouped, for working out many months.
Gstr3bReport gstr3bOf(Iterable<Txn> txns, Map<int, List<TxnLine>> linesByTxn,
    {required DateTime from,
    required DateTime to,
    required String businessState,
    TaxHeads opening = noCredit,
    TaxHeads openingOutput = noCredit}) {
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

  // Each tax on its own: credit below zero (more returned to suppliers than
  // bought) has to be paid, so it joins the output tax. Output tax below zero
  // lowers the next return instead.
  double pos(double v) => v > 0 ? round2(v) : 0;
  double due(double out, double before, double credit) => out - before + pos(-credit);
  final crI = itc.igst + opening.igst;
  final crC = itc.cgst + opening.cgst;
  final crS = itc.sgst + opening.sgst;
  final outI = due(outward.igst, openingOutput.igst, crI);
  final outC = due(outward.cgst, openingOutput.cgst, crC);
  final outS = due(outward.sgst, openingOutput.sgst, crS);
  final paid = setOffCredit((igst: outI, cgst: outC, sgst: outS), (igst: crI, cgst: crC, sgst: crS));

  return Gstr3bReport(
    outward: outward,
    nilExempt: nil,
    interStateUnregistered: inter,
    itc: itc,
    ineligibleItc: inelig,
    payable: paid.payable,
    itcCarryForward: paid.left,
    outputCarryForward: (igst: pos(-outI), cgst: pos(-outC), sgst: pos(-outS)),
    opening: opening,
    openingOutput: openingOutput,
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
    this.purchaseCharges = 0,
    this.stockWrittenOff = 0,
    this.discountGiven = 0,
    this.discountReceived = 0,
    this.noCostItems = const {},
  });

  /// Taxable value of sale invoices.
  final double sales;
  final double saleReturns;

  /// Additional (non-taxable) charges collected on invoices, net of returns.
  final double otherCharges;

  /// Quantity sold (net of returns) at what each item cost
  /// when it was sold, without GST that can be claimed back.
  final double costOfGoodsSold;

  /// Purchase bill lines that never become stock (services, and lines typed in
  /// without a saved item), net of returns, excl. tax. No sale brings these
  /// in later, so they count in full on the bill's date.
  final double directCosts;
  final double purchases;
  final double purchaseReturns;
  final Map<String, double> expenses;
  final Map<String, double> otherIncome;

  /// Extra charges on purchase bills (freight, loading), net of returns.
  final double purchaseCharges;

  /// Stock taken out as damaged, lost or expired, at cost.
  final double stockWrittenOff;

  /// Discounts settled on payments: given to customers, had from suppliers.
  final double discountGiven;
  final double discountReceived;

  /// Items sold in the period whose cost isn't known, so the profit on them
  /// is overstated.
  final Set<int> noCostItems;

  double get netSales => round2(sales - saleReturns + otherCharges);

  /// Everything taken off net sales to reach [grossProfit].
  double get totalDirectCosts => round2(costOfGoodsSold + directCosts + purchaseCharges + stockWrittenOff);
  double get grossProfit => round2(netSales - totalDirectCosts);
  double get totalExpenses => round2(expenses.values.sum);
  double get totalOtherIncome => round2(otherIncome.values.sum);
  double get netProfit =>
      round2(grossProfit - totalExpenses - discountGiven + totalOtherIncome + discountReceived);
}

/// What one unit of [i] costs the business. A registered business claims the
/// GST back, so it isn't part of the cost; for one that isn't, it is.
double unitCostOf(Item i, {required bool registered}) =>
    registered ? purchaseCostExTax(i) : (i.purchasePriceInclTax ? i.purchasePrice : i.purchasePrice * (1 + i.taxRate / 100));

double purchaseCostExTax(Item i) => i.purchasePriceInclTax && i.taxRate > 0
    ? i.purchasePrice / (1 + i.taxRate / 100)
    : i.purchasePrice;

/// What [items] in stock cost to buy, at the average cost of the bills they
/// came on ([costs]). Stock below zero counts as none.
double stockValueAtCost(Iterable<Item> items, Map<int, double> stock, ItemCosts costs) =>
    round2(_inStock(items, stock).map((i) => stock[i.id]! * costs.of(i)).sum);

/// What [items] in stock would sell for. A registered business passes the GST
/// in the price on, so it is left out.
double stockValueAtSale(Iterable<Item> items, Map<int, double> stock, {required bool registered}) =>
    round2(_inStock(items, stock)
        .map((i) => stock[i.id]! * (registered && i.salePriceInclTax ? i.salePrice / (1 + i.taxRate / 100) : i.salePrice))
        .sum);

Iterable<Item> _inStock(Iterable<Item> items, Map<int, double> stock) =>
    items.where((i) => i.itemType == 'product' && (stock[i.id] ?? 0) > 0);

final _lossWords =
    RegExp(r'\b(damag\w*|expir\w*|lost|loss(es)?|brok\w*|break\w*|theft|stolen|spoil\w*|wast\w*|rotten|leak\w*)\b', caseSensitive: false);

/// Whether a stock change took goods out because they were damaged, lost or
/// expired. Other reasons (a recount, own use) are not a loss of the business.
bool isWriteOff(StockAdjustment a) => a.qty < 0 && _lossWords.hasMatch(a.note);

/// Profit and loss of a period. [costs] says what the goods sold had cost;
/// without it, it is worked out here, and then [lines] must hold every line in
/// the books, not only those of the period.
ProfitLoss buildProfitLoss(List<Txn> txns, List<TxnLine> lines, List<Item> items,
    {required DateTime from,
    required DateTime to,
    bool registered = true,
    List<StockAdjustment> adjustments = const [],
    ItemCosts? costs}) {
  final itemCosts =
      costs ?? ItemCosts.fromBooks(txns, lines, items, registered: registered, adjustments: adjustments);
  final itemById = {for (final i in items) i.id: i};
  final linesByTxn = groupBy(lines, (TxnLine l) => l.txnId);
  var sales = 0.0, returns = 0.0, charges = 0.0, cogs = 0.0, direct = 0.0;
  var purchases = 0.0, pReturns = 0.0, pCharges = 0.0, lost = 0.0, given = 0.0, received = 0.0;
  final noCost = <int>{};
  final expenses = <String, double>{};
  final income = <String, double>{};

  bool isStock(TxnLine l) => l.itemId != null && itemById[l.itemId]?.itemType == 'product';
  // GST counts as a cost only when it can't be claimed as credit.
  bool claims(Txn t) => registered && t.partyGstin.trim().isNotEmpty;
  double nonStock(Txn t) => (linesByTxn[t.id] ?? const <TxnLine>[])
      .where((l) => !isStock(l))
      .map((l) => claims(t) ? l.taxable : l.total)
      .sum;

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
            final cost = itemCosts.ofLine(l, item);
            cogs += sign * l.stockQty * (cost ?? 0);
            if (cost == null && sign > 0) noCost.add(item.id);
          }
        }
      case TxnType.purchaseBill:
        purchases += t.taxable;
        pCharges += t.additionalCharges;
        direct += nonStock(t);
      case TxnType.purchaseReturn:
        pReturns += t.taxable;
        pCharges -= t.additionalCharges;
        direct -= nonStock(t);
      case TxnType.expense:
        final k = t.category.isEmpty ? 'Other' : t.category;
        final tax = claims(t) ? t.cgst + t.sgst + t.igst : 0.0;
        expenses[k] = round2((expenses[k] ?? 0) + t.total - tax);
      case TxnType.otherIncome:
        final k = t.category.isEmpty ? 'Other' : t.category;
        income[k] = round2((income[k] ?? 0) + t.total);
      case TxnType.paymentIn:
        given += t.discount;
      case TxnType.paymentOut:
        received += t.discount;
      default:
        break;
    }
  }
  for (final a in adjustments) {
    final item = itemById[a.itemId];
    if (item == null || !isWriteOff(a) || !inRange(a.date, from, to)) continue;
    lost -= a.qty * itemCosts.ofAdjustment(a, item);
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
    purchaseCharges: round2(pCharges),
    stockWrittenOff: round2(lost),
    discountGiven: round2(given),
    discountReceived: round2(received),
    noCostItems: noCost,
  );
}

/// Sales or purchases per item over a period, net of returns.
class ItemMovement {
  double qty = 0;
  double amount = 0;
}

/// Where [itemWiseTotals] puts lines typed in without picking an item.
const typedInLines = 0;

Map<int, ItemMovement> itemWiseTotals(List<Txn> txns, List<TxnLine> lines,
    {required TxnSide side, required DateTime from, required DateTime to}) {
  final main = side == TxnSide.sale ? TxnType.saleInvoice : TxnType.purchaseBill;
  final ret = side == TxnSide.sale ? TxnType.saleReturn : TxnType.purchaseReturn;
  final txnById = {for (final t in txns) t.id: t};
  final m = <int, ItemMovement>{};
  for (final l in lines) {
    final t = txnById[l.txnId];
    if (t == null || !isActive(t) || !inRange(t.date, from, to)) {
      continue;
    }
    final sign = t.type == main.name ? 1.0 : (t.type == ret.name ? -1.0 : 0.0);
    if (sign == 0) continue;
    final mv = m.putIfAbsent(l.itemId ?? typedInLines, ItemMovement.new);
    mv.qty += sign * l.stockQty;
    mv.amount = round2(mv.amount + sign * l.taxable);
  }
  return m;
}
