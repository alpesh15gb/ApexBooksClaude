import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';

// Pure logic behind the sales hub, the document lists and the invoice
// form (area 1). No widgets here, so everything is easy to test.

/// The document kinds shown as tabs in the sales hub.
enum SalesTab {
  invoices('Invoices', TxnType.saleInvoice),
  estimates('Estimates', TxnType.estimate),
  challans('Challans', TxnType.deliveryChallan),
  paymentsIn('Payments in', TxnType.paymentIn),
  creditNotes('Credit notes', TxnType.saleReturn);

  const SalesTab(this.label, this.type);
  final String label;
  final TxnType type;
}

/// Where a document stands, for badges and filters.
enum DocStatus {
  paid('Paid'),
  partial('Partly paid'),
  unpaid('Unpaid'),
  overdue('Overdue'),
  open('Open'),
  converted('Converted'),
  cancelled('Cancelled'),
  deleted('Deleted'),
  done('Recorded');

  const DocStatus(this.label);
  final String label;
}

/// Status chips of a document list.
enum StatusFilter {
  all('All'),
  unpaid('Unpaid'),
  partial('Partly paid'),
  overdue('Overdue'),
  dueSoon('Due in 7 days'),
  paid('Paid'),
  open('Open'),
  converted('Converted');

  const StatusFilter(this.label);
  final String label;

  /// Which chips make sense for a document type.
  static List<StatusFilter> forType(TxnType? type) {
    if (type == null) return const [all];
    if (type == TxnType.saleInvoice || type == TxnType.purchaseBill) {
      return const [all, unpaid, partial, overdue, dueSoon, paid];
    }
    if (type.isDraftLike) return const [all, open, converted];
    return const [all];
  }
}

/// True for documents that carry a balance due (invoices and bills).
bool hasDue(TxnType t) => t == TxnType.saleInvoice || t == TxnType.purchaseBill;

/// Whether [t] can have money outstanding: [hasDue] or an unpaid expense.
bool canOwe(Txn t) => hasDue(typeOf(t)) || isUnpaidExpense(t);

DocStatus docStatus(Txn t, double due, {DateTime? today}) {
  if (isDeleted(t)) return DocStatus.deleted;
  if (t.status == 'cancelled') return DocStatus.cancelled;
  if (t.status == 'converted') return DocStatus.converted;
  final type = typeOf(t);
  if (type.isDraftLike) return DocStatus.open;
  if (!canOwe(t)) return DocStatus.done;
  return switch (payStatus(t, due, today: today)) {
    PayStatus.paid => DocStatus.paid,
    PayStatus.partial => DocStatus.partial,
    PayStatus.unpaid => DocStatus.unpaid,
    PayStatus.overdue => DocStatus.overdue,
  };
}

/// Money is owed and falls due today or in the next 7 days.
bool isDueSoon(Txn t, double due, {DateTime? today}) {
  if (!isActive(t) || t.dueDate == null || due <= 0.009) return false;
  final days = dateOnly(t.dueDate!).difference(dateOnly(today ?? DateTime.now())).inDays;
  return days >= 0 && days <= 7;
}

/// Whether [t] passes the chip [f].
bool docMatches(StatusFilter f, Txn t, double due, {DateTime? today}) =>
    f == StatusFilter.dueSoon ? isDueSoon(t, due, today: today) : statusMatches(f, docStatus(t, due, today: today));

bool statusMatches(StatusFilter f, DocStatus s) => switch (f) {
      // Goes by the due date, so [docMatches] answers it.
      StatusFilter.dueSoon => false,
      StatusFilter.all => true,
      // "Unpaid" means money is still owed, so it includes partly paid
      // and overdue documents.
      StatusFilter.unpaid =>
        s == DocStatus.unpaid || s == DocStatus.partial || s == DocStatus.overdue,
      StatusFilter.partial => s == DocStatus.partial,
      StatusFilter.overdue => s == DocStatus.overdue,
      StatusFilter.paid => s == DocStatus.paid,
      StatusFilter.open => s == DocStatus.open,
      StatusFilter.converted => s == DocStatus.converted,
    };

