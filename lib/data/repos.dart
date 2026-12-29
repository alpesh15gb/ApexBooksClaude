import 'package:drift/drift.dart';

import '../core/format.dart';
import 'books.dart';
import 'business.dart';
import 'db.dart';
import 'gst_reports.dart' show unitCostOf;
import 'item_costs.dart';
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
      c = await _keepOldCost(c);
      await (db.update(db.items)..where((i) => i.id.equals(c.id.value)))
          .write(c);
      return c.id.value;
    }
    return db.into(db.items).insert(c);
  }

  /// Before an item's cost changes, writes the old cost on past sales that
  /// don't hold their own yet, so earlier profit stays as it was.
  /// The opening stock of an item bought since keeps it too.
  Future<ItemsCompanion> _keepOldCost(ItemsCompanion c) async {
    final old = await byId(c.id.value);
    if (old == null || old.purchasePrice <= 0) return c;
    final now = old.copyWithCompanion(c);
    if (now.purchasePrice == old.purchasePrice &&
        now.purchasePriceInclTax == old.purchasePriceInclTax &&
        now.taxRate == old.taxRate) {
      return c;
    }
    final registered = (await SettingsRepo(db).business()).isGstRegistered;
    final cost = unitCostOf(old, registered: registered);
    final sales = db.selectOnly(db.txns)
      ..addColumns([db.txns.id])
      ..where(db.txns.type.isIn([TxnType.saleInvoice.name, TxnType.saleReturn.name]));
    await (db.update(db.txnLines)
          ..where((l) => l.itemId.equals(old.id) & l.unitCost.isNull() & l.txnId.isInQuery(sales)))
        .write(TxnLinesCompanion(unitCost: Value(cost)));
    if (old.openingCost != null || old.openingStock <= 0) return c;
    final bills = db.selectOnly(db.txns)
      ..addColumns([db.txns.id])
      ..where(db.txns.type.equals(TxnType.purchaseBill.name));
    final bought = await (db.select(db.txnLines)
          ..where((l) => l.itemId.equals(old.id) & l.txnId.isInQuery(bills))
          ..limit(1))
        .getSingleOrNull();
    return bought == null ? c : c.copyWith(openingCost: Value(cost));
  }

  /// Saves several items at once, each as [save] does.
  Future<void> saveAll(Iterable<ItemsCompanion> items) => db.transaction(() async {
        for (final c in items) {
          await save(c);
        }
      });

  /// Shows or hides an item in lists and pickers.
  Future<void> setActive(int id, bool active) => (db.update(db.items)..where((i) => i.id.equals(id)))
      .write(ItemsCompanion(isActive: Value(active)));

  /// Puts back an item [delete] removed, with its stock adjustments.
  Future<void> undoDelete(Item item, List<StockAdjustment> adjustments) => db.transaction(() async {
        await db.into(db.items).insertOnConflictUpdate(item);
        await db.batch((b) => b.insertAllOnConflictUpdate(db.stockAdjustments, adjustments));
      });

  /// Whether the item is on any document or has stock adjustments.
  Future<bool> hasHistory(int id) async =>
      await (db.select(db.txnLines)
                ..where((l) => l.itemId.equals(id))
                ..limit(1))
              .getSingleOrNull() !=
          null ||
      (await adjustments(id)).isNotEmpty;

  /// Hides an item that is on a document, and removes one that isn't.
  /// Returns true when the row was removed.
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

/// An item whose purchase price differs from what a bill charged for it.
class PriceChange {
  const PriceChange(this.item, this.price);
  final Item item;

  /// The bill's price, with or without GST as the item keeps it.
  final double price;
}

