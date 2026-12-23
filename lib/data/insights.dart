import 'package:collection/collection.dart';

import '../core/format.dart';
import 'books.dart';
import 'db.dart';
import 'gst_filing.dart';
import 'gst_reports.dart';
import 'txn_type.dart';

/// Pure "insights" maths for the dashboard and reports: trends, what needs
/// attention, rankings and plain-language tips. Nothing here touches the
/// database or Flutter widgets, so every number is easy to test.

/// One calendar month of activity.
class MonthStat {
  MonthStat(this.month);

  /// First day of the month.
  final DateTime month;

  /// Sale invoices minus credit notes (with tax).
  double sales = 0;

  /// Purchase bills minus debit notes (with tax).
  double purchases = 0;
  double expenses = 0;

  /// Money that came into / went out of cash and bank accounts.
  double moneyIn = 0;
  double moneyOut = 0;

  /// Total receivable / payable / cash and bank at the end of the month.
  double receivable = 0;
  double payable = 0;
  double cashBank = 0;

  double get net => round2(moneyIn - moneyOut);
}

class OverdueDoc {
  OverdueDoc(this.txn, this.due, this.daysLate);
  final Txn txn;
  final double due;
  final int daysLate;
}

class RankedParty {
  RankedParty(this.partyId, this.name, this.amount, this.share);
  final int partyId;
  final String name;
  final double amount;

  /// Fraction (0..1) of the total for the period.
  final double share;
}

class RankedItem {
  RankedItem(this.itemId, this.name, this.unit, this.qty, this.amount, this.share);
  final int itemId;
  final String name;
  final String unit;
  final double qty;

  /// Taxable value, net of returns.
  final double amount;
  final double share;
}

class LowStockItem {
  LowStockItem(this.item, this.stock);
  final Item item;
  final double stock;
  bool get isOut => stock <= 0;
}

class OverLimitParty {
  OverLimitParty(this.party, this.balance);
  final Party party;
  final double balance;
  double get over => round2(balance - party.creditLimit);
}

/// A GST return due date.
class DueDate {
  DueDate(this.title, this.period, this.date, this.daysLeft);
  final String title;

  /// The tax period the return covers, e.g. "Nov 2026".
  final String period;
  final DateTime date;
  final int daysLeft;
}

enum TipTone { good, bad, warn, info }

enum TipKind { trend, overdue, concentration, expenses, cash, bestDay, collection, margin }

/// A one-line observation with a short explanation.
class InsightTip {
  InsightTip(this.kind, this.tone, this.title, this.detail);
  final TipKind kind;
  final TipTone tone;
  final String title;
  final String detail;
}

/// Receivables split by how late they are.
class AgeingBucket {
  AgeingBucket(this.label, this.minDays, this.maxDays);
  final String label;
  final int minDays;

  /// Inclusive upper bound; null means no limit.
  final int? maxDays;
  double amount = 0;
  int count = 0;
}

class Insights {
  Insights({
    required this.today,
    required this.months,
    required this.salesMonth,
    required this.salesSameDaysLastMonth,
    required this.salesToday,
    required this.receivedMonth,
    required this.purchasesMonth,
    required this.expensesMonth,
    required this.profitMonth,
    required this.netSalesMonth,
    required this.toCollect,
    required this.toPay,
    required this.cashBank,
    required this.overdue,
    required this.billsOverdue,
    required this.dueThisWeek,
    required this.lowStock,
    required this.overLimit,
    required this.gstDue,
    required this.topCustomers,
    required this.topItems,
    required this.expenseByCategory,
    required this.dailySalesThisMonth,
  });

  final DateTime today;

  /// Oldest first; the last entry is the current month.
  final List<MonthStat> months;

  final double salesMonth;
  final double salesSameDaysLastMonth;
  final double salesToday;
  final double receivedMonth;
  final double purchasesMonth;
  final double expensesMonth;

  /// Estimated net profit this month (excludes GST).
  final double profitMonth;
  final double netSalesMonth;
  final double toCollect;
  final double toPay;
  final double cashBank;

  /// Unpaid sale invoices past their due date, largest first.
  final List<OverdueDoc> overdue;

  /// Unpaid purchase bills past their due date, largest first.
  final List<OverdueDoc> billsOverdue;

  /// Sale invoices due within the next 7 days.
  final List<OverdueDoc> dueThisWeek;
  final List<LowStockItem> lowStock;
  final List<OverLimitParty> overLimit;

