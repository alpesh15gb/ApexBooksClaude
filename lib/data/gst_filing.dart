import '../core/format.dart';
import 'db.dart';
import 'gst_reports.dart';
import 'txn_type.dart';

// Which GST returns have been filed, and the credit brought forward. Both are
// kept in the settings, one entry for each month, so they sync and are part
// of the backup.

enum GstReturn {
  gstr1('GSTR-1', 11),
  gstr3b('GSTR-3B', 20);

  const GstReturn(this.label, this.dueDay);
  final String label;

  /// Day of the next month it is due.
  final int dueDay;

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

String _ym(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

/// Whole months covered by a period; empty when it is not made of whole
/// months, or is longer than a quarter. Returns are filed by month or quarter.
List<DateTime> filingMonths(DateTime from, DateTime to) {
  if (from.day != 1 || DateTime(to.year, to.month, to.day + 1).day != 1) return const [];
  final months = <DateTime>[];
  for (var m = DateTime(from.year, from.month); !m.isAfter(to); m = DateTime(m.year, m.month + 1)) {
    months.add(m);
    if (months.length > 3) return const [];
  }
  return months;
}

/// Day the return for [month] was marked as filed, or null.
DateTime? filedOn(Map<String, String> settings, GstReturn r, DateTime month) =>
    DateTime.tryParse(settings[r.key(month)] ?? '');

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

/// Input credit brought into [month].
///
/// The user types it once, from the portal, for the month they start with.
/// Every later month brings forward what the month before left over.
({TaxHeads credit, bool typed, DateTime? since}) openingCredit(
    Map<String, String> settings, DateTime month, List<Txn> txns, List<TxnLine> lines,
    {required String businessState}) {
  final target = DateTime(month.year, month.month);
  DateTime? since;
  for (final k in settings.keys.where((k) => k.startsWith('gst.credit.'))) {
    final m = DateTime.tryParse('${k.substring('gst.credit.'.length)}-01');
    if (m == null || _decodeCredit(settings[k]) == null || m.isAfter(target)) continue;
    if (since == null || m.isAfter(since)) since = m;
  }
  if (since == null) return (credit: noCredit, typed: false, since: null);
  var credit = _decodeCredit(settings[openingCreditKey(since)])!;
  for (var m = since; m.isBefore(target); m = DateTime(m.year, m.month + 1)) {
    credit = buildGstr3b(txns, lines,
            from: m, to: DateTime(m.year, m.month + 1, 0), businessState: businessState, opening: credit)
        .itcCarryForward;
  }
  return (credit: credit, typed: since == target, since: since);
}
