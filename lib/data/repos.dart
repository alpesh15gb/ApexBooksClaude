import 'package:drift/drift.dart';

import '../core/format.dart';
import 'books.dart';
import 'business.dart';
import 'db.dart';
import 'gst_reports.dart' show unitCostOf;
import 'txn_type.dart';

/// Removing a party or account is refused while it has a balance: hiding it
/// would hide the money too.
class HasBalance implements Exception {
  const HasBalance(this.balance);
  final double balance;
}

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
  /// Returns true when the row was removed. Throws [HasBalance] while money is
  /// owed either way.
  Future<bool> delete(int id) async {
    final party = await byId(id);
    if (party == null) return true;
    final txns = await (db.select(db.txns)..where((t) => t.partyId.equals(id))).get();
    final balance = partyBalances([party], txns)[id] ?? 0;
    if (balance.abs() > 0.009) throw HasBalance(balance);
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

  /// Puts a hidden party back in the lists.
  Future<void> unhide(int id) => (db.update(db.parties)..where((p) => p.id.equals(id)))
      .write(const PartiesCompanion(isActive: Value(true)));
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
      await _keepOldCost(c);
      await (db.update(db.items)..where((i) => i.id.equals(c.id.value)))
          .write(c);
      return c.id.value;
    }
    return db.into(db.items).insert(c);
  }

  /// Before an item's cost changes, writes the old cost on past sales that
  /// don't hold their own yet, so earlier profit stays as it was.
  Future<void> _keepOldCost(ItemsCompanion c) async {
    final old = await byId(c.id.value);
    if (old == null || old.purchasePrice <= 0) return;
    final now = old.copyWithCompanion(c);
    if (now.purchasePrice == old.purchasePrice &&
        now.purchasePriceInclTax == old.purchasePriceInclTax &&
        now.taxRate == old.taxRate) {
      return;
    }
    final registered = (await SettingsRepo(db).business()).isGstRegistered;
    final sales = db.selectOnly(db.txns)
      ..addColumns([db.txns.id])
      ..where(db.txns.type.isIn([TxnType.saleInvoice.name, TxnType.saleReturn.name]));
    await (db.update(db.txnLines)
          ..where((l) => l.itemId.equals(old.id) & l.unitCost.isNull() & l.txnId.isInQuery(sales)))
        .write(TxnLinesCompanion(unitCost: Value(unitCostOf(old, registered: registered))));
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

  Future<List<Account>> all({bool includeInactive = false}) {
    final q = db.select(db.accounts)
      ..orderBy([
        (a) => OrderingTerm.asc(a.kind),
        (a) => OrderingTerm.asc(a.id),
      ]);
    if (!includeInactive) q.where((a) => a.isActive.equals(true));
    return q.get();
  }

  Future<int> save(AccountsCompanion c) async {
    if (c.id.present) {
      await (db.update(db.accounts)..where((a) => a.id.equals(c.id.value)))
          .write(c);
      return c.id.value;
    }
    return db.into(db.accounts).insert(c);
  }

  /// Takes an account out of the lists. Throws [HasBalance] while there is
  /// money in it.
  Future<void> deactivate(int id) async {
    final all = await (db.select(db.accounts)..where((a) => a.id.equals(id))).get();
    final txns = await (db.select(db.txns)..where((t) => t.accountId.equals(id) | t.toAccountId.equals(id))).get();
    final balance = accountBalances(all, txns)[id] ?? 0;
    if (balance.abs() > 0.009) throw HasBalance(balance);
    await (db.update(db.accounts)..where((a) => a.id.equals(id)))
        .write(const AccountsCompanion(isActive: Value(false)));
  }

  /// Puts a removed account back in the lists.
  Future<void> unhide(int id) => (db.update(db.accounts)..where((a) => a.id.equals(id)))
      .write(const AccountsCompanion(isActive: Value(true)));
}

/// A document with its lines.
class TxnWithLines {
  TxnWithLines(this.txn, this.lines);
  final Txn txn;
  final List<TxnLine> lines;

  TxnType get type => TxnType.parse(txn.type);
}

/// Which document a payment or note settles, and how much of it. A null
/// [docId] is the party's opening balance. An amount of 0 only records which
/// invoice or bill a return belongs to.
typedef SettleLink = ({int? docId, double amount});

class TxnRepo {
  TxnRepo(this.db, {this.user});
  final AppDatabase db;

  /// The signed-in account, written in the history of each document.
  final String Function()? user;