/// Search by party, number, reference, category or amount.
bool matchesQuery(Txn t, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  final amount = q.replaceAll(',', '').replaceAll('₹', '');
  return t.partyName.toLowerCase().contains(q) ||
      docNumber(t).toLowerCase().contains(q) ||
      t.refNo.toLowerCase().contains(q) ||
      t.category.toLowerCase().contains(q) ||
      (amount.isNotEmpty && t.total.toStringAsFixed(2).contains(amount));
}

/// Documents of [type] (or all when null) that pass the filters, newest first
/// (the input order is kept).
List<Txn> filterDocs(
  List<Txn> txns, {
  TxnType? type,
  StatusFilter status = StatusFilter.all,
  String query = '',
  Map<int, double> dues = const {},
  DateTime? from,
  DateTime? to,
  DateTime? today,
}) =>
    [
      for (final t in txns)
        if ((type == null || t.type == type.name) &&
            (from == null || to == null || inRange(t.date, from, to)) &&
            docMatches(status, t, dues[t.id] ?? 0, today: today) &&
            matchesQuery(t, query))
          t,
    ];

/// Count of documents per status chip, for the chip labels.
Map<StatusFilter, int> statusCounts(List<Txn> docs, Map<int, double> dues, {DateTime? today}) {
  final m = <StatusFilter, int>{};
  for (final t in docs) {
    for (final f in StatusFilter.values) {
      if (docMatches(f, t, dues[t.id] ?? 0, today: today)) m[f] = (m[f] ?? 0) + 1;
    }
  }
  return m;
}

/// A run of documents under one date heading.
class DateGroup {
  DateGroup(this.label, this.txns);
  final String label;
  final List<Txn> txns;

  double get total => txns.where(isActive).fold(0.0, (a, t) => a + t.total);
}

/// Heading for a date: "Today", "Yesterday", the day for the last week,
/// then the month.
String dayLabel(DateTime d, DateTime today) {
  final a = dateOnly(d);
  final b = dateOnly(today);
  final days = b.difference(a).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days > 1 && days < 7) return dateFmt(a);
  if (days < 0) return dateFmt(a);
  return monthYear(a);
}

/// Groups documents (already sorted newest first) by [dayLabel].
List<DateGroup> groupByDate(List<Txn> txns, {DateTime? today}) {
  final now = today ?? DateTime.now();
  final groups = <DateGroup>[];
  for (final t in txns) {
    final label = dayLabel(t.date, now);
    if (groups.isEmpty || groups.last.label != label) {
      groups.add(DateGroup(label, [t]));
    } else {
      groups.last.txns.add(t);
    }
  }
  return groups;
}

/// Figures for the summary strip of a document list.
class DocSummary {
  DocSummary({
    required this.thisMonth,
    required this.lastMonth,
    required this.thisMonthCount,
    required this.unpaid,
    required this.unpaidCount,
    required this.overdue,
    required this.overdueCount,
    required this.trend,
  });

  /// Total of active documents dated this month.
  final double thisMonth;
  final double lastMonth;
  final int thisMonthCount;

  /// Balance still due on active invoices or bills.
  final double unpaid;
  final int unpaidCount;
  final double overdue;
  final int overdueCount;

  /// Month totals for the last six months, oldest first.
  final List<double> trend;

  /// Change against last month in percent, or null when there is nothing
  /// to compare with.
  double? get delta => lastMonth <= 0 ? null : (thisMonth - lastMonth) / lastMonth * 100;
}

