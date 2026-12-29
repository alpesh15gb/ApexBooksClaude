import 'package:apexbooks/data/backup.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/transactions/doc_draft.dart';
import 'package:apexbooks/features/transactions/txn_detail_screen.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_flow_test.dart' show memoryDb, pumpScreen, seed;

Item _item(int id, String name, {String description = ''}) => Item(
      id: id,
      name: name,
      itemType: 'product',
      code: '',
      hsn: '',
      unit: 'PCS',
      secondUnit: '',
      secondUnitSize: 0,
      category: '',
      salePrice: 100,
      salePriceInclTax: false,
      purchasePrice: 60,
      purchasePriceInclTax: false,
      mrp: 0,
      taxRate: 18,
      openingStock: 0,
      lowStockAlert: 0,
      description: description,
      isActive: true,
      createdAt: DateTime(2026),
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  group('line description', () {
    final bottle = _item(1, 'Steel bottle', description: 'Stainless, 750 ml');
    final cap = _item(2, 'Spare cap');

    test('an item fills its description into the line', () {
      expect(LineDraft.fromItem(bottle, salePrice: true).description, 'Stainless, 750 ml');
      final l = LineDraft(name: '');
      l.applyItem(bottle, salePrice: true, includesTax: false);
      expect(l.description, 'Stainless, 750 ml');
    });

    test('changing the item drops the old description', () {
      final l = LineDraft.fromItem(bottle, salePrice: true);
      l.applyItem(cap, salePrice: true, includesTax: false);
      expect(l.description, '');
    });

    test('a note typed before picking an item stays when the item has none', () {
      final l = LineDraft(name: '', description: 'Gift wrapped');
      l.applyItem(cap, salePrice: true, includesTax: false);
      expect(l.description, 'Gift wrapped');
    });

    test('the description is saved, read back and kept by backup and sync', () async {
      final db = memoryDb();
      final l = LineDraft.fromItem(bottle, salePrice: true)
        ..itemId = null
        ..description = 'Blue, 750 ml';
      final id = await db.into(db.txns).insert(TxnsCompanion.insert(type: TxnType.saleInvoice.name, date: DateTime(2026, 12, 1)));
      await db.into(db.txnLines).insert(l.toCompanion(false).copyWith(txnId: Value(id)));
      final json = await exportBackup(db);
      await eraseBooks(db);
      await restoreBackup(db, json);
      final line = (await db.select(db.txnLines).get()).single;
      expect(line.description, 'Blue, 750 ml');
      expect(LineDraft.fromLine(line).description, 'Blue, 750 ml');
      await db.close();
    });

    testWidgets('desktop grid shows the item description under the name and saves an edit', (tester) async {
      final db = memoryDb();
      final ids = await seed(db);
      await (db.update(db.items)..where((i) => i.id.equals(ids.item)))
          .write(const ItemsCompanion(description: Value('Stainless, 750 ml')));
      await pumpScreen(tester, db, const TxnFormScreen(type: TxnType.saleInvoice), size: const Size(1400, 1000));

      // No description box on an empty row.
      expect(find.byKey(const ValueKey('desc-0')), findsNothing);

      await tester.enterText(find.byKey(const Key('party-field')), 'Kav');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kaveri Stores').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('item-0')), 'Steel');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Steel bottle').last);
      await tester.pumpAndSettle();

      final desc = find.byKey(const ValueKey('desc-0'));
      expect(desc, findsOneWidget);
      expect(tester.widget<TextField>(desc).controller!.text, 'Stainless, 750 ml');

      await tester.enterText(desc, 'Blue, 750 ml\nEngraved');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();
      if (find.text('Save anyway').evaluate().isNotEmpty) {
        await tester.tap(find.text('Save anyway'));
        await tester.pumpAndSettle();
      }
      final saved = (await db.select(db.txns).get()).firstWhere((t) => t.number == 3);
      final line = (await (db.select(db.txnLines)..where((l) => l.txnId.equals(saved.id))).get()).single;
      expect(line.description, 'Blue, 750 ml\nEngraved');
      expect(find.byType(TxnDetailScreen), findsOneWidget);
      expect(find.text('Blue, 750 ml\nEngraved'), findsOneWidget);

      // The item keeps its own default.
      expect((await ItemRepo(db).byId(ids.item))!.description, 'Stainless, 750 ml');
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });
  });
}