  static const _bin = '$deletedPrefix%';

  /// Every document except those in the recycle bin, newest first.
  Future<List<Txn>> all() => (db.select(db.txns)
        ..where((t) => t.status.like(_bin).not())
        ..orderBy([
          (t) => OrderingTerm.desc(t.date),
          (t) => OrderingTerm.desc(t.id),
        ]))
      .get();

  /// Documents in the recycle bin, last deleted first.
  Future<List<Txn>> deleted() => (db.select(db.txns)
        ..where((t) => t.status.like(_bin))
        ..orderBy([
          (t) => OrderingTerm.desc(t.updatedAt),
          (t) => OrderingTerm.desc(t.id),
        ]))
      .get();

  Future<List<Txn>> byType(TxnType type) => (db.select(db.txns)
        ..where((t) => t.type.equals(type.name) & t.status.like(_bin).not())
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

  /// Lines of every document except those in the recycle bin.
  Future<List<TxnLine>> allLines() {
    final binned = db.selectOnly(db.txns)
      ..addColumns([db.txns.id])
      ..where(db.txns.status.like(_bin));
    return (db.select(db.txnLines)..where((l) => l.txnId.isNotInQuery(binned))).get();
  }

  /// Lines of documents dated [from] or later, not in the recycle bin.
  Future<List<TxnLine>> linesSince(DateTime from) => _linesOf((t) =>
      t.date.isBiggerOrEqualValue(from) & t.status.like(_bin).not());

  /// Lines of these documents.
  Future<List<TxnLine>> linesOfAll(Iterable<int> txnIds) => _linesOf((t) => t.id.isIn(txnIds));

  Future<List<TxnLine>> _linesOf(Expression<bool> Function($TxnsTable t) where) {
    final ids = db.selectOnly(db.txns)
      ..addColumns([db.txns.id])
      ..where(where(db.txns));
    return (db.select(db.txnLines)..where((l) => l.txnId.isInQuery(ids))).get();
  }

  /// Next serial number for a document type. Documents in the recycle bin
  /// keep their number, so it is never given to another one.
  ///
  /// Numbers run on when the prefix changes, unless the user chose to start
  /// again at 1 for [prefix] (see [restartNumbering]).
  Future<int> nextNumber(TxnType type, {String? prefix}) async {
    final maxExpr = db.txns.number.max();
    final restart = prefix == null
        ? null
        : await (db.select(db.appSettings)..where((s) => s.key.equals(restartKey(type)))).getSingleOrNull();
    var where = db.txns.type.equals(type.name);
    if (prefix != null && restart?.value == prefix) where = where & db.txns.prefix.equals(prefix);
    final row = await (db.selectOnly(db.txns)
          ..addColumns([maxExpr])
          ..where(where))
        .getSingle();
    return (row.read(maxExpr) ?? 0) + 1;
  }

  static String restartKey(TxnType type) => 'numbering.restart.${type.name}';

  /// Numbers documents of [type] from 1 within [prefix], for a new
  /// financial year.
  Future<void> restartNumbering(TxnType type, String prefix) =>
      SettingsRepo(db).set(restartKey(type), prefix);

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
  ///
  /// [settles] says which invoices or bills this payment or note settles
  /// first; what it leaves goes to the oldest dues. Null keeps the links the
  /// document already has, an empty list removes them.
  Future<int> save(TxnsCompanion txn, List<TxnLinesCompanion> lines,
      {int? convertedFromId, List<SettleLink>? settles}) {
    return db.transaction(() async {
      final before = txn.id.present ? await load(txn.id.value) : null;
      int id;
      if (txn.id.present) {
        id = txn.id.value;
        await (db.update(db.txns)..where((t) => t.id.equals(id)))
            .write(txn.copyWith(updatedAt: Value(DateTime.now())));
        await (db.delete(db.txnLines)..where((l) => l.txnId.equals(id))).go();
      } else {
        id = await db.into(db.txns).insert(txn);
      }
      final costs = await _unitCosts(txn, lines, before);
      var order = 0;
      for (final l in lines) {
        await db.into(db.txnLines).insert(l.copyWith(
            txnId: Value(id),
            sortOrder: Value(order++),
            id: const Value.absent(),
            unitCost: l.itemId.present ? Value(costs[l.itemId.value]) : const Value.absent()));
      }
      if (settles != null) {
        await (db.delete(db.settlements)..where((s) => s.sourceId.equals(id))).go();
        await _link([for (final s in settles) (sourceId: id, docId: s.docId, amount: s.amount)]);
      }
      final after = (await load(id))!;
      if (before == null) {
        await _log(id, 'created', inr(after.txn.total));
      } else {
        final what = describeChanges(before, after);
        if (what.isNotEmpty) await _log(id, 'edited', what);
      }
      if (convertedFromId != null) {
        await (db.update(db.txns)..where((t) => t.id.equals(convertedFromId)))
            .write(TxnsCompanion(
                status: const Value('converted'), linkedTxnId: Value(id)));
        await _log(convertedFromId, 'converted', '${after.type.shortLabel} ${docNumber(after.txn)}');
      }
      return id;
    });
  }

  Future<void> _link(List<({int sourceId, int? docId, double amount})> links) => db.batch((b) => b.insertAll(
      db.settlements,
      [
        for (final l in links)
          SettlementsCompanion.insert(sourceId: l.sourceId, docId: Value(l.docId), amount: Value(round2(l.amount))),
      ]));

  /// Every link between a payment or note and what it settles.
  Future<List<Settlement>> settlements() =>
      (db.select(db.settlements)..orderBy([(s) => OrderingTerm.asc(s.id)])).get();

  /// Credit or debit notes made from the invoice or bill [sourceId], oldest
  /// first. Cancelled ones and those in the recycle bin are left out.
  Future<List<Txn>> returnsOf(int sourceId) {
    final notes = db.selectOnly(db.settlements)
      ..addColumns([db.settlements.sourceId])
      ..where(db.settlements.docId.equals(sourceId));
    return (db.select(db.txns)
          ..where((t) =>
              t.id.isInQuery(notes) &
              t.type.isIn([TxnType.saleReturn.name, TxnType.purchaseReturn.name]) &
              t.status.equals('active'))
          ..orderBy([(t) => OrderingTerm.asc(t.date), (t) => OrderingTerm.asc(t.id)]))
        .get();
  }

  /// Sets bills off against invoices of the same party (see [planSetOff]).
  Future<void> setOff(List<({int billId, int invoiceId, double amount})> pairs) => db.transaction(() async {
        await _link([for (final p in pairs) (sourceId: p.billId, docId: p.invoiceId, amount: p.amount)]);
        for (final id in {for (final p in pairs) ...[p.billId, p.invoiceId]}) {
          final v = pairs.where((p) => p.billId == id || p.invoiceId == id).fold(0.0, (a, p) => a + p.amount);
          await _log(id, 'edited', 'Set off ${inr(v)}');
        }
      });

  /// Takes back the set-offs of these bills.
  Future<void> undoSetOff(Iterable<int> billIds) => db.transaction(() async {
        await (db.delete(db.settlements)..where((s) => s.sourceId.isIn(billIds))).go();
        for (final id in billIds) {
          await _log(id, 'edited', 'Set-off removed');
        }
      });

  /// Cost per unit to keep on each line of a sale or sale return: what was
  /// kept before for the same item, else its purchase price today.
  Future<Map<int?, double?>> _unitCosts(TxnsCompanion txn, List<TxnLinesCompanion> lines, TxnWithLines? before) async {
    final type = txn.type.present ? txn.type.value : before?.txn.type;
    if (type != TxnType.saleInvoice.name && type != TxnType.saleReturn.name) return const {};
    final ids = {for (final l in lines) if (l.itemId.present && l.itemId.value != null) l.itemId.value!};
    if (ids.isEmpty) return const {};
    final items = await (db.select(db.items)..where((i) => i.id.isIn(ids))).get();
    final registered = (await SettingsRepo(db).business()).isGstRegistered;
    final kept = {
      for (final l in before?.lines ?? const <TxnLine>[])
        if (l.itemId != null && l.unitCost != null) l.itemId: l.unitCost,
    };
    return {
      for (final i in items)
        // No price yet stays open, so filling it in later still counts.
        i.id: kept[i.id] ?? (i.purchasePrice > 0 ? unitCostOf(i, registered: registered) : null),
    };
  }

  Future<void> _log(int id, String action, [String detail = '']) => db.into(db.txnHistory).insert(
      TxnHistoryCompanion.insert(txnId: id, at: DateTime.now(), action: action, detail: Value(detail), byUser: Value(user?.call() ?? '')));

  /// What happened to a document, oldest first.
  Future<List<TxnEvent>> history(int id) => (db.select(db.txnHistory)
        ..where((h) => h.txnId.equals(id))
        ..orderBy([(h) => OrderingTerm.asc(h.at), (h) => OrderingTerm.asc(h.id)]))
      .get();

  Future<void> setStatus(int id, String status) => db.transaction(() async {
        await _setStatus(id, status);
        await _log(id, status == 'active' ? 'restored' : status);
      });

  Future<void> _setStatus(int id, String status) =>
      (db.update(db.txns)..where((t) => t.id.equals(id)))
          .write(TxnsCompanion(status: Value(status), updatedAt: Value(DateTime.now())));

  /// Moves a document to the recycle bin. It stops counting everywhere but
  /// keeps its lines and its number.
  Future<void> delete(int id) => db.transaction(() async {
        final t = await (db.select(db.txns)..where((t) => t.id.equals(id))).getSingleOrNull();
        if (t == null || isDeleted(t)) return;
        await _setStatus(id, '$deletedPrefix${t.status}');
        // An estimate or order converted into this one is open again. It
        // keeps the link, so restoring this document closes it again.
        await (db.update(db.txns)..where((x) => x.linkedTxnId.equals(id) & x.status.equals('converted')))
            .write(const TxnsCompanion(status: Value('active')));
        await _log(id, 'deleted');
      });

  /// Takes a document out of the recycle bin, as it was before.
  Future<void> restore(int id) => db.transaction(() async {
        final t = await (db.select(db.txns)..where((t) => t.id.equals(id))).getSingleOrNull();
        if (t == null || !isDeleted(t)) return;
        await _setStatus(id, t.status.substring(deletedPrefix.length));
        await (db.update(db.txns)..where((x) => x.linkedTxnId.equals(id) & x.status.equals('active')))
            .write(const TxnsCompanion(status: Value('converted')));
        await _log(id, 'restored');
      });

  /// Removes a document for good. There is no way back from this.
  Future<void> deleteForever(int id) => db.transaction(() async {
        await (db.delete(db.txnHistory)..where((h) => h.txnId.equals(id))).go();
        await (db.delete(db.txnLines)..where((l) => l.txnId.equals(id))).go();
        await (db.delete(db.settlements)..where((s) => s.sourceId.equals(id) | s.docId.equals(id))).go();
        await (db.update(db.txns)..where((t) => t.linkedTxnId.equals(id) & t.status.equals('converted')))
            .write(const TxnsCompanion(status: Value('active')));
        await (db.update(db.txns)..where((t) => t.linkedTxnId.equals(id)))
            .write(const TxnsCompanion(linkedTxnId: Value(null)));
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

/// The differences between two versions of a document, in words, for its
/// history: "Total ₹5,430.00 to ₹20,711.00. Added Rice 5 kg."
String describeChanges(TxnWithLines before, TxnWithLines after) {
  final a = before.txn, b = after.txn;
  final out = <String>[
    if (docNumber(a) != docNumber(b)) 'Number ${docNumber(a)} to ${docNumber(b)}',
    if (dateOnly(a.date) != dateOnly(b.date)) 'Date ${dateFmt(a.date)} to ${dateFmt(b.date)}',
    if (a.partyName != b.partyName)
      '${before.type.partyRole} ${a.partyName.isEmpty ? 'none' : a.partyName} to ${b.partyName.isEmpty ? 'none' : b.partyName}',
    if ((a.total - b.total).abs() > 0.009) 'Total ${inr(a.total)} to ${inr(b.total)}',
    if ((a.paid - b.paid).abs() > 0.009) '${before.type.paidLabel} ${inr(a.paid)} to ${inr(b.paid)}',
  ];
  final old = [...before.lines];
  final added = <String>[], changed = <String>[];
  for (final l in after.lines) {
    final i = old.indexWhere((x) => x.name == l.name);
    if (i < 0) {
      added.add(l.name);
      continue;
    }
    final x = old.removeAt(i);
    if (x.qty != l.qty) {
      changed.add('${l.name} quantity ${qtyFmt(x.qty)} to ${qtyFmt(l.qty)}');
    } else if (x.rate != l.rate) {
      changed.add('${l.name} rate ${inr(x.rate)} to ${inr(l.rate)}');
    } else if (x.taxRate != l.taxRate || x.discountPercent != l.discountPercent) {
      changed.add('${l.name} tax or discount');
    }
  }
  if (added.isNotEmpty) out.add('Added ${added.join(', ')}');
  if (old.isNotEmpty) out.add('Removed ${old.map((l) => l.name).join(', ')}');
  out.addAll(changed);
  return out.join('. ');
}
