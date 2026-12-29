import 'package:collection/collection.dart';

import '../../core/format.dart';
import '../../core/gst.dart' show halfTax;
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/txn_type.dart';

/// Pure helpers behind the purchases hub and the expenses view. Nothing here
/// touches the database or Flutter, so it is easy to test.

/// Tabs of the purchases hub, in order.
enum PurchaseTab {
  bills('Bills', TxnType.purchaseBill),
  orders('Orders', TxnType.purchaseOrder),
  paymentsOut('Payments out', TxnType.paymentOut),
  debitNotes('Debit notes', TxnType.purchaseReturn),
  expenses('Expenses', TxnType.expense);

  const PurchaseTab(this.label, this.type);
  final String label;
  final TxnType type;

  static PurchaseTab forType(TxnType t) =>
      PurchaseTab.values.firstWhere((p) => p.type == t, orElse: () => PurchaseTab.bills);
}

/// Status filter chips shown above a tab's list.
enum PurchaseFilter {
  all('All'),
  unpaid('Unpaid'),
  partial('Partly paid'),
  overdue('Overdue'),
  paid('Paid'),
  open('Open'),
  converted('Converted'),
  cancelled('Cancelled');

  const PurchaseFilter(this.label);
  final String label;

  static List<PurchaseFilter> forTab(PurchaseTab tab) => switch (tab) {
        PurchaseTab.bills => const [all, unpaid, partial, overdue, paid],
        PurchaseTab.orders => const [all, open, converted, cancelled],
        PurchaseTab.expenses => const [all, unpaid, paid],
        _ => const [all],
      };
}

/// Whether [t] passes [filter], given its outstanding amount [due].
bool matchesFilter(Txn t, PurchaseFilter filter, double due, {DateTime? today}) {
  switch (filter) {
    case PurchaseFilter.all:
      return true;
    case PurchaseFilter.cancelled:
      return t.status == 'cancelled';
    case PurchaseFilter.converted:
      return t.status == 'converted';
    case PurchaseFilter.open:
      return t.status == 'active';
    case PurchaseFilter.unpaid:
    case PurchaseFilter.partial:
    case PurchaseFilter.overdue:
    case PurchaseFilter.paid:
      if (t.status != 'active') return false;
      final s = payStatus(t, due, today: today);
      return switch (filter) {
        PurchaseFilter.unpaid => s == PayStatus.unpaid || s == PayStatus.overdue,
        PurchaseFilter.partial => s == PayStatus.partial,
        PurchaseFilter.overdue => s == PayStatus.overdue,
        _ => s == PayStatus.paid,
      };
  }
}

/// Free-text search over party, number, supplier bill number, category,
/// notes and amount.
bool matchesQuery(Txn t, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return t.partyName.toLowerCase().contains(q) ||
      docNumber(t).toLowerCase().contains(q) ||
      t.refNo.toLowerCase().contains(q) ||
      t.category.toLowerCase().contains(q) ||
      t.notes.toLowerCase().contains(q) ||
      t.total.toStringAsFixed(2).contains(q);
}

DateTime monthStart(DateTime d) => DateTime(d.year, d.month, 1);

bool inMonth(DateTime d, DateTime month) => d.year == month.year && d.month == month.month;

/// Total of active documents of [type] dated in [month].
double monthTotal(List<Txn> txns, TxnType type, DateTime month) => round2(txns
    .where((t) => isActive(t) && t.type == type.name && inMonth(t.date, month))
    .fold(0.0, (a, t) => a + t.total));

/// Monthly totals of [type] for the [count] months ending with [end]'s month,
/// oldest first.
List<MapEntry<DateTime, double>> monthlyTotals(List<Txn> txns, TxnType type,
    {required DateTime end, int count = 6}) {
  return [
    for (var i = count - 1; i >= 0; i--)
      () {
        final m = DateTime(end.year, end.month - i, 1);
        return MapEntry(m, monthTotal(txns, type, m));
      }(),
  ];
}

