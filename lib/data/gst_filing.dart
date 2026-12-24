import 'package:collection/collection.dart';

import '../core/format.dart';
import 'books.dart';
import 'db.dart';
import 'gst_reports.dart';
import 'txn_type.dart';

// Which GST returns have been filed, when they are due, and the credit
// brought forward. All of it is kept in the settings (one entry for each
// month filed), so it syncs and is part of the backup.

enum GstReturn {
  gstr1('GSTR-1'),
  gstr3b('GSTR-3B');

  const GstReturn(this.label);
  final String label;

  String key(DateTime month) => 'gst.filed.$name.${_ym(month)}';

  /// Whether a document of [type] is counted in this return.
  bool counts(TxnType type) => switch (this) {
        GstReturn.gstr1 => const [TxnType.saleInvoice, TxnType.saleReturn].contains(type),
        GstReturn.gstr3b => const [
            TxnType.saleInvoice,
            TxnType.saleReturn,
            TxnType.purchaseBill,
            TxnType.purchaseReturn,
            TxnType.expense,
          ].contains(type),
      };
}

/// Setting for a business in the quarterly scheme (QRMP): it files both
/// returns once in 3 months.
const quarterlyKey = 'gst.quarterly';

bool filesQuarterly(Map<String, String> settings) => settings[quarterlyKey] == '1';

