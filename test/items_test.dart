import 'dart:convert';

import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/import/item_csv.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/items/bulk_price_screen.dart';
import 'package:apexbooks/features/items/item_detail_screen.dart';
import 'package:apexbooks/features/items/item_form_screen.dart';
import 'package:apexbooks/features/items/item_import_screen.dart';
import 'package:apexbooks/features/items/item_list_screen.dart';
import 'package:apexbooks/features/items/item_logic.dart';
import 'package:apexbooks/pdf/pdf_actions.dart';
import 'package:apexbooks/ui/ui.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'purchases_phone_test.dart' show pick, pumpPhone, settle, tapKey;
import 'sales_flow_test.dart' show memoryDb, pumpScreen;

const _desktop = Size(1280, 900);

Future<int> _item(AppDatabase db, String name,
        {double sale = 100, double cost = 80, double opening = 10, double low = 0, String category = '', String code = ''}) =>
    ItemRepo(db).save(ItemsCompanion.insert(
      name: name,
      salePrice: Value(sale),
      purchasePrice: Value(cost),
      openingStock: Value(opening),
      lowStockAlert: Value(low),
      category: Value(category),
      code: Value(code),
    ));

/// A sale of one [item], so it can only be hidden.
Future<void> _sell(AppDatabase db, int item) => TxnRepo(db).save(
    TxnsCompanion.insert(type: TxnType.saleInvoice.name, date: DateTime.now(), total: const Value(100)),
    [TxnLinesCompanion.insert(txnId: 0, itemId: Value(item), name: 'x', qty: const Value(1), rate: const Value(100))]);

Uint8List _csv(String s) => Uint8List.fromList(utf8.encode(s));

class _FailingItems extends ItemRepo {
  _FailingItems(super.db);
  int calls = 0;
  @override
  Future<int> save(ItemsCompanion c) {
    calls++;
    throw StateError('disk full');
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  Future<void> close(WidgetTester tester, AppDatabase db) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  }

  group('item form', () {
    testWidgets('changing to a service warns and keeps the stock figures', (tester) async {
      final db = memoryDb();
      final id = await _item(db, 'Rice', opening: 1.125, low: 0.375);
      await pumpPhone(tester, db, ItemFormScreen(item: await ItemRepo(db).byId(id)));
      expect(find.text('1.125'), findsOneWidget);
      await tapKey(tester, 'item-type');
      await pick(tester, 'Service');
      expect(find.text('Change to a service?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(find.byKey(const Key('item-opening')), findsOneWidget);

      await tapKey(tester, 'item-type');
      await pick(tester, 'Service');
      await tester.tap(find.text('Change to service'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('item-save')));
      await settle(tester);
      final i = (await ItemRepo(db).byId(id))!;
      expect((i.itemType, i.openingStock, i.lowStockAlert), ('service', 1.125, 0.375));
      await close(tester, db);
    });

    testWidgets('a unit or type change on desktop counts as unsaved', (tester) async {
      final db = memoryDb();
      await pumpScreen(tester, db, const ItemFormScreen(), size: _desktop);
      UnsavedGuard guard() => tester.widget<UnsavedGuard>(find.byType(UnsavedGuard));
      expect(guard().isDirty(), isFalse);
      await tester.tap(find.text('Service'));
      await settle(tester);
      expect(guard().isDirty(), isTrue);
      await close(tester, db);
    });

    testWidgets('a failed save says so and Save works again', (tester) async {
      final db = memoryDb();
      final repo = _FailingItems(db);
      tester.view.physicalSize = _desktop;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), itemRepoProvider.overrideWithValue(repo)],
        child: MaterialApp(theme: AppTheme.light(), home: const ItemFormScreen(initialName: 'Soap')),
      ));
      await settle(tester);
      for (var i = 1; i <= 2; i++) {
        await tester.tap(find.text('Save item'));
        await settle(tester);
        expect(repo.calls, i);
        expect(find.textContaining('Could not save'), findsWidgets);
      }
      await close(tester, db);
    });

