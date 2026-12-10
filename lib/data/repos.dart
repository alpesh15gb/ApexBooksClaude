import 'package:drift/drift.dart';

import 'db.dart';
import 'txn_type.dart';

class PartyRepo {
  PartyRepo(this.db);
  final AppDatabase db;

  Future<List<Party>> all({bool includeInactive = false}) {
    final q = db.select(db.parties)
      ..orderBy([(p) => OrderingTerm.asc(p.name.lower())]);
    if (!includeInactive) q.where((p) => p.isActive.equals(true));
    return q.get();
  }

  Future<Party?> byId(int id) =>
      (db.select(db.parties)..where((p) => p.id.equals(id))).getSingleOrNull();

  Future<int> save(PartiesCompanion c) async {
    if (c.id.present) {
      await (db.update(db.parties)..where((p) => p.id.equals(c.id.value)))
          .write(c);
      return c.id.value;
    }
    return db.into(db.parties).insert(c);
  }

  /// Deletes a party when it has no transactions; otherwise marks it inactive.
  /// Returns true when the row was removed.
  Future<bool> delete(int id) async {
    final used = await (db.select(db.txns)
          ..where((t) => t.partyId.equals(id))
          ..limit(1))
        .getSingleOrNull();
    if (used != null) {
      await (db.update(db.parties)..where((p) => p.id.equals(id)))
          .write(const PartiesCompanion(isActive: Value(false)));
      return false;
    }
    await (db.delete(db.parties)..where((p) => p.id.equals(id))).go();
    return true;
  }
}

class ItemRepo {
  ItemRepo(this.db);
  final AppDatabase db;

  Future<List<Item>> all({bool includeInactive = false}) {
    final q = db.select(db.items)
      ..orderBy([(i) => OrderingTerm.asc(i.name.lower())]);
    if (!includeInactive) q.where((i) => i.isActive.equals(true));
    return q.get();
  }

  Future<Item?> byId(int id) =>
      (db.select(db.items)..where((i) => i.id.equals(id))).getSingleOrNull();

  Future<int> save(ItemsCompanion c) async {
    if (c.id.present) {
      await (db.update(db.items)..where((i) => i.id.equals(c.id.value)))
          .write(c);
      return c.id.value;
    }
    return db.into(db.items).insert(c);
  }

  Future<bool> delete(int id) async {
    final used = await (db.select(db.txnLines)
          ..where((l) => l.itemId.equals(id))
          ..limit(1))
        .getSingleOrNull();
    if (used != null) {
      await (db.update(db.items)..where((i) => i.id.equals(id)))
          .write(const ItemsCompanion(isActive: Value(false)));
      return false;
    }
    await (db.delete(db.items)..where((i) => i.id.equals(id))).go();
    return true;
  }

  Future<void> adjustStock(int itemId, double qty, DateTime date, String note) =>
      db.into(db.stockAdjustments).insert(StockAdjustmentsCompanion.insert(
          itemId: itemId, date: date, qty: qty, note: Value(note)));

  Future<List<StockAdjustment>> adjustments(int itemId) =>
      (db.select(db.stockAdjustments)
            ..where((a) => a.itemId.equals(itemId))
            ..orderBy([(a) => OrderingTerm.desc(a.date)]))
          .get();

  Future<void> deleteAdjustment(int id) =>
      (db.delete(db.stockAdjustments)..where((a) => a.id.equals(id))).go();

  Future<List<String>> categories() async {
    final rows = await (db.selectOnly(db.items, distinct: true)
          ..addColumns([db.items.category])
          ..where(db.items.category.isNotValue('')))
        .get();
    return rows.map((r) => r.read(db.items.category)!).toList()..sort();
  }
}

class AccountRepo {
  AccountRepo(this.db);
  final AppDatabase db;

  Future<List<Account>> all() => (db.select(db.accounts)
        ..where((a) => a.isActive.equals(true))
        ..orderBy([
          (a) => OrderingTerm.asc(a.kind),
          (a) => OrderingTerm.asc(a.id),
        ]))
      .get();

  Future<int> save(AccountsCompanion c) async {
    if (c.id.present) {
      await (db.update(db.accounts)..where((a) => a.id.equals(c.id.value)))
          .write(c);
      return c.id.value;
    }
    return db.into(db.accounts).insert(c);
  }

  Future<void> deactivate(int id) =>
      (db.update(db.accounts)..where((a) => a.id.equals(id)))
          .write(const AccountsCompanion(isActive: Value(false)));
}

/// A document with its lines.
class TxnWithLines {
  TxnWithLines(this.txn, this.lines);
  final Txn txn;
  final List<TxnLine> lines;

  TxnType get type => TxnType.parse(txn.type);
}

class TxnRepo {
  TxnRepo(this.db);
  final AppDatabase db;

  Future<List<Txn>> all() => (db.select(db.txns)
        ..orderBy([
          (t) => OrderingTerm.desc(t.date),
          (t) => OrderingTerm.desc(t.id),
        ]))
      .get();

