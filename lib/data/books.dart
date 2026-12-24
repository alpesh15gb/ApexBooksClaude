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

/// [amount] of one document, settled by another.
class SettledLink {
  const SettledLink(this.sourceId, this.docId, this.amount, {this.chosen = false});

  /// The payment, note or bill that settles; null for an opening balance.
  final int? sourceId;

  /// The invoice or bill that is settled; null for an opening balance.
  final int? docId;
  final double amount;

  /// Chosen by the user rather than oldest first.
  final bool chosen;
}

/// What is still open after every payment, note and opening balance is
/// matched. For each party:
/// open invoices - open bills + [opening] - [unused] = party balance.
class BooksDues {
  /// Amount still due per invoice and bill.
  final docs = <int, double>{};

  /// Part of each party's opening balance still open, signed like
  /// [Party.openingBalance].
  final opening = <int, double>{};

  /// Money not matched to anything per party: positive when they paid ahead,
  /// negative when you did.
  final unused = <int, double>{};

  /// What is left of each payment, note or overpaid document, by id. Only
  /// those with something left are listed.
  final free = <int, double>{};

  final links = <SettledLink>[];
}

/// A document (or, without an id, an opening balance) while it is being
/// matched. [left] is signed: positive raises what the party owes you.
class _Open {
  _Open(this.id, this.left);
  final int? id;
  double left;
}

/// Works out what is still due, party by party, from the amounts the user
/// put on each document ([settlements]). Money that was not put on anything
/// stays with the party as an advance.
///
/// With [oldestFirst] that money goes to the oldest dues too, for "put it on
/// the oldest" where the user asks for it.
BooksDues settleBooks(List<Party> parties, List<Txn> txns, [List<Settlement> settlements = const [], bool oldestFirst = false]) {
  final out = BooksDues();
  final byParty = <int, List<Txn>>{};
  final partyOf = <int, int>{};
  for (final t in txns) {
    final pid = t.partyId;
    if (pid == null || !isActive(t) || (typeOf(t).partySign == 0 && !isUnpaidExpense(t))) continue;
    (byParty[pid] ??= []).add(t);
    if (settlements.isNotEmpty) partyOf[t.id] = pid;
  }
  final chosen = <int, List<Settlement>>{};
  for (final s in settlements.sortedBy<num>((s) => s.id)) {
    final pid = partyOf[s.sourceId];
    if (pid != null && s.amount > 0) (chosen[pid] ??= []).add(s);
  }
  final partyById = {for (final p in parties) p.id: p};
  for (final pid in {...partyById.keys, ...byParty.keys}) {
    _settleParty(out, pid, partyById[pid], byParty[pid] ?? const [], chosen[pid] ?? const [], oldestFirst);
  }
  return out;
}

