import 'package:collection/collection.dart';

import '../core/format.dart';
import 'db.dart';
import 'txn_type.dart';

/// Pure book-keeping calculations over loaded rows. Nothing here touches the
/// database, which keeps the maths easy to test.

bool isActive(Txn t) => t.status == 'active';

/// Put in front of a document's status while it is in the recycle bin. The
/// old status stays behind it, so Restore brings the document back as it
/// was. Nothing counts a document whose status isn't `active`, so it drops
/// out of balances, stock and reports at once.
const deletedPrefix = 'deleted:';

bool isDeleted(Txn t) => t.status.startsWith(deletedPrefix);

/// An expense still owed to a supplier: it has a party and no money has left
/// an account for it.
bool isUnpaidExpense(Txn t) =>
    t.type == TxnType.expense.name && t.partyId != null && t.accountId == null && t.paid < t.total - 0.009;

TxnType typeOf(Txn t) => TxnType.parse(t.type);

String docNumber(Txn t) =>
    t.number == 0 ? t.refNo : '${t.prefix}${t.number}';

/// Change to the party's receivable balance caused by [t].
double partyDelta(Txn t) {
  if (!isActive(t)) return 0;
  if (isUnpaidExpense(t)) return -round2(t.total - t.paid);
  final type = typeOf(t);
  if (type.partySign == 0) return 0;
  final amount = type.hasItems ? t.total - t.paid : t.total;
  return type.partySign * amount;
}

/// Money that actually moved into or out of cash and bank for [t]. A
/// payment can settle more than the money received when a discount was
/// allowed on it (kept in [Txn.discount]).
double cashAmount(Txn t) {
  if (isUnpaidExpense(t)) return t.paid;
  final type = typeOf(t);
  if (type.hasItems) return t.paid;
  if (type.isPayment) return round2(t.total - t.discount);
  return t.total;
}

/// Change to the balance of account [accountId] caused by [t].
double accountDelta(Txn t, int accountId) {
  if (!isActive(t)) return 0;
  final type = typeOf(t);
  if (type == TxnType.transfer) {
    var d = 0.0;
    if (t.accountId == accountId) d -= t.total;
    if (t.toAccountId == accountId) d += t.total;
    return d;
  }
  if (type.cashSign == 0 || t.accountId != accountId) return 0;
  return type.cashSign * cashAmount(t);
}

Map<int, double> partyBalances(List<Party> parties, List<Txn> txns) {
  final m = {for (final p in parties) p.id: p.openingBalance};
  for (final t in txns) {
    final pid = t.partyId;
    if (pid == null) continue;
    final d = partyDelta(t);
    if (d != 0) m[pid] = round2((m[pid] ?? 0) + d);
  }
  return m;
}

Map<int, double> accountBalances(List<Account> accounts, List<Txn> txns) {
  final m = {for (final a in accounts) a.id: a.openingBalance};
  for (final t in txns) {
    for (final id in {t.accountId, t.toAccountId}) {
      if (id == null || !m.containsKey(id)) continue;
      final d = accountDelta(t, id);
      if (d != 0) m[id] = round2(m[id]! + d);
    }
  }
  return m;
}

Map<int, double> stockLevels(
  List<Item> items,
  Map<int, double> movements,
  Map<int, double> adjustments,
) =>
    {
      for (final i in items)
        i.id: i.itemType == 'service'
            ? 0
            : (i.openingStock + (movements[i.id] ?? 0) + (adjustments[i.id] ?? 0)),
    };

/// Outstanding amount per invoice / bill, settling payments and credit notes
/// against the oldest open documents first (FIFO), per party and side.
Map<int, double> documentDues(List<Party> parties, List<Txn> txns) {
  final dues = <int, double>{};
  final byParty = groupBy(txns.where((t) => t.partyId != null && isActive(t)),
      (Txn t) => t.partyId!);
  final opening = {for (final p in parties) p.id: p.openingBalance};

  void settle(int partyId, TxnType debitType, Set<TxnType> creditTypes,
      double openingDebit) {
    final list = (byParty[partyId] ?? const <Txn>[])
        .sorted((a, b) {
          final c = a.date.compareTo(b.date);
          return c != 0 ? c : a.id.compareTo(b.id);
        });
    var pool = 0.0;
    for (final t in list) {
      final type = typeOf(t);
      if (creditTypes.contains(type)) {
        pool += type.hasItems ? t.total - t.paid : t.total;
      }
    }
    // Opening balance is the oldest debt.
    pool -= openingDebit;
    for (final t in list) {
      final owed = debitType == TxnType.purchaseBill && isUnpaidExpense(t);
      if (typeOf(t) != debitType && !owed) continue;
      final amount = round2(t.total - t.paid);
      if (amount <= 0) {
        dues[t.id] = 0;
        continue;
      }
      final used = pool <= 0 ? 0.0 : (pool >= amount ? amount : pool);
      pool -= used;
      dues[t.id] = round2(amount - used);
    }
  }

  final partyIds = {...byParty.keys};
  for (final pid in partyIds) {
    final ob = opening[pid] ?? 0;
    settle(pid, TxnType.saleInvoice, {TxnType.paymentIn, TxnType.saleReturn},
        ob > 0 ? ob : 0);
    settle(pid, TxnType.purchaseBill, {TxnType.paymentOut, TxnType.purchaseReturn},
        ob < 0 ? -ob : 0);
  }
  return dues;
}