    testWidgets('the opening stock date is kept', (tester) async {
      final db = memoryDb();
      final id = await _item(db, 'Rice');
      await (db.update(db.items)..where((i) => i.id.equals(id)))
          .write(ItemsCompanion(createdAt: Value(DateTime(2026, 4, 1, 9))));
      await pumpScreen(tester, db, ItemFormScreen(item: await ItemRepo(db).byId(id)), size: _desktop);
      expect(find.text('01 Apr 2026'), findsOneWidget);
      await tester.tap(find.byKey(const Key('item-opening-date')));
      await settle(tester);
      await tester.tap(find.text('10').last);
      await tester.tap(find.text('OK'));
      await settle(tester);
      await tester.tap(find.text('Save changes'));
      await settle(tester);
      expect((await ItemRepo(db).byId(id))!.createdAt, DateTime(2026, 4, 10));
      await close(tester, db);
    });
  });

  group('stock count', () {
    testWidgets('sets stock to what was counted, once, and can be deleted', (tester) async {
      final db = memoryDb();
      final id = await _item(db, 'Sugar');
      await pumpPhone(tester, db, ItemDetailScreen(itemId: id));
      await tester.tap(find.text('Adjust stock'));
      await settle(tester);
      await tester.tap(find.text('Set count'));
      await tester.enterText(find.byKey(const Key('adjust-qty')), '7.75');
      await settle(tester);
      final save = find.text('Set to 7.75 PCS');
      await tester.tap(save);
      await tester.tap(save, warnIfMissed: false);
      await settle(tester);
      final a = (await ItemRepo(db).adjustments(id)).single;
      expect((a.qty, a.note), (-2.25, 'Stock count'));
      expect(find.text('7.75 PCS'), findsWidgets);

      await tapKey(tester, 'delete-adjustment-${a.id}');
      await settle(tester);
      await tester.tap(find.text('Delete'));
      await settle(tester);
      expect(await ItemRepo(db).adjustments(id), isEmpty);
      await close(tester, db);
    });

    testWidgets('zero can be counted, an empty box or no difference cannot be saved', (tester) async {
      final db = memoryDb();
      final id = await _item(db, 'Sugar');
      await pumpPhone(tester, db, ItemDetailScreen(itemId: id));
      await tester.tap(find.text('Adjust stock'));
      await settle(tester);
      await tester.tap(find.text('Set count'));
      await settle(tester);
      expect(find.text('Enter the counted quantity'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('adjust-qty')), '10');
      await settle(tester);
      expect(find.text('Same as now, nothing to change'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('adjust-qty')), '0');
      await settle(tester);
      await tester.tap(find.text('Set to 0 PCS'));
      await settle(tester);
      expect((await ItemRepo(db).adjustments(id)).single.qty, -10);
      await close(tester, db);
    });
  });

  group('item list', () {
    testWidgets('hidden items: Undo, the filter and Show again', (tester) async {
      final db = memoryDb();
      final id = await _item(db, 'Old soap');
      await _item(db, 'Rice');
      await _sell(db, id);
      await pumpPhone(tester, db, const ItemListScreen());
      Future<void> hide() async {
        await tester.longPress(find.text('Old soap'));
        await settle(tester);
        await tester.tap(find.text('Delete'));
        await settle(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await settle(tester);
      }

      await hide();
      expect(find.text('Old soap'), findsNothing);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(find.text('Old soap'), findsOneWidget);

      await hide();
      await tapKey(tester, 'items-filter');
      await pick(tester, 'Hidden');
      expect(find.text('Old soap'), findsOneWidget);
      expect(find.text('Rice'), findsNothing);
      await tester.longPress(find.text('Old soap'));
      await settle(tester);
      await tester.tap(find.text('Show again'));
      await settle(tester);
      expect((await ItemRepo(db).byId(id))!.isActive, isTrue);
      expect(find.text('Rice'), findsOneWidget); // back to all items
      await close(tester, db);
    });

    test('undoing a delete brings back the item and its adjustments', () async {
      final db = memoryDb();
      final repo = ItemRepo(db);
      final id = await _item(db, 'Rice');
      await repo.adjustStock(id, 3, DateTime(2026, 5, 1), 'Found');
      final item = (await repo.byId(id))!;
      final adjustments = await repo.adjustments(id);
      expect(await repo.delete(id), isTrue);
      expect(await repo.byId(id), isNull);
      await repo.undoDelete(item, adjustments);
      expect(await repo.byId(id), item);
      expect(await repo.adjustments(id), adjustments);
      await db.close();
    });

    testWidgets('out of stock, category and sort on a phone', (tester) async {
      final db = memoryDb();
      await _item(db, 'Atta', category: 'Grocery', opening: 9);
      await _item(db, 'Bulb', category: 'Electric', opening: 0);
      await _item(db, 'Chini', category: 'Grocery', opening: 2, low: 5);
      await pumpPhone(tester, db, const ItemListScreen());
      List<String> names() =>
          [for (final r in tester.widgetList<PhoneListRow>(find.byType(PhoneListRow))) r.title];
      expect(names(), ['Atta', 'Bulb', 'Chini']);
      await tapKey(tester, 'items-sort');
      await pick(tester, 'Lowest stock first');
      expect(names(), ['Bulb', 'Chini', 'Atta']);
      await tapKey(tester, 'items-category');
      await pick(tester, 'Grocery');
      expect(names(), ['Chini', 'Atta']);
      await tapKey(tester, 'items-category');
      await pick(tester, 'All categories');
      await tester.tap(find.text('Out of stock').first);
      await settle(tester);
      expect(names(), ['Bulb']);
      final filter = find.byKey(const Key('items-filter'));
      expect(find.descendant(of: filter, matching: find.text('Out of stock')), findsOneWidget);
      expect(find.descendant(of: filter, matching: find.text('Low stock')), findsNothing);
      await close(tester, db);
    });
  });

  group('bulk prices', () {
    test('by percent, by rupees and rounded', () {
      expect(changedPrice(99.99, 10, percent: true), 109.99);
      expect(changedPrice(99.99, -10, percent: true, wholeRupees: true), 90);
      expect(changedPrice(100, -5.5, percent: false), 94.5);
      expect(changedPrice(33.333, 0, percent: true, wholeRupees: true), 33.333);
    });

    testWidgets('changes a category after a preview, and Undo puts it back', (tester) async {
      final db = memoryDb();
      await _item(db, 'Atta', category: 'Grocery', sale: 200);
      await _item(db, 'Bulb', category: 'Electric');
      await _item(db, 'Free gift', category: 'Grocery', sale: 0);
      Future<Map<String, double>> sale() async => {for (final i in await ItemRepo(db).all()) i.name: i.salePrice};
      await pumpPhone(tester, db, const ItemListScreen());
      await tapKey(tester, 'items-more');
      await tester.tap(find.text('Change prices'));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('bulk-by')), '10');
      await tapKey(tester, 'bulk-category');
      await pick(tester, 'Grocery');
      await tapKey(tester, 'bulk-all');
      await settle(tester);
      expect(find.text('Free gift'), findsNothing);
      expect(find.text('₹200.00 to ₹220.00'), findsOneWidget);
      await tester.tap(find.text('Change 1 sale price'));
      await settle(tester);
      expect(await sale(), {'Atta': 220, 'Bulb': 100, 'Free gift': 0});
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(await sale(), {'Atta': 200, 'Bulb': 100, 'Free gift': 0});
      await close(tester, db);
    });

    testWidgets('a price can not fall to zero', (tester) async {
      final db = memoryDb();
      await _item(db, 'Atta');
      await pumpScreen(tester, db, const BulkPriceScreen(), size: _desktop);
      await tester.tap(find.text('Decrease'));
      await tester.tap(find.text('₹'));
      await tester.enterText(find.byKey(const Key('bulk-by')), '100');
      await tester.tap(find.byKey(const Key('bulk-all')));
      await settle(tester);
      expect(find.textContaining('would fall to ₹0'), findsOneWidget);
      await tester.tap(find.byKey(const Key('bulk-save')));
      await settle(tester);
      expect((await ItemRepo(db).all()).single.salePrice, 100);
      await close(tester, db);
    });
  });

  group('item import', () {
    test('reads quotes, line breaks, semicolons and a byte order mark', () {
      expect(parseCsv('\uFEFFName,Price\r\n"Rice, 5 kg","1,250.50"\r\n\r\n"Tin ""big""\nred",5'), [
        (line: 1, cells: ['Name', 'Price']),
        (line: 2, cells: ['Rice, 5 kg', '1,250.50']),
        (line: 4, cells: ['Tin "big"\nred', '5']),
      ].map((r) => isA<({int line, List<String> cells})>()
          .having((x) => x.line, 'line', r.line)
          .having((x) => x.cells, 'cells', r.cells)).toList());
      expect(parseCsv('Name;Price\nRice;5').last.cells, ['Rice', '5']);
      expect(decodeCsv(Uint8List.fromList([0x43, 0x61, 0x66, 0xE9])), 'Café');
      expect(() => decodeCsv(Uint8List.fromList([0x50, 0x4B, 3, 4])), throwsFormatException);
    });

    test('the template reads back without a mistake', () {
      final rows = parseCsv(toCsv(itemCsvTemplate));
      final columns = matchColumns(rows.first.cells);
      expect(columns.length, ItemColumn.values.length);
      final read = readItemRows(rows.skip(1).toList(), columns, const []);
      expect(read.expand((r) => r.errors), isEmpty);
      final rice = read.first.item;
      expect((rice.code.value, rice.salePrice.value, rice.salePriceInclTax.value, rice.taxRate.value, rice.openingStock.value),
          ('8901234567890', 590, true, 5, 20));
      expect(read.last.item.itemType.value, 'service');
      expect(read.last.item.openingStock.present, isFalse);
    });

    test('names the mistakes in each row', () {
      final rows = parseCsv('Item,Barcode,Price,GST,Type,Stock\n'
          'Soap,111,abc,18%,Product,1\n'
          ',112,5,5,Product,1\n'
          'Oil,113,5,17,Goods,-1\n'
          'soap,114,5,5,,\n'
          'Pen,8.90123E+12,5,GST@5%,Thing,\n'
          'Tea,115,₹ 1,,,\n');
      final read = readItemRows(rows.skip(1).toList(), matchColumns(rows.first.cells), const []);
      expect(read.map((r) => r.errors.length), [1, 1, 2, 1, 2, 0]);
      expect(read[3].errors.single, 'Same item as row 2');
      expect(read.last.item.salePrice.value, 1);
    });

    for (final update in [false, true]) {
      testWidgets('items already there are ${update ? 'updated' : 'skipped'}', (tester) async {
        final db = memoryDb();
        final id = await _item(db, 'Soap', code: '111', category: 'Bath');
        await pumpPhone(
            tester,
            db,
            ItemImportScreen(
                initialBytes: _csv('Item name,Item code,Sale price,Category,Opening stock,Unit\n'
                    'Soap new,111,120,,99,\nTea,222,50,Grocery,4,kg\nBad,333,x,,,\n')));
        expect(find.text('1 new'), findsOneWidget);
        expect(find.text('1 already in your items'), findsOneWidget);
        expect(find.text('1 with a mistake'), findsOneWidget);
        if (update) {
          await tester.tap(find.text('Update'));
          await settle(tester);
        }
        await tester.tap(find.byKey(const Key('import-items')));
        await settle(tester);
        final items = await ItemRepo(db).all();
        expect(items.length, 2);
        final soap = items.firstWhere((i) => i.id == id), tea = items.firstWhere((i) => i.id != id);
        expect((soap.name, soap.salePrice), update ? ('Soap new', 120) : ('Soap', 100));
        // An empty cell and the opening stock never change an item.
        expect((soap.category, soap.openingStock), ('Bath', 10));
        expect((tea.name, tea.salePrice, tea.openingStock, tea.unit), ('Tea', 50, 4, 'KGS'));
        await close(tester, db);
      });
    }

    testWidgets('an unknown heading can be matched by hand', (tester) async {
      final db = memoryDb();
      await pumpScreen(tester, db, ItemImportScreen(initialBytes: _csv('Maal,Price\nRice,60\n')), size: _desktop);
      expect(find.text('Nothing to import'), findsOneWidget);
      await tester.tap(find.byKey(const Key('column-name')));
      await settle(tester);
      await tester.tap(find.text('Maal').last);
      await settle(tester);
      await tester.tap(find.text('Import 1 item'));
      await settle(tester);
      expect((await ItemRepo(db).all()).single.name, 'Rice');
      await close(tester, db);
    });
  });
}