/// Percentage change from [previous] to [current]; null when there is no
/// base to compare with.
double? percentChange(double current, double previous) {
  if (previous.abs() < 0.005) return null;
  return (current - previous) / previous.abs() * 100;
}

/// Whether money can be owed on [t]: a purchase bill, or an expense saved as
/// not paid yet.
bool canBeOwed(Txn t) => t.type == TxnType.purchaseBill.name || isUnpaidExpense(t);

/// Whether the supplier's bill can be attached to [t].
bool takesBill(Txn t) => t.type == TxnType.purchaseBill.name || t.type == TxnType.expense.name;

/// Sum of what is still owed on active purchase bills.
double billsToPay(List<Txn> txns, Map<int, double> dues) => round2(txns
    .where((t) => isActive(t) && t.type == TxnType.purchaseBill.name)
    .fold(0.0, (a, t) => a + (dues[t.id] ?? 0)));

/// Expense totals by category for [month], biggest first. Empty categories
/// are grouped as "Uncategorised".
List<MapEntry<String, double>> expenseByCategory(List<Txn> txns, DateTime month) {
  final m = <String, double>{};
  for (final t in txns) {
    if (!isActive(t) || t.type != TxnType.expense.name || !inMonth(t.date, month)) continue;
    final k = t.category.isEmpty ? 'Uncategorised' : t.category;
    m[k] = round2((m[k] ?? 0) + t.total);
  }
  return m.entries.sorted((a, b) => b.value.compareTo(a.value));
}

/// Keeps the [max] biggest slices and folds the rest into "Other".
List<MapEntry<String, double>> topSlices(List<MapEntry<String, double>> entries, {int max = 5}) {
  if (entries.length <= max) return entries;
  final head = entries.take(max - 1).toList();
  final rest = entries.skip(max - 1).fold(0.0, (a, e) => a + e.value);
  return [...head, MapEntry('Other', round2(rest))];
}

/// Categories used before, most recently used first, for the quick
/// category chips of the expense form. [defaults] fill up the rest.
List<String> recentCategories(List<Txn> txns, TxnType type, List<String> defaults, {int limit = 12}) {
  final seen = <String>[];
  for (final t in txns) {
    if (t.type != type.name || t.category.isEmpty) continue;
    if (!seen.contains(t.category)) seen.add(t.category);
  }
  for (final d in defaults) {
    if (seen.length >= limit) break;
    if (!seen.contains(d)) seen.add(d);
  }
  return seen.take(limit).toList();
}

/// A day header in a list grouped by date: "Today", "Yesterday" or a date.
String dayLabel(DateTime d, {DateTime? today}) {
  final now = dateOnly(today ?? DateTime.now());
  final day = dateOnly(d);
  final diff = now.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return dateFmt(day);
}

/// Groups [txns] (already newest first) by calendar day, keeping order.
List<(DateTime, List<Txn>)> groupByDay(List<Txn> txns) {
  final out = <(DateTime, List<Txn>)>[];
  for (final t in txns) {
    final d = dateOnly(t.date);
    if (out.isNotEmpty && out.last.$1 == d) {
      out.last.$2.add(t);
    } else {
      out.add((d, [t]));
    }
  }
  return out;
}

/// GST split for an expense whose [amount] includes tax at [rate] percent.
/// Intra-state expenses split into CGST and SGST, inter-state into IGST.
({double taxable, double cgst, double sgst, double igst}) expenseTaxSplit(
    double amount, double rate, {bool interState = false}) {
  if (rate <= 0 || amount <= 0) return (taxable: round2(amount), cgst: 0, sgst: 0, igst: 0);
  final taxable = round2(amount * 100 / (100 + rate));
  final tax = round2(amount - taxable);
  if (interState) return (taxable: taxable, cgst: 0, sgst: 0, igst: tax);
  // CGST and SGST are always equal; an odd paisa stays in the taxable value.
  final half = halfTax(tax);
  return (taxable: round2(amount - 2 * half), cgst: half, sgst: half, igst: 0);
}