enum PayStatus { paid, partial, unpaid, overdue }

PayStatus payStatus(Txn t, double due, {DateTime? today}) {
  final now = today ?? DateTime.now();
  if (due <= 0.009) return PayStatus.paid;
  if (t.dueDate != null && dateOnly(now).isAfter(dateOnly(t.dueDate!))) {
    return PayStatus.overdue;
  }
  return due < t.total - 0.009 ? PayStatus.partial : PayStatus.unpaid;
}

class LedgerEntry {
  LedgerEntry({
    required this.date,
    required this.label,
    this.txn,
    this.debit = 0,
    this.credit = 0,
    this.balance = 0,
  });

  final DateTime date;
  final String label;
  final Txn? txn;
  final double debit;
  final double credit;
  double balance;
}

/// Party statement. Debit increases what the party owes; credit reduces it.
List<LedgerEntry> partyLedger(Party party, List<Txn> txns,
    {DateTime? from, DateTime? to}) {
  final entries = <LedgerEntry>[];
  final rows = txns
      .where((t) => t.partyId == party.id && isActive(t) && (typeOf(t).partySign != 0 || isUnpaidExpense(t)))
      .sorted((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : a.id.compareTo(b.id);
  });
  var opening = party.openingBalance;
  final body = <LedgerEntry>[];
  for (final t in rows) {
    final type = typeOf(t);
    final gen = <LedgerEntry>[];
    final label = '${type.shortLabel} ${docNumber(t)}'.trim();
    if (isUnpaidExpense(t)) {
      gen.add(LedgerEntry(date: t.date, label: label, txn: t, credit: round2(t.total - t.paid)));
    } else if (type.hasItems) {
      gen.add(LedgerEntry(
          date: t.date,
          label: label,
          txn: t,
          debit: type.partySign > 0 ? t.total : 0,
          credit: type.partySign < 0 ? t.total : 0));
      if (t.paid > 0) {
        gen.add(LedgerEntry(
            date: t.date,
            label: '${type.cashSign > 0 ? 'Received' : 'Paid'} against ${docNumber(t)}',
            txn: t,
            debit: type.partySign < 0 ? t.paid : 0,
            credit: type.partySign > 0 ? t.paid : 0));
      }
    } else {
      gen.add(LedgerEntry(
          date: t.date,
          label: label,
          txn: t,
          debit: type.partySign > 0 ? t.total : 0,
          credit: type.partySign < 0 ? t.total : 0));
    }
    for (final e in gen) {
      if (from != null && e.date.isBefore(dateOnly(from))) {
        opening += e.debit - e.credit;
      } else if (to == null || !e.date.isAfter(to)) {
        body.add(e);
      }
    }
  }
  entries.add(LedgerEntry(
      date: from ?? party.openingDate,
      label: 'Opening balance',
      debit: opening > 0 ? opening : 0,
      credit: opening < 0 ? -opening : 0));
  entries.addAll(body);
  var running = 0.0;
  for (final e in entries) {
    running = round2(running + e.debit - e.credit);
    e.balance = running;
  }
  return entries;
}