/// The purchase price to keep on [i] so that one unit costs [cost], the
/// reverse of [unitCostOf].
double purchasePriceFor(Item i, double cost, {required bool registered}) {
  final tax = 1 + i.taxRate / 100;
  if (registered) return round2(i.purchasePriceInclTax ? cost * tax : cost);
  return round2(i.purchasePriceInclTax ? cost : cost / tax);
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
    // INV-0012 is kept as "INV-00" and 12, so zeros after the prefix count as it.
    if (prefix != null && restart?.value == prefix) {
      where = where &
          (db.txns.prefix.equals(prefix) |
              (db.txns.prefix.like('$prefix%') &
                  FunctionCallExpression<String>('rtrim', [db.txns.prefix, const Constant('0')])
                      .equals(prefix.replaceFirst(RegExp(r'0+$'), ''))));
    }
    final row = await (db.selectOnly(db.txns)
          ..addColumns([maxExpr])
          ..where(where))
        .getSingle();
    return (row.read(maxExpr) ?? 0) + 1;
  }

  /// Prefix and number for the next document of [type]. When the last one was
  /// written with leading zeros (INV-0012), the next keeps the width: the
  /// zeros go at the end of the prefix.
  Future<(String, int)> nextDocNumber(TxnType type, String prefix) async {
    final n = await nextNumber(type, prefix: prefix);
    if (n <= 1) return (prefix, n);
    final last = await (db.select(db.txns)
          ..where((t) => t.type.equals(type.name) & t.number.equals(n - 1))
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(1))
        .getSingleOrNull();
    if (last == null || !last.prefix.startsWith(prefix)) return (prefix, n);
    final zeros = last.prefix.substring(prefix.length);
    if (zeros.isEmpty || zeros.replaceAll('0', '').isNotEmpty) return (prefix, n);
    final pad = zeros.length + '${n - 1}'.length - '$n'.length;
    return ('$prefix${'0' * (pad < 0 ? 0 : pad)}', n);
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
  /// and how much of it; the rest stays an advance. Null keeps the links the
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
      if (settles == null && before != null && before.txn.partyId != after.txn.partyId) {
        // An opening balance used on it was the other party's.
        await (db.delete(db.settlements)..where((s) => s.sourceId.equals(id) & s.docId.isNull())).go();
      }
      await _fillPurchasePrices(after);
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

  /// Puts what is left of earlier payments or notes, or of the opening
  /// balance (no source), on the invoice or bill [docId].
  Future<void> useAdvance(int docId, List<({int? sourceId, double amount})> parts) => db.transaction(() async {
        await _link([for (final p in parts) _stored(p.sourceId, docId, p.amount)]);
        for (final p in parts) {
          if (p.sourceId != null) await _log(p.sourceId!, 'edited', 'Used ${inr(p.amount)} of the advance');
        }
        await _log(docId, 'edited', 'Settled ${inr(parts.fold(0.0, (a, p) => a + p.amount))} from an advance');
      });

  /// A link as it is stored: always with a source document, so an opening
  /// credit is kept from the document's side.
  ({int sourceId, int? docId, double amount}) _stored(int? sourceId, int? docId, double amount) =>
      sourceId == null ? (sourceId: docId!, docId: null, amount: amount) : (sourceId: sourceId, docId: docId, amount: amount);

  /// Keeps the matches [links] worked out by [settleBooks].
  Future<void> allocate(Iterable<SettledLink> links) => db.transaction(() async {
        await _link([for (final l in links) _stored(l.sourceId, l.docId, l.amount)]);
        for (final id in {for (final l in links) ?(l.sourceId ?? l.docId)}) {
          await _log(id, 'edited', 'Put on the oldest dues');
        }
      });

  /// Takes payments, and the opening balance, off the invoice or bill
  /// [docId]. Each payment keeps the other things it settles, in [sources],
  /// and the rest waits as an advance.
  Future<void> takeOff(int docId, Map<int, List<SettleLink>> sources) => db.transaction(() async {
        final returns = {for (final t in await returnsOf(docId)) t.id};
        for (final MapEntry(key: id, value: others) in sources.entries) {
          await (db.delete(db.settlements)..where((s) => s.sourceId.equals(id))).go();
          await _link([
            for (final l in others) (sourceId: id, docId: l.docId, amount: l.amount),
            // A return still belongs to its invoice.
            if (returns.contains(id)) (sourceId: id, docId: docId, amount: 0),
          ]);
          await _log(id, 'edited', 'Taken off a document and kept as an advance');
        }
        await (db.delete(db.settlements)..where((s) => s.sourceId.equals(docId) & s.docId.isNull())).go();
        await _log(docId, 'edited', 'Payments taken off');
      });

  /// Takes back the set-offs of these bills.
  Future<void> undoSetOff(Iterable<int> billIds) => db.transaction(() async {
        await (db.delete(db.settlements)..where((s) => s.sourceId.isIn(billIds) & s.docId.isNotNull())).go();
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

  /// Purchase price per item on a bill: the rate after the line discount,
  /// with GST only when the shop can't claim it back. An item on several
  /// lines gets the average. Free lines, and lines in another unit whose size
  /// isn't known, are left out.
  Future<List<PriceChange>> _billPrices(TxnWithLines bill) async {
    if (bill.type != TxnType.purchaseBill || !isActive(bill.txn)) return const [];
    final cost = <int, double>{}, qty = <int, double>{};
    final registered = (await SettingsRepo(db).business()).isGstRegistered;
    final claims = registered && bill.txn.partyGstin.trim().isNotEmpty;
    final ids = {for (final l in bill.lines) ?l.itemId};
    final items = await (db.select(db.items)..where((i) => i.id.isIn(ids))).get();
    final byId = {for (final i in items) i.id: i};
    for (final l in bill.lines) {
      final item = byId[l.itemId];
      final value = claims ? l.taxable : l.total;
      if (item == null || l.qty <= 0 || value <= 0) continue;
      if (l.unitFactor == 1 && l.unit.trim().isNotEmpty && l.unit.trim().toLowerCase() != item.unit.trim().toLowerCase()) {
        continue;
      }
      cost[item.id] = (cost[item.id] ?? 0) + value;
      qty[item.id] = (qty[item.id] ?? 0) + l.stockQty;
    }
    return [
      for (final e in cost.entries)
        PriceChange(byId[e.key]!, purchasePriceFor(byId[e.key]!, e.value / qty[e.key]!, registered: registered)),
    ];
  }

  /// An item without a purchase price takes it from its first bill.
  Future<void> _fillPurchasePrices(TxnWithLines bill) async {
    for (final c in await _billPrices(bill)) {
      if (c.item.purchasePrice > 0 || c.price <= 0) continue;
      await ItemRepo(db).save(ItemsCompanion(id: Value(c.item.id), purchasePrice: Value(c.price)));
    }
  }

  /// Items whose purchase price differs from bill [id]. Empty for items
  /// with a later bill, whose price is the newer one.
  Future<List<PriceChange>> purchasePriceChanges(int id) async {
    final bill = await load(id);
    if (bill == null) return const [];
    final out = <PriceChange>[];
    for (final c in await _billPrices(bill)) {
      if (c.price <= 0 || (c.price - c.item.purchasePrice).abs() < 0.0099) continue;
      final later = await (db.selectOnly(db.txnLines)
            ..join([innerJoin(db.txns, db.txns.id.equalsExp(db.txnLines.txnId), useColumns: false)])
            ..addColumns([db.txnLines.id])
            ..where(db.txnLines.itemId.equals(c.item.id) &
                db.txns.type.equals(TxnType.purchaseBill.name) &
                db.txns.status.equals('active') &
                db.txns.date.isBiggerThanValue(bill.txn.date) &
                db.txns.id.isNotValue(id))
            ..limit(1))
          .getSingleOrNull();
      if (later == null) out.add(c);
    }
    return out;
  }

  /// A purchase bill from the same supplier with the same supplier bill
  /// number, ignoring case and spaces, so a bill isn't entered twice.
  Future<Txn?> sameSupplierBill(int partyId, String billNo, {int? except}) async {
    String key(String s) => s.replaceAll(RegExp(r'\s+'), '').toLowerCase();
    final wanted = key(billNo);
    if (wanted.isEmpty) return null;
    final bills = await (db.select(db.txns)
          ..where((t) =>
              t.type.equals(TxnType.purchaseBill.name) &
              t.partyId.equals(partyId) &
              t.status.equals('active') &
              t.refNo.isNotValue(''))
          ..orderBy([(t) => OrderingTerm.desc(t.date)]))
        .get();
    return bills.where((t) => t.id != except && key(t.refNo) == wanted).firstOrNull;
  }

  Future<void> _log(int id, String action, [String detail = '']) => db.into(db.txnHistory).insert(
      TxnHistoryCompanion.insert(txnId: id, at: DateTime.now(), action: action, detail: Value(detail), byUser: Value(user?.call() ?? '')));

  /// What happened to a document, oldest first.
  Future<List<TxnEvent>> history(int id) => (db.select(db.txnHistory)
        ..where((h) => h.txnId.equals(id))
        ..orderBy([(h) => OrderingTerm.asc(h.at), (h) => OrderingTerm.asc(h.id)]))
      .get();

  /// Cancels a document or makes it active again. An estimate or order
  /// converted into it opens with the cancel and closes with the restore,
  /// as in [delete] and [restore]. [reason] is kept in the history.
  Future<void> setStatus(int id, String status, {String reason = ''}) => db.transaction(() async {
        await _setStatus(id, status);
        if (status == 'cancelled') await _setSource(id, from: 'converted', to: 'active');
        if (status == 'active') await _setSource(id, from: 'active', to: 'converted');
        await _log(id, status == 'active' ? 'restored' : status, reason);
      });

  Future<void> _setStatus(int id, String status) =>
      (db.update(db.txns)..where((t) => t.id.equals(id)))
          .write(TxnsCompanion(status: Value(status), updatedAt: Value(DateTime.now())));

  /// Reopens or closes the documents that were converted into [id].
  Future<void> _setSource(int id, {required String from, required String to}) =>
      (db.update(db.txns)..where((x) => x.linkedTxnId.equals(id) & x.status.equals(from)))
          .write(TxnsCompanion(status: Value(to)));

  /// Moves a document to the recycle bin. It stops counting everywhere but
  /// keeps its lines and its number.
  Future<void> delete(int id) => db.transaction(() async {
        final t = await (db.select(db.txns)..where((t) => t.id.equals(id))).getSingleOrNull();
        if (t == null || isDeleted(t)) return;
        await _setStatus(id, '$deletedPrefix${t.status}');
        // An estimate or order converted into this one is open again. It
        // keeps the link, so restoring this document closes it again.
        await _setSource(id, from: 'converted', to: 'active');
        await _log(id, 'deleted');
      });

  /// Takes a document out of the recycle bin, as it was before.
  Future<void> restore(int id) => db.transaction(() async {
        final t = await (db.select(db.txns)..where((t) => t.id.equals(id))).getSingleOrNull();
        if (t == null || !isDeleted(t)) return;
        final status = t.status.substring(deletedPrefix.length);
        await _setStatus(id, status);
        // One that was cancelled when deleted left its source open.
        if (status != 'cancelled') await _setSource(id, from: 'active', to: 'converted');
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
      'SUM(CASE WHEN t.type IN ($inTypes) THEN l.qty * l.unit_factor '
      'WHEN t.type IN ($outTypes) THEN -l.qty * l.unit_factor ELSE 0 END) AS qty '
      'FROM txn_lines l JOIN txns t ON t.id = l.txn_id '
      "WHERE t.status = 'active' AND l.item_id IS NOT NULL "
      'GROUP BY l.item_id',
      readsFrom: {db.txnLines, db.txns},
    ).get();
    return {
      for (final r in rows) r.read<int>('item_id'): r.read<double?>('qty') ?? 0,
    };
  }

  /// Every line that moves stock, for [ItemCosts]: only the columns it
  /// needs, so the home page doesn't load years of lines.
  Future<List<CostMove>> costMoves({required bool registered}) async {
    final types = TxnType.values.where((t) => t.stockSign != 0).map((t) => "'${t.name}'").join(',');
    final rows = await db.customSelect(
      'SELECT l.id AS line_id, l.item_id AS item_id, t.id AS txn_id, t.type AS type, t.date AS date, '
      'l.qty * l.unit_factor AS qty, l.unit_factor AS factor, l.unit AS unit, i.unit AS item_unit, '
      'l.taxable AS taxable, l.total AS total, t.party_gstin AS gstin, l.unit_cost AS unit_cost '
      'FROM txn_lines l JOIN txns t ON t.id = l.txn_id JOIN items i ON i.id = l.item_id '
      "WHERE t.status = 'active' AND i.item_type = 'product' AND t.type IN ($types) "
      // Items never bought on a bill need no history.
      "AND l.item_id IN (SELECT b.item_id FROM txn_lines b JOIN txns p ON p.id = b.txn_id "
      "WHERE p.type = '${TxnType.purchaseBill.name}' AND p.status = 'active')",
      readsFrom: {db.txnLines, db.txns, db.items},
    ).get();
    return [
      for (final r in rows)
        CostMove(
          lineId: r.read<int>('line_id'),
          itemId: r.read<int>('item_id'),
          txnId: r.read<int>('txn_id'),
          type: TxnType.parse(r.read<String>('type')),
          date: r.read<DateTime>('date'),
          qty: r.read<double>('qty'),
          value: knowsUnitSize(r.read<double>('factor'), r.read<String>('unit'), r.read<String>('item_unit'))
              ? (registered && r.read<String>('gstin').trim().isNotEmpty
                  ? r.read<double>('taxable')
                  : r.read<double>('total'))
              : null,
          storedCost: r.read<double?>('unit_cost'),
        ),
    ];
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
