import 'dart:io';

import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/items/item_logic.dart';
import 'package:apexbooks/features/purchases/bill_attachments.dart';
import 'package:apexbooks/features/purchases/purchase_logic.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

AppDatabase memoryDb() => AppDatabase(NativeDatabase.memory());

Future<int> addTxn(
  AppDatabase db,
  TxnType type,
  DateTime date,
  double total, {
  int? partyId,
  String partyName = '',
  String category = '',
  double paid = 0,
  DateTime? dueDate,
  String status = 'active',
  String refNo = '',
}) =>
    TxnRepo(db).save(
      TxnsCompanion.insert(
        type: type.name,
        prefix: Value(type.defaultPrefix),
        number: const Value(1),
        date: date,
        dueDate: Value(dueDate),
        partyId: Value(partyId),
        partyName: Value(partyName),
        category: Value(category),
        total: Value(total),
        paid: Value(paid),
        status: Value(status),
        refNo: Value(refNo),
      ),
      const [],
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('purchase hub logic', () {
    late AppDatabase db;
    late List<Txn> txns;
    late int supplier;
    final now = DateTime(2026, 12, 10);

    setUp(() async {
      db = memoryDb();
      supplier = await PartyRepo(db).save(PartiesCompanion.insert(name: 'Gupta Wholesale', partyType: const Value('supplier')));
      await addTxn(db, TxnType.purchaseBill, DateTime(2026, 12, 2), 11800,
          partyId: supplier, partyName: 'Gupta Wholesale', refNo: 'GW/441');
      await addTxn(db, TxnType.purchaseBill, DateTime(2026, 11, 20), 5000,
          partyId: supplier, partyName: 'Gupta Wholesale', paid: 5000);
      await addTxn(db, TxnType.purchaseBill, DateTime(2026, 11, 1), 2000,
          partyId: supplier, partyName: 'Gupta Wholesale', dueDate: DateTime(2026, 11, 15));
      await addTxn(db, TxnType.paymentOut, DateTime(2026, 12, 5), 1000, partyId: supplier, partyName: 'Gupta Wholesale');
      await addTxn(db, TxnType.expense, DateTime(2026, 12, 1), 25000, category: 'Rent');
      await addTxn(db, TxnType.expense, DateTime(2026, 12, 6), 1200, category: 'Electricity');
      await addTxn(db, TxnType.expense, DateTime(2026, 12, 9), 800, category: 'Electricity');
      await addTxn(db, TxnType.expense, DateTime(2026, 11, 3), 22000, category: 'Rent');
      await addTxn(db, TxnType.expense, DateTime(2026, 12, 8), 999, category: 'Rent', status: 'cancelled');
      txns = await TxnRepo(db).all();
    });

    tearDown(() => db.close());

    test('month totals skip cancelled entries and compare months', () {
      expect(monthTotal(txns, TxnType.expense, DateTime(2026, 12)), 27000);
      expect(monthTotal(txns, TxnType.expense, DateTime(2026, 11)), 22000);
      expect(percentChange(27000, 22000)!.toStringAsFixed(1), '22.7');
      expect(percentChange(5, 0), isNull);
      final series = monthlyTotals(txns, TxnType.purchaseBill, end: now, count: 3);
      expect(series.map((e) => e.value).toList(), [0, 7000, 11800]);
      expect(series.first.key, DateTime(2026, 10));
    });

    test('expenses by category, biggest first, with an Other slice', () {
      final cats = expenseByCategory(txns, DateTime(2026, 12));
      expect(cats.map((e) => e.key).toList(), ['Rent', 'Electricity']);
      expect(cats.last.value, 2000);
      final many = [for (var i = 6; i > 0; i--) MapEntry('C$i', i * 10.0)];
      final top = topSlices(many, max: 4);
      expect(top.length, 4);
      expect(top.last, isA<MapEntry<String, double>>().having((e) => e.key, 'key', 'Other'));
      expect(top.last.value, 60);
    });

    test('bill status filters and amount to pay follow FIFO dues', () {
      final parties = <Party>[];
      final dues = documentDues(parties, txns);
      // Payment of 1000 settles the oldest open bill (2000) first.
      expect(billsToPay(txns, dues), 12800);
      final bills = txns.where((t) => t.type == TxnType.purchaseBill.name).toList();
      final paid = bills.where((t) => matchesFilter(t, PurchaseFilter.paid, dues[t.id] ?? 0, today: now));
      final overdue = bills.where((t) => matchesFilter(t, PurchaseFilter.overdue, dues[t.id] ?? 0, today: now));
      final unpaid = bills.where((t) => matchesFilter(t, PurchaseFilter.unpaid, dues[t.id] ?? 0, today: now));
      expect(paid.length, 1);
      expect(overdue.single.total, 2000);
      expect(unpaid.length, 2, reason: 'unpaid includes overdue bills');
    });

    test('search finds supplier bill numbers, categories and amounts', () {
      expect(txns.where((t) => matchesQuery(t, 'gw/441')).length, 1);
      expect(txns.where((t) => matchesQuery(t, 'electric')).length, 2);
      expect(txns.where((t) => matchesQuery(t, '11800')).length, 1);
      expect(txns.where((t) => matchesQuery(t, '  ')).length, txns.length);
    });

    test('recent categories come first, defaults fill the rest', () {
      final r = recentCategories(txns, TxnType.expense, defaultExpenseCategories, limit: 4);
      expect(r.take(2).toList(), ['Electricity', 'Rent']);
      expect(r.length, 4);
    });

    test('lists group by day with friendly labels', () {
      final g = groupByDay(txns.where((t) => t.type == TxnType.expense.name).toList());
      expect(g.first.$1, DateTime(2026, 12, 9));
      expect(dayLabel(DateTime(2026, 12, 10, 15), today: now), 'Today');
      expect(dayLabel(DateTime(2026, 12, 9), today: now), 'Yesterday');
      expect(dayLabel(DateTime(2026, 12, 1), today: now), '01 Dec 2026');
    });
  });

  test('expense GST split keeps the total', () {
    final intra = expenseTaxSplit(1180, 18);
    expect(intra.taxable, 1000);
    expect(intra.cgst + intra.sgst, 180);
    expect(intra.igst, 0);
    final inter = expenseTaxSplit(1050, 5, interState: true);
    expect(inter.taxable, 1000);
    expect(inter.igst, 50);
    final odd = expenseTaxSplit(999.99, 18);
    expect((odd.taxable + odd.cgst + odd.sgst).toStringAsFixed(2), '999.99');
    expect(expenseTaxSplit(500, 0).taxable, 500);
  });

  group('item logic', () {
    test('stock state, margin and value', () async {
      final db = memoryDb();
      final repo = ItemRepo(db);
      final id = await repo.save(ItemsCompanion.insert(
        name: 'Basmati rice 5 kg',
        salePrice: const Value(590),
        salePriceInclTax: const Value(true),
        purchasePrice: const Value(400),
        taxRate: const Value(18),
        lowStockAlert: const Value(5),
      ));
      final svc = await repo.save(ItemsCompanion.insert(name: 'Delivery', itemType: const Value('service')));
      final items = await repo.all();
      final rice = items.firstWhere((i) => i.id == id);
      final delivery = items.firstWhere((i) => i.id == svc);
      expect(stockState(rice, 0), StockState.out);
      expect(stockState(rice, 5), StockState.low);
      expect(stockState(rice, 6), StockState.inStock);
      expect(stockState(delivery, 0), StockState.service);
      final m = margin(rice);
      expect(m.amount, 100); // 590 with 18% GST is 500 before GST
      expect(m.percent!.round(), 20);
      expect(stockValue(items, {id: 10, svc: 99}), 4000);
      expect(stockValue(items, {id: -3}), 0);
      await db.close();
    });

    test('stock series runs from opening stock to today', () {
      final s = stockSeries(10, DateTime(2026, 11, 1), [
        StockMove(DateTime(2026, 11, 5, 10), 20),
        StockMove(DateTime(2026, 11, 5, 18), -4),
        StockMove(DateTime(2026, 11, 9), -6),
      ]);
      expect(s.map((e) => e.value).toList(), [10, 26, 20]);
      expect(s[1].key, DateTime(2026, 11, 5));
      final even = sampleSeries(s, end: DateTime(2026, 11, 11), count: 4);
      expect(even.map((e) => e.key.day).toList(), [1, 4, 8, 11]);
      expect(even.map((e) => e.value).toList(), [10, 10, 26, 20]);
    });

    test('HSN help and letters', () {
      expect(searchHsn('rice').first.$1, '1006');
      expect(searchHsn('8517').single.$2, contains('Mobile'));
      expect(searchHsn(''), isEmpty);
      expect(letterOf('apple'), 'A');
      expect(letterOf('5 star'), '#');
    });
  });

  test('bill attachments are stored per document and can be removed', () async {
    final tmp = await Directory.systemTemp.createTemp('bills');
    BillAttachments.rootDir = () async => tmp;
    expect(await BillAttachments.list(7), isEmpty);
    final f = await BillAttachments.add(7, 'Supplier bill (Dec).pdf', [1, 2, 3]);
    await BillAttachments.add(8, 'photo.jpg', [4]);
    final list = await BillAttachments.list(7);
    expect(list.length, 1);
    expect(BillAttachments.displayName(list.single), 'Supplier_bill_Dec_.pdf');
    expect(BillAttachments.isImage(list.single), isFalse);
    await BillAttachments.remove(f);
    expect(await BillAttachments.list(7), isEmpty);
    expect(await Directory('${tmp.path}/7').exists(), isFalse);
    expect((await BillAttachments.list(8)).length, 1);
    await tmp.delete(recursive: true);
  });
}