  /// Next GSTR-1 and GSTR-3B due dates (empty when not GST registered).
  final List<DueDate> gstDue;
  final List<RankedParty> topCustomers;
  final List<RankedItem> topItems;

  /// This month's expenses by category, largest first.
  final Map<String, double> expenseByCategory;

  /// Net sales per day of the current month (index 0 = 1st).
  final List<double> dailySalesThisMonth;

  /// Plain-language observations, most important first.
  late final List<InsightTip> tips = buildTips(this);

  double get overdueTotal => round2(overdue.map((o) => o.due).sum);
  double get billsOverdueTotal => round2(billsOverdue.map((o) => o.due).sum);

  /// Percentage change of this month's sales against the same days of last
  /// month; null when last month had no sales to compare with.
  double? get salesDelta => pctChange(salesMonth, salesSameDaysLastMonth);

  /// Total count of things that need attention.
  int get attentionCount => overdue.length + billsOverdue.length + lowStock.length + overLimit.length;

  /// Last [n] months (oldest first).
  List<MonthStat> last(int n) => months.length <= n ? months : months.sublist(months.length - n);
}

/// Percentage change from [before] to [now]; null when [before] is zero.
double? pctChange(double now, double before) {
  if (before.abs() < 0.005) return null;
  return round2((now - before) / before.abs() * 100);
}

/// Cash effect of a document on cash and bank (transfers are neutral).
double cashEffect(Txn t) {
  if (!isActive(t)) return 0;
  final type = typeOf(t);
  if (type == TxnType.transfer || type.isDraftLike) return 0;
  return round2(type.cashSign * cashAmount(t));
}

/// Signed sales value of a document: invoices add, credit notes subtract.
double _salesSign(Txn t) => t.type == TxnType.saleInvoice.name
    ? 1
    : t.type == TxnType.saleReturn.name
        ? -1
        : 0;

double _purchaseSign(Txn t) => t.type == TxnType.purchaseBill.name
    ? 1
    : t.type == TxnType.purchaseReturn.name
        ? -1
        : 0;

/// Next due date for a monthly return filed on [day] of the following month.
/// When [settings] say that month is already filed, it is the one after.
DueDate nextReturnDue(GstReturn r, DateTime today, {Map<String, String> settings = const {}}) {
  final title = r.label, day = r.dueDay;
  var due = DateTime(today.year, today.month, day);
  if (dateOnly(today).isAfter(due)) due = DateTime(today.year, today.month + 1, day);
  var period = DateTime(due.year, due.month - 1, 1);
  while (filedOn(settings, r, period) != null) {
    due = DateTime(due.year, due.month + 1, day);
    period = DateTime(due.year, due.month - 1, 1);
  }
  return DueDate(title, monthYear(period), due, due.difference(dateOnly(today)).inDays);
}

/// Receivable ageing of unpaid sale invoices by days since the invoice date.
List<AgeingBucket> receivableAgeing(List<Txn> txns, Map<int, double> dues, {DateTime? now}) {
  final today = dateOnly(now ?? DateTime.now());
  final buckets = [
    AgeingBucket('0-30 days', 0, 30),
    AgeingBucket('31-60 days', 31, 60),
    AgeingBucket('61-90 days', 61, 90),
    AgeingBucket('Over 90 days', 91, null),
  ];
  for (final t in txns) {
    if (!isActive(t) || t.type != TxnType.saleInvoice.name) continue;
    final due = dues[t.id] ?? 0;
    if (due <= 0.009) continue;
    final age = today.difference(dateOnly(t.date)).inDays.clamp(0, 100000);
    final b = buckets.firstWhere((b) => b.maxDays == null || age <= b.maxDays!);
    b.amount = round2(b.amount + due);
    b.count++;
  }
  return buckets;
}