  Future<List<Txn>> byType(TxnType type) => (db.select(db.txns)
        ..where((t) => t.type.equals(type.name))
        ..orderBy([
          (t) => OrderingTerm.desc(t.date),
          (t) => OrderingTerm.desc(t.id),
        ]))
      .get();

  Future<TxnWithLines?> load(int id) async {
    final t = await (db.select(db.txns)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (t == null) return null;
    final lines = await (db.select(db.txnLines)
          ..where((l) => l.txnId.equals(id))
          ..orderBy([(l) => OrderingTerm.asc(l.sortOrder)]))
        .get();
    return TxnWithLines(t, lines);
  }

  Future<List<TxnLine>> linesFor(Iterable<int> txnIds) {
    final ids = txnIds.toList();
    if (ids.isEmpty) return Future.value(const []);
    return (db.select(db.txnLines)..where((l) => l.txnId.isIn(ids))).get();
  }

  Future<List<TxnLine>> allLines() => db.select(db.txnLines).get();

  /// Next serial number for a document type.
  Future<int> nextNumber(TxnType type) async {
    final maxExpr = db.txns.number.max();
    final row = await (db.selectOnly(db.txns)
          ..addColumns([maxExpr])
          ..where(db.txns.type.equals(type.name)))
        .getSingle();
    return (row.read(maxExpr) ?? 0) + 1;
  }

  Future<bool> numberTaken(TxnType type, String prefix, int number,
      {int? exceptId}) async {
    final q = db.select(db.txns)
      ..where((t) =>
          t.type.equals(type.name) &
          t.prefix.equals(prefix) &
          t.number.equals(number));
    if (exceptId != null) q.where((t) => t.id.isNotValue(exceptId));
    return (await q.get()).isNotEmpty;
  }

  /// Inserts or updates a document and replaces its lines atomically.
  /// When [convertedFromId] is given, that document is marked converted.
  Future<int> save(TxnsCompanion txn, List<TxnLinesCompanion> lines,
      {int? convertedFromId}) {
    return db.transaction(() async {
      int id;
      if (txn.id.present) {
        id = txn.id.value;
        await (db.update(db.txns)..where((t) => t.id.equals(id)))
            .write(txn.copyWith(updatedAt: Value(DateTime.now())));
        await (db.delete(db.txnLines)..where((l) => l.txnId.equals(id))).go();
      } else {
        id = await db.into(db.txns).insert(txn);
      }
      var order = 0;
      for (final l in lines) {
        await db.into(db.txnLines).insert(
            l.copyWith(txnId: Value(id), sortOrder: Value(order++), id: const Value.absent()));
      }
      if (convertedFromId != null) {
        await (db.update(db.txns)..where((t) => t.id.equals(convertedFromId)))
            .write(TxnsCompanion(
                status: const Value('converted'), linkedTxnId: Value(id)));
      }
      return id;
    });
  }

  Future<void> setStatus(int id, String status) =>
      (db.update(db.txns)..where((t) => t.id.equals(id)))
          .write(TxnsCompanion(status: Value(status), updatedAt: Value(DateTime.now())));

  Future<void> delete(int id) => db.transaction(() async {
        await (db.delete(db.txnLines)..where((l) => l.txnId.equals(id))).go();
        // Un-link any document that was converted into this one.
        await (db.update(db.txns)..where((t) => t.linkedTxnId.equals(id)))
            .write(const TxnsCompanion(
                status: Value('active'), linkedTxnId: Value(null)));
        await (db.delete(db.txns)..where((t) => t.id.equals(id))).go();
      });

  /// Signed stock movement per item from documents (excludes opening stock
  /// and manual adjustments).
  Future<Map<int, double>> stockMovements() async {
    final inTypes = TxnType.values.where((t) => t.stockSign > 0).map((t) => "'${t.name}'").join(',');
    final outTypes = TxnType.values.where((t) => t.stockSign < 0).map((t) => "'${t.name}'").join(',');
    final rows = await db.customSelect(
      'SELECT l.item_id AS item_id, '
      'SUM(CASE WHEN t.type IN ($inTypes) THEN l.qty '
      'WHEN t.type IN ($outTypes) THEN -l.qty ELSE 0 END) AS qty '
      'FROM txn_lines l JOIN txns t ON t.id = l.txn_id '
      "WHERE t.status = 'active' AND l.item_id IS NOT NULL "
      'GROUP BY l.item_id',
      readsFrom: {db.txnLines, db.txns},
    ).get();
    return {
      for (final r in rows) r.read<int>('item_id'): r.read<double?>('qty') ?? 0,
    };
  }

  Future<Map<int, double>> adjustmentTotals() async {
    final sum = db.stockAdjustments.qty.sum();
    final rows = await (db.selectOnly(db.stockAdjustments)
          ..addColumns([db.stockAdjustments.itemId, sum])
          ..groupBy([db.stockAdjustments.itemId]))
        .get();
    return {
      for (final r in rows)
        r.read(db.stockAdjustments.itemId)!: r.read(sum) ?? 0,
    };
  }
}