/// Cash or bank account statement.
List<LedgerEntry> accountStatement(Account account, List<Txn> txns,
    {DateTime? from, DateTime? to}) {
  var opening = account.openingBalance;
  final body = <LedgerEntry>[];
  final rows = txns
      .where((t) => t.accountId == account.id || t.toAccountId == account.id)
      .sorted((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : a.id.compareTo(b.id);
  });
  for (final t in rows) {
    final d = accountDelta(t, account.id);
    if (d == 0) continue;
    final type = typeOf(t);
    final who = t.partyName.isNotEmpty ? ' · ${t.partyName}' : (t.category.isNotEmpty ? ' · ${t.category}' : '');
    final e = LedgerEntry(
        date: t.date,
        label: '${type.shortLabel} ${docNumber(t)}$who'.trim(),
        txn: t,
        debit: d > 0 ? d : 0,
        credit: d < 0 ? -d : 0);
    if (from != null && t.date.isBefore(dateOnly(from))) {
      opening += d;
    } else if (to == null || !t.date.isAfter(to)) {
      body.add(e);
    }
  }
  final entries = [
    LedgerEntry(
        date: from ?? DateTime(2000),
        label: 'Opening balance',
        debit: opening > 0 ? opening : 0,
        credit: opening < 0 ? -opening : 0),
    ...body,
  ];
  var running = 0.0;
  for (final e in entries) {
    running = round2(running + e.debit - e.credit);
    e.balance = running;
  }
  return entries;
}

bool inRange(DateTime d, DateTime from, DateTime to) {
  // Asked for every line of the books with the same two days, and working
  // out the ends of a day is slow, so the last answer is kept.
  if (!identical(from, _from) || !identical(to, _to)) {
    _from = from;
    _to = to;
    _start = dateOnly(from);
    _end = DateTime(to.year, to.month, to.day, 23, 59, 59);
  }
  return !d.isBefore(_start) && !d.isAfter(_end);
}

DateTime? _from, _to;
late DateTime _start, _end;

class DashboardSummary {
  DashboardSummary({
    required this.toCollect,
    required this.toPay,
    required this.cashBank,
    required this.salesToday,
    required this.salesMonth,
    required this.purchasesMonth,
    required this.expensesMonth,
    required this.monthlySales,
    required this.overdueCount,
    required this.lowStockCount,
  });

  final double toCollect;
  final double toPay;
  final double cashBank;
  final double salesToday;
  final double salesMonth;
  final double purchasesMonth;
  final double expensesMonth;

  /// Last 6 months (oldest first): month start -> net sales.
  final List<MapEntry<DateTime, double>> monthlySales;
  final int overdueCount;
  final int lowStockCount;
}

DashboardSummary dashboard({
  required List<Txn> txns,
  required Map<int, double> partyBal,
  required Map<int, double> accountBal,
  required Map<int, double> dues,
  required List<Item> items,
  required Map<int, double> stock,
  DateTime? now,
}) {
  final today = dateOnly(now ?? DateTime.now());
  final monthStart = DateTime(today.year, today.month, 1);
  double sum(TxnType type, DateTime from) => txns
      .where((t) => isActive(t) && t.type == type.name && !t.date.isBefore(from))
      .fold(0.0, (a, t) => a + t.total);
  final months = <MapEntry<DateTime, double>>[];
  for (var i = 5; i >= 0; i--) {
    final start = DateTime(today.year, today.month - i, 1);
    final end = DateTime(start.year, start.month + 1, 1);
    var v = 0.0;
    for (final t in txns) {
      if (!isActive(t) || t.date.isBefore(start) || !t.date.isBefore(end)) continue;
      if (t.type == TxnType.saleInvoice.name) v += t.total;
      if (t.type == TxnType.saleReturn.name) v -= t.total;
    }
    months.add(MapEntry(start, round2(v)));
  }
  var overdue = 0;
  for (final t in txns) {
    if (t.type != TxnType.saleInvoice.name || !isActive(t)) continue;
    if (payStatus(t, dues[t.id] ?? 0, today: today) == PayStatus.overdue) overdue++;
  }
  final low = items.where((i) =>
      i.itemType == 'product' &&
      i.lowStockAlert > 0 &&
      (stock[i.id] ?? 0) <= i.lowStockAlert).length;
  return DashboardSummary(
    toCollect: round2(partyBal.values.where((v) => v > 0).sum),
    toPay: round2(-partyBal.values.where((v) => v < 0).sum),
    cashBank: round2(accountBal.values.sum),
    salesToday: round2(sum(TxnType.saleInvoice, today)),
    salesMonth: round2(sum(TxnType.saleInvoice, monthStart)),
    purchasesMonth: round2(sum(TxnType.purchaseBill, monthStart)),
    expensesMonth: round2(sum(TxnType.expense, monthStart)),
    monthlySales: months,
    overdueCount: overdue,
    lowStockCount: low,
  );
}
