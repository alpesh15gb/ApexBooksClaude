import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/business.dart';
import '../../data/db.dart';
import '../../data/txn_type.dart';
import '../../pdf/invoice_pdf.dart' show upiLink;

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
  done('Recorded');

  const DocStatus(this.label);
  final String label;
}

/// Status chips of a document list.
enum StatusFilter {
  all('All'),
  unpaid('Unpaid'),
  partial('Partial'),
  overdue('Overdue'),
  paid('Paid'),
  open('Open'),
  converted('Converted');

  const StatusFilter(this.label);
  final String label;

  /// Which chips make sense for a document type.
  static List<StatusFilter> forType(TxnType? type) {
    if (type == null) return const [all];
    if (type == TxnType.saleInvoice || type == TxnType.purchaseBill) {
      return const [all, unpaid, partial, overdue, paid];
    }
    if (type.isDraftLike) return const [all, open, converted];
    return const [all];
  }
}

/// True for documents that carry a balance due (invoices and bills).
bool hasDue(TxnType t) => t == TxnType.saleInvoice || t == TxnType.purchaseBill;

DocStatus docStatus(Txn t, double due, {DateTime? today}) {
  if (t.status == 'cancelled') return DocStatus.cancelled;
  if (t.status == 'converted') return DocStatus.converted;
  final type = typeOf(t);
  if (type.isDraftLike) return DocStatus.open;
  if (!hasDue(type)) return DocStatus.done;
  return switch (payStatus(t, due, today: today)) {
    PayStatus.paid => DocStatus.paid,
    PayStatus.partial => DocStatus.partial,
    PayStatus.unpaid => DocStatus.unpaid,
    PayStatus.overdue => DocStatus.overdue,
  };
}

bool statusMatches(StatusFilter f, DocStatus s) => switch (f) {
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
            statusMatches(status, docStatus(t, dues[t.id] ?? 0, today: today)) &&
            matchesQuery(t, query))
          t,
    ];

/// Count of documents per status chip, for the chip labels.
Map<StatusFilter, int> statusCounts(List<Txn> docs, Map<int, double> dues, {DateTime? today}) {
  final m = <StatusFilter, int>{};
  for (final t in docs) {
    final s = docStatus(t, dues[t.id] ?? 0, today: today);
    for (final f in StatusFilter.values) {
      if (statusMatches(f, s)) m[f] = (m[f] ?? 0) + 1;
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

/// Due date from the party's credit days, or null when they have none.
DateTime? dueDateFor(DateTime date, int creditDays) =>
    creditDays > 0 ? dateOnly(date).add(Duration(days: creditDays)) : null;

/// Plain sentence about a document's due state, e.g. "Due in 5 days".
String dueSentence(Txn t, double due, {DateTime? today}) {
  final now = dateOnly(today ?? DateTime.now());
  if (t.status == 'cancelled') return 'Cancelled';
  if (t.status == 'converted') return 'Converted';
  final type = typeOf(t);
  if (type.isDraftLike) {
    if (t.dueDate == null) return 'Open';
    final left = dateOnly(t.dueDate!).difference(now).inDays;
    if (left < 0) return 'Expired ${dateFmt(t.dueDate!)}';
    return left == 0 ? 'Valid till today' : 'Valid for $left more ${left == 1 ? 'day' : 'days'}';
  }
  if (!hasDue(type)) return type.paidLabel;
  if (due <= 0.009) return 'Paid in full';
  if (t.dueDate == null) return '${inr(due)} due';
  final left = dateOnly(t.dueDate!).difference(now).inDays;
  if (left < 0) return 'Overdue by ${-left} ${left == -1 ? 'day' : 'days'}';
  if (left == 0) return 'Due today';
  return 'Due in $left ${left == 1 ? 'day' : 'days'}';
}

/// WhatsApp message for a document. Area 5 owns the final message
/// templates in lib/features/sharing/; until those land, area 1 uses this.
String docMessage(BusinessProfile b, Txn t, double due) {
  final type = typeOf(t);
  final name = t.partyName.isEmpty ? 'there' : t.partyName;
  final number = docNumber(t);
  final buf = StringBuffer('Hello $name,\n\n');
  buf.write('${type.shortLabel} $number dated ${dateFmt(t.date)} for ${inr(t.total)}');
  if (hasDue(type) && type == TxnType.saleInvoice) {
    if (due > 0.009) {
      buf.write('. Balance due: ${inr(due)}');
      if (t.dueDate != null) buf.write(' by ${dateFmt(t.dueDate!)}');
    } else {
      buf.write(' is fully paid. Thank you!');
    }
  }
  buf.write('.');
  if (type == TxnType.saleInvoice && due > 0.009 && b.upiId.isNotEmpty) {
    buf.write('\n\nPay by UPI: ${upiLink(upiId: b.upiId, payee: b.name, amount: due, note: 'Invoice $number')}');
  }
  buf.write('\n\nThank you,\n${b.name}');
  return buf.toString().replaceAll('..', '.').replaceAll('!.', '!');
}