Insights buildInsights({
  required List<Txn> txns,
  required List<TxnLine> lines,
  required List<Party> parties,
  required List<Item> items,
  required List<Account> accounts,
  required Map<int, double> stock,
  required Map<int, double> partyBalance,
  required Map<int, double> dues,
  bool gstRegistered = false,
  Map<String, String> settings = const {},
  DateTime? now,
  int monthCount = 12,
}) {
  final today = dateOnly(now ?? DateTime.now());
  final monthStart = DateTime(today.year, today.month, 1);
  final active = txns.where(isActive).toList();

  // ---- Monthly series ----
  final months = [
    for (var i = monthCount - 1; i >= 0; i--) MonthStat(DateTime(today.year, today.month - i, 1)),
  ];
  final firstMonth = months.first.month;
  int? monthIndex(DateTime d) {
    if (d.isBefore(firstMonth)) return null;
    final idx = (d.year - firstMonth.year) * 12 + d.month - firstMonth.month;
    return idx < months.length ? idx : null;
  }

  for (final t in active) {
    final i = monthIndex(t.date);
    if (i == null) continue;
    final m = months[i];
    m.sales += _salesSign(t) * t.total;
    m.purchases += _purchaseSign(t) * t.total;
    if (t.type == TxnType.expense.name) m.expenses += t.total;
    final c = cashEffect(t);
    if (c > 0) m.moneyIn += c;
    if (c < 0) m.moneyOut -= c;
  }

  // Month-end balances: start from opening balances and add every movement
  // dated before the end of each month.
  final accountIds = {for (final a in accounts) a.id};
  final sorted = active.sorted((a, b) => a.date.compareTo(b.date));
  final partyRun = {for (final p in parties) p.id: p.openingBalance};
  var cashRun = accounts.map((a) => a.openingBalance).sum;
  var k = 0;
  for (final m in months) {
    final end = DateTime(m.month.year, m.month.month + 1, 1);
    while (k < sorted.length && sorted[k].date.isBefore(end)) {
      final t = sorted[k++];
      final pid = t.partyId;
      if (pid != null) {
        final d = partyDelta(t);
        if (d != 0) partyRun[pid] = (partyRun[pid] ?? 0) + d;
      }
      for (final id in {t.accountId, t.toAccountId}) {
        if (id != null && accountIds.contains(id)) cashRun += accountDelta(t, id);
      }
    }
    m.receivable = round2(partyRun.values.where((v) => v > 0).sum);
    m.payable = round2(-partyRun.values.where((v) => v < 0).sum);
    m.cashBank = round2(cashRun);
  }
  for (final m in months) {
    m.sales = round2(m.sales);
    m.purchases = round2(m.purchases);
    m.expenses = round2(m.expenses);
    m.moneyIn = round2(m.moneyIn);
    m.moneyOut = round2(m.moneyOut);
  }
  final cur = months.last;

  // ---- This month vs the same days of last month ----
  final prevStart = DateTime(today.year, today.month - 1, 1);
  final prevLastDay = DateTime(today.year, today.month, 0).day;
  final prevEnd = DateTime(prevStart.year, prevStart.month, today.day.clamp(1, prevLastDay));
  var salesPrev = 0.0, salesToday = 0.0, received = 0.0;
  final daysInMonth = DateTime(today.year, today.month + 1, 0).day;
  final daily = List<double>.filled(daysInMonth, 0);
  for (final t in active) {
    final s = _salesSign(t) * t.total;
    if (inRange(t.date, prevStart, prevEnd)) salesPrev += s;
    if (!t.date.isBefore(monthStart)) {
      if (dateOnly(t.date) == today) salesToday += s;
      if (t.date.month == today.month && t.date.year == today.year) daily[t.date.day - 1] += s;
      if (t.type == TxnType.paymentIn.name) received += cashAmount(t);
      if (t.type == TxnType.saleInvoice.name) received += t.paid;
    }
  }

  final pl = buildProfitLoss(txns, lines, items, from: monthStart, to: today, registered: gstRegistered);

  // ---- Balances ----
  final toCollect = round2(partyBalance.values.where((v) => v > 0).sum);
  final toPay = round2(-partyBalance.values.where((v) => v < 0).sum);
  final cashBank = cur.cashBank;

  // ---- Needs attention ----
  List<OverdueDoc> late(TxnType type) {
    final out = <OverdueDoc>[];
    for (final t in active) {
      if (t.type != type.name) continue;
      final due = dues[t.id] ?? 0;
      if (payStatus(t, due, today: today) != PayStatus.overdue) continue;
      out.add(OverdueDoc(t, due, today.difference(dateOnly(t.dueDate!)).inDays));
    }
    return out.sorted((a, b) => b.due.compareTo(a.due));
  }

  final dueSoon = <OverdueDoc>[];
  for (final t in active) {
    if (t.type != TxnType.saleInvoice.name || t.dueDate == null) continue;
    final due = dues[t.id] ?? 0;
    if (due <= 0.009) continue;
    final days = dateOnly(t.dueDate!).difference(today).inDays;
    if (days >= 0 && days <= 7) dueSoon.add(OverdueDoc(t, due, -days));
  }
  dueSoon.sort((a, b) => b.daysLate.compareTo(a.daysLate));

  final low = [
    for (final i in items)
      if (i.isActive && i.itemType == 'product' && i.lowStockAlert > 0 && (stock[i.id] ?? 0) <= i.lowStockAlert)
        LowStockItem(i, stock[i.id] ?? 0),
  ].sorted((a, b) => (a.stock / a.item.lowStockAlert).compareTo(b.stock / b.item.lowStockAlert));

  final overLimit = [
    for (final p in parties)
      if (p.isActive && p.creditLimit > 0 && (partyBalance[p.id] ?? 0) > p.creditLimit)
        OverLimitParty(p, partyBalance[p.id] ?? 0),
  ].sorted((a, b) => b.over.compareTo(a.over));

  // ---- Rankings for this month ----
  final byParty = <int, double>{};
  for (final t in active) {
    if (t.partyId == null || t.date.isBefore(monthStart)) continue;
    final s = _salesSign(t);
    if (s == 0) continue;
    byParty[t.partyId!] = (byParty[t.partyId!] ?? 0) + s * t.total;
  }
  final partyName = {for (final p in parties) p.id: p.name};
  final partyTotal = byParty.values.where((v) => v > 0).sum;
  final topCustomers = [
    for (final e in byParty.entries)
      if (e.value > 0.009)
        RankedParty(e.key, partyName[e.key] ?? 'Unknown', round2(e.value), partyTotal == 0 ? 0 : e.value / partyTotal),
  ].sorted((a, b) => b.amount.compareTo(a.amount)).take(5).toList();

  final moves = itemWiseTotals(txns, lines, side: TxnSide.sale, from: monthStart, to: today);
  final itemById = {for (final i in items) i.id: i};
  final itemTotal = moves.values.map((m) => m.amount).where((v) => v > 0).sum;
  final topItems = [
    for (final e in moves.entries)
      if (e.value.amount > 0.009 && itemById[e.key] != null)
        RankedItem(e.key, itemById[e.key]!.name, itemById[e.key]!.unit, e.value.qty, e.value.amount,
            itemTotal == 0 ? 0 : e.value.amount / itemTotal),
  ].sorted((a, b) => b.amount.compareTo(a.amount)).take(5).toList();

  final expenseByCat = <String, double>{};
  for (final t in active) {
    if (t.type != TxnType.expense.name || t.date.isBefore(monthStart)) continue;
    final key = t.category.isEmpty ? 'Other' : t.category;
    expenseByCat[key] = round2((expenseByCat[key] ?? 0) + t.total);
  }
  final expenseSorted = Map.fromEntries(expenseByCat.entries.sorted((a, b) => b.value.compareTo(a.value)));

  final gstDue = gstRegistered
      ? [for (final r in GstReturn.values) nextReturnDue(r, today, settings: settings)]
      : <DueDate>[];

  final overdue = late(TxnType.saleInvoice);
  return Insights(
    today: today,
    months: months,
    salesMonth: round2(cur.sales),
    salesSameDaysLastMonth: round2(salesPrev),
    salesToday: round2(salesToday),
    receivedMonth: round2(received),
    purchasesMonth: cur.purchases,
    expensesMonth: cur.expenses,
    profitMonth: pl.netProfit,
    netSalesMonth: pl.netSales,
    toCollect: toCollect,
    toPay: toPay,
    cashBank: cashBank,
    overdue: overdue,
    billsOverdue: late(TxnType.purchaseBill),
    dueThisWeek: dueSoon,
    lowStock: low,
    overLimit: overLimit,
    gstDue: gstDue,
    topCustomers: topCustomers,
    topItems: topItems,
    expenseByCategory: expenseSorted,
    dailySalesThisMonth: [for (final d in daily) round2(d)],
  );
}