String _ym(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

/// First month of the return that holds [date].
DateTime returnStart(DateTime date, {required bool quarterly}) =>
    DateTime(date.year, quarterly ? ((date.month - 1) ~/ 3) * 3 + 1 : date.month);

DateTime _next(DateTime start, bool quarterly) => DateTime(start.year, start.month + (quarterly ? 3 : 1));

/// States whose quarterly GSTR-3B is due on the 22nd. The others file by the
/// 24th.
const _due22 = {'22', '23', '24', '26', '27', '29', '30', '31', '32', '33', '34', '35', '36', '37'};

/// Last day to file [r] for the return starting at [start]. [either] is set
/// when the state doesn't settle between the 22nd and the 24th; the date is
/// then the 24th.
({DateTime date, bool either}) returnDueDate(GstReturn r, DateTime start, Map<String, String> settings) {
  final quarterly = filesQuarterly(settings);
  final after = _next(start, quarterly);
  DateTime on(int day) => DateTime(after.year, after.month, day);
  if (r == GstReturn.gstr1) return (date: on(quarterly ? 13 : 11), either: false);
  if (!quarterly) return (date: on(20), either: false);
  final state = settings['business.stateCode'] ?? '';
  final known = _due22.contains(state) || (int.tryParse(state) ?? 99) <= 21 || state == '38';
  return (date: on(_due22.contains(state) ? 22 : 24), either: !known);
}

/// "20 Dec 2026", or "22 or 24 Jan 2027" when it depends on the state.
String dueDateText(DateTime date, {bool either = false}) => either ? '22 or 24 ${monthYear(date)}' : dateFmt(date);

/// "Nov 2026", or "Oct to Dec 2026" for a quarter.
String returnPeriodText(DateTime start, {required bool quarterly}) => quarterly
    ? '${monthYear(start).split(' ').first} to ${monthYear(DateTime(start.year, start.month + 2))}'
    : monthYear(start);

/// The months of the return that [from] to [to] covers: one month, or one
/// quarter for a business that files every 3 months. Empty for any other
/// span, which no single return covers.
List<DateTime> filingMonths(DateTime from, DateTime to, {bool quarterly = false}) {
  final start = returnStart(from, quarterly: quarterly);
  final end = _next(start, quarterly);
  if (dateOnly(from) != start || DateTime(to.year, to.month, to.day + 1) != end) return const [];
  return [for (var m = start; m.isBefore(end); m = DateTime(m.year, m.month + 1)) m];
}

/// Day the return for [month] was marked as filed, or null.
DateTime? filedOn(Map<String, String> settings, GstReturn r, DateTime month) =>
    DateTime.tryParse(settings[r.key(month)] ?? '');

/// The return to file next, or the oldest one that was missed.
///
/// A missed return is one that has documents and wasn't marked as filed.
/// Months before the first one marked as filed were filed without the app;
/// when nothing was ever marked, only the last return that ended counts.
({DateTime start, DateTime due, bool either}) nextReturn(
    GstReturn r, DateTime today, List<Txn> txns, Map<String, String> settings) {
  final quarterly = filesQuarterly(settings);
  final day = dateOnly(today);
  final current = returnStart(day, quarterly: quarterly);
  final previous = returnStart(DateTime(current.year, current.month, 0), quarterly: quarterly);
  bool filed(DateTime start) {
    for (var m = start; m.isBefore(_next(start, quarterly)); m = DateTime(m.year, m.month + 1)) {
      if (filedOn(settings, r, m) == null) return false;
    }
    return true;
  }

  ({DateTime start, DateTime due, bool either}) of(DateTime start) {
    final due = returnDueDate(r, start, settings);
    return (start: start, due: due.date, either: due.either);
  }

  final prefix = 'gst.filed.${r.name}.';
  final first = [
    for (final e in settings.entries)
      if (e.key.startsWith(prefix) && DateTime.tryParse(e.value) != null)
        ?DateTime.tryParse('${e.key.substring(prefix.length)}-01'),
  ].minOrNull;
  final busy = {
    for (final t in txns)
      if (isActive(t) && r.counts(typeOf(t))) returnStart(t.date, quarterly: quarterly),
  };
  var start = first == null ? previous : returnStart(first, quarterly: quarterly);
  for (; start.isBefore(current); start = _next(start, quarterly)) {
    if (!busy.contains(start) || filed(start)) continue;
    return of(start);
  }
  // Nothing missed. A return without documents is still to be filed, so the
  // last one shows until its day has passed.
  start = previous;
  while (filed(start) || (start == previous && day.isAfter(of(start).due))) {
    start = _next(start, quarterly);
  }
  return of(start);
}

/// Filed returns that already hold the figures of a [type] document dated
/// [date], as "GSTR-1 for Nov 2026".
List<String> filedReturns(Map<String, String> settings, TxnType type, DateTime date) => [
      for (final r in GstReturn.values)
        if (r.counts(type) && filedOn(settings, r, date) != null) '${r.label} for ${monthYear(date)}',
    ];

String openingCreditKey(DateTime month) => 'gst.credit.${_ym(month)}';

String encodeCredit(TaxHeads c) => '${c.igst},${c.cgst},${c.sgst}';

TaxHeads? _decodeCredit(String? s) {
  final p = (s ?? '').split(',').map(double.tryParse).toList();
  if (p.length != 3 || p.contains(null)) return null;
  return (igst: p[0]!, cgst: p[1]!, sgst: p[2]!);
}

/// What the return before [month] leaves for it: input [credit], and
/// [output] tax below zero.
///
/// It starts from the balance the user typed from the portal, or, when they
/// typed nothing, from the first month with GST documents ([since] is null
/// then), and runs on from return to return.
({TaxHeads credit, TaxHeads output, bool typed, DateTime? since}) openingCredit(
    Map<String, String> settings, DateTime month, List<Txn> txns, List<TxnLine> lines,
    {required String businessState}) {
  final quarterly = filesQuarterly(settings);
  final target = DateTime(month.year, month.month);
  DateTime? since;
  for (final k in settings.keys.where((k) => k.startsWith('gst.credit.'))) {
    final m = DateTime.tryParse('${k.substring('gst.credit.'.length)}-01');
    if (m == null || _decodeCredit(settings[k]) == null || m.isAfter(target)) continue;
    if (since == null || m.isAfter(since)) since = m;
  }
  final byStart = groupBy(
      txns.where((t) => isActive(t) && GstReturn.gstr3b.counts(typeOf(t)) && t.date.isBefore(target)),
      (Txn t) => returnStart(t.date, quarterly: quarterly));
  var m = since ?? byStart.keys.minOrNull ?? target;
  var credit = since == null ? noCredit : _decodeCredit(settings[openingCreditKey(since)])!;
  var output = noCredit;
  final linesByTxn = m.isBefore(target) ? groupBy(lines, (TxnLine l) => l.txnId) : const <int, List<TxnLine>>{};
  while (m.isBefore(target)) {
    final start = returnStart(m, quarterly: quarterly);
    var end = _next(start, quarterly);
    if (end.isAfter(target)) end = target;
    final r = gstr3bOf(byStart[start] ?? const [], linesByTxn,
        from: m, to: DateTime(end.year, end.month, 0), businessState: businessState, opening: credit, openingOutput: output);
    credit = r.itcCarryForward;
    output = r.outputCarryForward;
    m = end;
  }
  return (credit: credit, output: output, typed: since == target, since: since);
}
