import 'package:drift/drift.dart';

import '../../data/db.dart';
import '../../data/txn_type.dart';
import 'doc_draft.dart';

/// A price an item went at earlier, for one customer or supplier.
class PastRate {
  const PastRate({required this.rate, required this.includesTax, required this.date, required this.number, this.unitFactor = 1});
  final double rate;
  final bool includesTax;

  /// How many of the item's own unit the price was for.
  final double unitFactor;
  final DateTime date;

  /// The invoice or bill it was on.
  final String number;

  /// This price as [line] writes its prices: in its unit, with or without GST.
  double rateFor(LineDraft line) =>
      convertPrice(rate * line.unitFactor / unitFactor, line.taxRate, from: includesTax, to: line.priceIncludesTax);
}

/// The last [limit] prices of an item on invoices to (or bills from) a
/// party, newest first.
Future<List<PastRate>> lastRates(AppDatabase db,
    {required int itemId, required int partyId, required TxnSide side, int limit = 5}) async {
  final type = side == TxnSide.purchase ? TxnType.purchaseBill : TxnType.saleInvoice;
  final rows = await (db.select(db.txnLines).join([innerJoin(db.txns, db.txns.id.equalsExp(db.txnLines.txnId))])
        ..where(db.txnLines.itemId.equals(itemId) &
            db.txnLines.rate.isBiggerThanValue(0) &
            db.txns.partyId.equals(partyId) &
            db.txns.type.equals(type.name) &
            db.txns.status.equals('active'))
        ..orderBy([OrderingTerm.desc(db.txns.date), OrderingTerm.desc(db.txns.id)])
        ..limit(limit))
      .get();
  return [
    for (final r in rows)
      PastRate(
        rate: r.readTable(db.txnLines).rate,
        unitFactor: r.readTable(db.txnLines).unitFactor,
        includesTax: r.readTable(db.txnLines).priceIncludesTax,
        date: r.readTable(db.txns).date,
        number: '${r.readTable(db.txns).prefix}${r.readTable(db.txns).number}',
      ),
  ];
}