String _pct(double v) => '${v.abs().toStringAsFixed(v.abs() >= 10 ? 0 : 1)}%';

/// Plain-language observations, most important first (at most [max]).
List<InsightTip> buildTips(Insights s, {int max = 5}) {
  final tips = <InsightTip>[];
  final day = s.today.day;

  if (s.overdue.isNotEmpty) {
    final oldest = s.overdue.map((o) => o.daysLate).max;
    final n = s.overdue.length;
    tips.add(InsightTip(
      TipKind.overdue,
      TipTone.bad,
      '${inrRound(s.overdueTotal)} is overdue from $n invoice${n == 1 ? '' : 's'}',
      'The oldest is $oldest day${oldest == 1 ? '' : 's'} past its due date. A reminder on WhatsApp usually gets it moving.',
    ));
  }

  final delta = s.salesDelta;
  if (delta != null) {
    final up = delta >= 0;
    tips.add(InsightTip(
      TipKind.trend,
      up ? TipTone.good : TipTone.warn,
      'Sales are ${up ? 'up' : 'down'} ${_pct(delta)} on last month',
      'Compared with the first $day day${day == 1 ? '' : 's'} of last month '
          '(${inrRound(s.salesMonth)} against ${inrRound(s.salesSameDaysLastMonth)}).',
    ));
  } else if (s.salesMonth > 0) {
    tips.add(InsightTip(TipKind.trend, TipTone.good, 'First sales on the board',
        '${inrRound(s.salesMonth)} billed this month. Trends appear once there is a month to compare with.'));
  }

  if (s.topCustomers.isNotEmpty && s.topCustomers.length > 1 && s.topCustomers.first.share >= 0.4) {
    final c = s.topCustomers.first;
    tips.add(InsightTip(
      TipKind.concentration,
      TipTone.warn,
      '${c.name} brings in ${_pct(c.share * 100)} of sales',
      'Relying on one customer is risky if they slow down or pay late.',
    ));
  }

  if (s.netSalesMonth > 0) {
    final margin = s.profitMonth / s.netSalesMonth * 100;
    tips.add(InsightTip(
      TipKind.margin,
      margin >= 0 ? (margin >= 10 ? TipTone.good : TipTone.info) : TipTone.bad,
      margin >= 0 ? 'You keep about ${_pct(margin)} of sales as profit' : 'This month is running at a loss',
      'Estimated net profit so far is ${inrRound(s.profitMonth)} on ${inrRound(s.netSalesMonth)} of sales before GST.',
    ));
  }

  if (s.salesMonth > 0 && s.expensesMonth > 0) {
    final ratio = s.expensesMonth / s.salesMonth * 100;
    if (ratio >= 25) {
      tips.add(InsightTip(TipKind.expenses, TipTone.warn, 'Expenses are ${_pct(ratio)} of sales',
          '${inrRound(s.expensesMonth)} spent this month. Open the expense report to see where it went.'));
    }
  }

  // Cash cover: how long cash and bank would last at the average monthly
  // outflow of the last three full months.
  final recent = s.months.length > 1 ? s.months.sublist(0, s.months.length - 1) : const <MonthStat>[];
  final lastThree = recent.length > 3 ? recent.sublist(recent.length - 3) : recent;
  final avgOut = lastThree.isEmpty ? 0.0 : lastThree.map((m) => m.moneyOut).sum / lastThree.length;
  if (avgOut > 0) {
    final weeks = s.cashBank <= 0 ? 0.0 : s.cashBank / avgOut * 4.345;
    tips.add(InsightTip(
      TipKind.cash,
      weeks < 4 ? TipTone.warn : TipTone.info,
      weeks < 1 ? 'Cash covers less than a week of spending' : 'Cash covers about ${weeks.round()} weeks of spending',
      'Based on an average of ${inrRound(avgOut)} going out each month.',
    ));
  }

  if (s.receivedMonth > 0) {
    tips.add(InsightTip(TipKind.collection, TipTone.good, '${inrRound(s.receivedMonth)} collected this month',
        'Money received from customers, including amounts paid on the invoice.'));
  }

  final best = s.dailySalesThisMonth.max;
  if (best > 0 && day > 3) {
    final d = s.dailySalesThisMonth.indexOf(best) + 1;
    tips.add(InsightTip(TipKind.bestDay, TipTone.info, 'Best day this month was the ${_ordinal(d)}',
        '${inrRound(best)} of sales on ${dateFmt(DateTime(s.today.year, s.today.month, d))}.'));
  }

  return tips.take(max).toList();
}

String _ordinal(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
  return switch (n % 10) { 1 => '${n}st', 2 => '${n}nd', 3 => '${n}rd', _ => '${n}th' };
}