void _settleParty(BooksDues out, int pid, Party? party, List<Txn> txns, List<Settlement> chosen, bool oldestFirst) {
  final opening = _Open(null, round2(party?.openingBalance ?? 0));
  final invoices = <_Open>[], bills = <_Open>[];
  // Payments, notes and anything paid over the total, by direction.
  final fromThem = <_Open>[], toThem = <_Open>[];
  final byId = <int?, _Open>{null: opening};
  final rows = txns.sorted((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : a.id.compareTo(b.id);
  });
  for (final t in rows) {
    final o = byId[t.id] = _Open(t.id, round2(partyDelta(t)));
    final type = typeOf(t);
    final isInvoice = type == TxnType.saleInvoice;
    final isBill = type == TxnType.purchaseBill || type == TxnType.expense;
    if (isInvoice || isBill) out.docs[t.id] = 0;
    if (isInvoice && o.left > 0) {
      invoices.add(o);
    } else if (isBill && o.left < 0) {
      bills.add(o);
    } else {
      (o.left < 0 ? fromThem : toThem).add(o);
    }
  }

  void settle(_Open source, _Open doc, double most, {bool chosen = false, bool link = true}) {
    if (source.left * doc.left >= 0) return;
    final v = [most, source.left.abs(), doc.left.abs()].min;
    if (v < 0.005) return;
    source.left = round2(source.left - v * source.left.sign);
    doc.left = round2(doc.left - v * doc.left.sign);
    if (link) out.links.add(SettledLink(source.id, doc.id, round2(v), chosen: chosen));
  }

  void match(Iterable<_Open> sources, Iterable<_Open> docs, {bool link = true}) {
    final open = docs.where((d) => d.left != 0).toList();
    var i = 0;
    for (final s in sources) {
      while (i < open.length && s.left != 0) {
        settle(s, open[i], double.infinity, link: link);
        if (open[i].left != 0) break;
        i++;
      }
    }
  }

  for (final s in chosen) {
    final source = byId[s.sourceId], doc = byId[s.docId];
    if (source == null || doc == null) continue;
    // An opening credit used on a document is kept the other way round, as a
    // settlement always has a source document.
    final credit = s.docId == null && (invoices.contains(source) || bills.contains(source));
    settle(credit ? doc : source, credit ? source : doc, s.amount, chosen: true);
  }

  final net = party?.partyType != 'both';
  if (oldestFirst) {
    // Each side settles its own dues, the opening balance being the oldest.
    // Money going the other way is a refund: it uses up the newest credit
    // before what is left settles anything.
    final theyOwe = opening.left > 0 ? [opening] : const <_Open>[];
    final youOwe = opening.left < 0 ? [opening] : const <_Open>[];
    if (party?.partyType == 'supplier') {
      match(fromThem, [...theyOwe, ...invoices]);
      match(fromThem, toThem.reversed, link: false);
      match([...theyOwe, ...toThem], [...youOwe, ...bills]);
      match(youOwe, invoices);
    } else {
      match(toThem, [...youOwe, ...bills]);
      if (net) match(toThem, fromThem.reversed, link: false);
      match([...youOwe, ...fromThem], [...theyOwe, ...invoices]);
      match(theyOwe, bills);
    }
  } else if (net) {
    // Money given back uses up the newest credit, so it can't be used twice.
    // It may also be meant for a document that is still open.
    if (party?.partyType == 'supplier') {
      if (invoices.every((d) => d.left == 0)) match(fromThem, toThem.reversed, link: false);
    } else if (bills.every((d) => d.left == 0)) {
      match(toThem, fromThem.reversed, link: false);
    }
  }

  for (final d in [...invoices, ...bills]) {
    out.docs[d.id!] = d.left.abs();
  }
  for (final o in [...fromThem, ...toThem]) {
    if (o.left != 0) out.free[o.id!] = o.left.abs();
  }
  out.opening[pid] = opening.left;
  out.unused[pid] = round2(-[...fromThem, ...toThem].fold<double>(0, (a, o) => a + o.left));
}

/// Amount still due per invoice and bill (see [settleBooks]).
Map<int, double> documentDues(List<Party> parties, List<Txn> txns, [List<Settlement> settlements = const []]) =>
    settleBooks(parties, txns, settlements).docs;

/// Pairs open bills with open invoices of the same party, oldest first, to
/// set one off against the other. Both lists hold id and amount due.
List<({int billId, int invoiceId, double amount})> planSetOff(
    List<(int, double)> bills, List<(int, double)> invoices) {
  final out = <({int billId, int invoiceId, double amount})>[];
  var i = 0, b = 0, billUsed = 0.0, invoiceUsed = 0.0;
  while (i < invoices.length && b < bills.length) {
    final bill = round2(bills[b].$2 - billUsed), invoice = round2(invoices[i].$2 - invoiceUsed);
    final v = bill < invoice ? bill : invoice;
    if (v > 0.009) out.add((billId: bills[b].$1, invoiceId: invoices[i].$1, amount: v));
    billUsed += v;
    invoiceUsed += v;
    if (bill - v < 0.009) {
      b++;
      billUsed = 0;
    }
    if (invoice - v < 0.009) {
      i++;
      invoiceUsed = 0;
    }
  }
  return out;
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
    final allowed = type.isPayment && t.discount > 0 ? ' (with ${inr(t.discount)} discount)' : '';
    final label = '${type.shortLabel} ${docNumber(t)}'.trim() + allowed;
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
      } else if (to == null || !dateOnly(e.date).isAfter(to)) {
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
    } else if (to == null || !dateOnly(t.date).isAfter(to)) {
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