DocSummary docSummary(List<Txn> txns, TxnType type, Map<int, double> dues, {DateTime? today}) {
  final now = today ?? DateTime.now();
  final monthStart = DateTime(now.year, now.month);
  final lastStart = DateTime(now.year, now.month - 1);
  var thisMonth = 0.0, lastMonth = 0.0, unpaid = 0.0, overdue = 0.0;
  var count = 0, unpaidCount = 0, overdueCount = 0;
  final trend = List<double>.filled(6, 0);
  for (final t in txns) {
    if (t.type != type.name || t.status == 'cancelled') continue;
    final d = dateOnly(t.date);
    if (!d.isBefore(monthStart)) {
      thisMonth += t.total;
      count++;
    } else if (!d.isBefore(lastStart)) {
      lastMonth += t.total;
    }
    final monthsAgo = (now.year - d.year) * 12 + now.month - d.month;
    if (monthsAgo >= 0 && monthsAgo < 6) trend[5 - monthsAgo] += t.total;
    if (t.status == 'active' && hasDue(type)) {
      final due = dues[t.id] ?? 0;
      if (due > 0.009) {
        unpaid += due;
        unpaidCount++;
        if (payStatus(t, due, today: now) == PayStatus.overdue) {
          overdue += due;
          overdueCount++;
        }
      }
    }
  }
  return DocSummary(
    thisMonth: thisMonth,
    lastMonth: lastMonth,
    thisMonthCount: count,
    unpaid: unpaid,
    unpaidCount: unpaidCount,
    overdue: overdue,
    overdueCount: overdueCount,
    trend: trend,
  );
}

/// Party ids used most recently on documents of the given side, newest
/// first, without repeats.
List<int> recentPartyIds(List<Txn> txns, TxnSide side, {int limit = 5}) {
  final seen = <int>{};
  for (final t in txns) {
    if (t.partyId == null) continue;
    if (typeOf(t).side != side) continue;
    if (seen.add(t.partyId!) && seen.length >= limit) break;
  }
  return seen.toList();
}

/// Item ids used most recently on documents of the given side, newest
/// first. [txns] must be sorted newest first.
List<int> recentItemIds(List<Txn> txns, List<TxnLine> lines, TxnSide side, {int limit = 6}) {
  final byTxn = <int, List<int>>{};
  for (final l in lines) {
    if (l.itemId != null) (byTxn[l.txnId] ??= []).add(l.itemId!);
  }
  final seen = <int>{};
  for (final t in txns) {
    if (!typeOf(t).hasItems || typeOf(t).side != side) continue;
    for (final id in byTxn[t.id] ?? const <int>[]) {
      if (seen.add(id) && seen.length >= limit) return seen.toList();
    }
  }
  return seen.toList();
}

/// Items used last on the sale or purchase side, worked out once per change
/// of the books and not on every key typed in a form.
final recentItemsProvider = FutureProvider.family<List<int>, TxnSide>((ref, side) async {
  final s = await ref.watch(snapshotProvider.future);
  final latest = s.txns.where((t) => typeOf(t).hasItems && typeOf(t).side == side).take(60).toList();
  final lines = await ref.watch(txnRepoProvider).linesOfAll([for (final t in latest) t.id]);
  // Hidden items stay off the list.
  final shown = [for (final l in lines) if (s.itemById[l.itemId]?.isActive ?? false) l];
  return recentItemIds(latest, shown, side, limit: 8);
});

/// Due date from the party's credit days, or null when they have none.
DateTime? dueDateFor(DateTime date, int creditDays) =>
    creditDays > 0 ? dateOnly(date).add(Duration(days: creditDays)) : null;

/// Plain sentence about a document's due state, e.g. "Due in 5 days".
String dueSentence(Txn t, double due, {DateTime? today}) {
  final now = dateOnly(today ?? DateTime.now());
  if (isDeleted(t)) return 'Deleted';
  if (t.status == 'cancelled') return 'Cancelled';
  if (t.status == 'converted') return 'Converted';
  final type = typeOf(t);
  if (type.isDraftLike) {
    if (t.dueDate == null) return 'Open';
    final left = dateOnly(t.dueDate!).difference(now).inDays;
    if (left < 0) return 'Expired ${dateFmt(t.dueDate!)}';
    return left == 0 ? 'Valid till today' : 'Valid for $left more ${left == 1 ? 'day' : 'days'}';
  }
  if (!canOwe(t)) return type.paidLabel;
  if (due <= 0.009) return 'Paid in full';
  if (t.dueDate == null) return '${inr(due)} due';
  final left = dateOnly(t.dueDate!).difference(now).inDays;
  if (left < 0) return 'Overdue by ${-left} ${left == -1 ? 'day' : 'days'}';
  if (left == 0) return 'Due today';
  return 'Due in $left ${left == 1 ? 'day' : 'days'}';
}

