import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/item_costs.dart' show StockQty;
import '../../data/repos.dart';
import '../../data/txn_type.dart';
import 'doc_draft.dart';

// Credit and debit notes against the invoice or bill they return. A note is
// linked to its source when it is saved. Older and imported notes have no
// link; those know it by the source's number, kept as the note's reference,
// and the party.

/// The kind of return for an invoice or a bill.
TxnType returnTypeOf(TxnType source) =>
    source == TxnType.saleInvoice ? TxnType.saleReturn : TxnType.purchaseReturn;

/// The kind of document a return is made against, or null for other types.
TxnType? returnSourceType(TxnType type) => switch (type) {
      TxnType.saleReturn => TxnType.saleInvoice,
      TxnType.purchaseReturn => TxnType.purchaseBill,
      _ => null,
    };

/// Notes among [txns] that return goods of [source] and still count.
List<Txn> returnsOf(Iterable<Txn> txns, Txn source, [List<Settlement> links = const []]) {
  final linked = {for (final l in links) if (l.docId == source.id) l.sourceId};
  final elsewhere = {for (final l in links) if (l.docId != null && l.docId != source.id) l.sourceId};
  return [
    for (final t in txns)
      if (isActive(t) &&
          returnSourceType(typeOf(t)) == typeOf(source) &&
          (linked.contains(t.id) ||
              !elsewhere.contains(t.id) &&
                  t.partyId == source.partyId &&
                  t.refNo.isNotEmpty &&
                  t.refNo == docNumber(source)))
        t,
  ];
}

/// The document [note] returns goods of, when it can be told: the newest
/// one with that number and party.
Txn? returnSourceOf(Iterable<Txn> txns, {required TxnType noteType, required String refNo, int? partyId}) {
  final type = returnSourceType(noteType);
  if (type == null || refNo.trim().isEmpty) return null;
  Txn? best;
  for (final t in txns) {
    if (t.type != type.name || !isActive(t) || t.partyId != partyId || docNumber(t) != refNo.trim()) continue;
    if (best == null || t.date.isAfter(best.date)) best = t;
  }
  return best;
}

/// How a line is recognised on a source and its returns.
String returnKey(int? itemId, String name) => itemId != null ? '#$itemId' : name.trim().toLowerCase();

/// Quantity per [returnKey] already returned of [source], leaving out the
/// note [except] (the one being edited). In the item's own unit.
Future<Map<String, double>> returnedSoFar(TxnRepo repo, Txn source, {int? except}) async {
  final notes = returnsOf(await repo.byType(returnTypeOf(typeOf(source))), source, await repo.settlements())
      .where((t) => t.id != except);
  final out = <String, double>{};
  for (final l in await repo.linesFor([for (final n in notes) n.id])) {
    out.update(returnKey(l.itemId, l.name), (v) => v + l.stockQty, ifAbsent: () => l.stockQty);
  }
  return out;
}

/// The lines of [source] less what came back already; lines returned in
/// full are left out.
List<LineDraft> linesToReturn(List<LineDraft> source, Map<String, double> returned) {
  final left = {...returned};
  final out = <LineDraft>[];
  for (final l in source) {
    final key = returnKey(l.itemId, l.name);
    final gone = (left[key] ?? 0).clamp(0.0, l.stockQty).toDouble();
    if (gone > 0) left[key] = left[key]! - gone;
    final qty = _round3(l.qty - gone / l.unitFactor);
    if (qty > 0) out.add(l.copy()..qty = qty);
  }
  return out;
}

/// Plain sentences for lines that would return more than was sold (or
/// bought), counting what came back earlier. Empty when all is well.
List<String> returnedTooMuch(List<LineDraft> source, Map<String, double> returned, List<LineDraft> note,
    {required bool purchase}) {
  Map<String, double> sum(List<LineDraft> lines) {
    final m = <String, double>{};
    for (final l in lines) {
      m.update(returnKey(l.itemId, l.name), (v) => v + l.stockQty, ifAbsent: () => l.stockQty);
    }
    return m;
  }

  final sold = sum(source);
  final now = sum(note);
  final names = {for (final l in note) returnKey(l.itemId, l.name): l.name};
  return [
    for (final e in now.entries)
      if (e.value > _round3((sold[e.key] ?? 0) - (returned[e.key] ?? 0)) + 0.0005)
        '${names[e.key]}: ${qtyFmt(sold[e.key] ?? 0)} ${purchase ? 'bought' : 'sold'}, '
            '${qtyFmt(returned[e.key] ?? 0)} returned before, ${qtyFmt(e.value)} on this note',
  ];
}

double _round3(double v) => (v * 1000).roundToDouble() / 1000;
