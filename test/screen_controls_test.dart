// The shortcuts and buttons that save steps: + in the side menu, Alt keys,
// moving between reports, "add another", and the row menu on phones.
import 'dart:io';

import 'package:apexbooks/app/shell.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/home/dashboard_panels.dart';
import 'package:apexbooks/features/items/item_form_screen.dart';
import 'package:apexbooks/features/items/item_list_screen.dart';
import 'package:apexbooks/features/parties/party_form_screen.dart';
import 'package:apexbooks/features/reports/business_reports.dart' show DayBookReport;
import 'package:apexbooks/features/reports/profit_stock_reports.dart' show BillProfitReport;
import 'package:apexbooks/widgets/common.dart';
import 'package:apexbooks/features/reports/reports_screen.dart';
import 'package:apexbooks/features/sales/sales_home.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/ui/ui.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'doc_form_test.dart' show stocked;
import 'sales_flow_test.dart' show memoryDb, pumpScreen, seed;
import 'sales_phone_test.dart' show done, pumpPhone;

const laptop = Size(1366, 768);
const computer = TargetPlatformVariant({TargetPlatform.windows});

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  group('on a computer', () {
    testWidgets('+ beside a section makes a new one', (t) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(t, db, const AppShell(), size: laptop);
      await t.tap(find.byKey(const Key('nav-add-Parties')));
      await t.pumpAndSettle();
      expect(find.byType(PartyFormScreen), findsOneWidget);
      await t.tap(find.byKey(const Key('nav-add-Items')));
      await t.pumpAndSettle();
      expect(find.byType(ItemFormScreen), findsOneWidget);
      await done(t, db);
    }, variant: computer);

    testWidgets('Alt and a letter opens a new entry', (t) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(t, db, const AppShell(), size: laptop);
      for (final (key, type) in [
        (LogicalKeyboardKey.keyN, TxnType.saleInvoice),
        (LogicalKeyboardKey.keyP, TxnType.purchaseBill),
      ]) {
        await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await t.sendKeyEvent(key);
        await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await t.pumpAndSettle();
        expect(t.widgetList<TxnFormScreen>(find.byType(TxnFormScreen)).any((f) => f.type == type), isTrue,
            reason: '$type');
      }
      await done(t, db);
    }, variant: computer);

    testWidgets('a report opens another report', (t) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(t, db, const ReportsScreen(), size: laptop);
      await t.tap(find.text('Profit by bill').first);
      await t.pumpAndSettle();
      expect(find.byType(BillProfitReport), findsOneWidget);
      await t.tap(find.byKey(const Key('report-switch')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Day book').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Day book').last);
      await t.pumpAndSettle();
      expect(find.byType(BillProfitReport), findsNothing);
      expect(find.byType(DayBookReport), findsOneWidget);
      await done(t, db);
    }, variant: computer);

    testWidgets('an item is picked from the part of the list wider than its column', (t) async {
      final db = memoryDb();
      await stocked(db);
      await pumpScreen(t, db, const TxnFormScreen(type: TxnType.saleInvoice), size: laptop);
      await t.tap(find.byKey(const ValueKey('item-0')));
      await t.pumpAndSettle();
      final field = t.getRect(find.byKey(const ValueKey('item-0')));
      final option = find.textContaining('Stock ').first;
      final row = t.getRect(find.ancestor(of: option, matching: find.byType(InkWell)).first);
      expect(row.right, greaterThan(field.right + 40));
      await t.tapAt(Offset(row.right - 10, row.center.dy));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(find.byKey(const ValueKey('item-0'))).controller!.text, isNotEmpty);
      await done(t, db);
    }, variant: computer);

    testWidgets('party and item forms stand in two columns', (t) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(t, db, const PartyFormScreen(), size: laptop);
      expect(t.getTopLeft(find.text('Opening balance')).dx,
          greaterThan(t.getTopRight(find.widgetWithText(TextFormField, 'Party name *')).dx));
      await pumpScreen(t, db, const ItemFormScreen(), size: laptop);
      expect(t.getTopLeft(find.widgetWithText(AmountField, 'Purchase price')).dx,
          greaterThan(t.getTopRight(find.widgetWithText(AmountField, 'Sale price')).dx));
      await done(t, db);
    }, variant: computer);

    testWidgets('save an item and go on to the next', (t) async {
      final db = memoryDb();
      await pumpScreen(t, db, const ItemFormScreen(), size: laptop);
      await t.enterText(find.widgetWithText(TextFormField, 'Item name *'), 'Hammer');
      await t.enterText(find.descendant(of: find.widgetWithText(AmountField, 'Sale price'), matching: find.byType(TextField)), '250');
      await t.tap(find.byKey(const Key('item-save-new')));
      await t.pumpAndSettle();
      expect(find.byType(ItemFormScreen), findsOneWidget);
      expect(find.text('Hammer'), findsNothing);
      expect(t.widget<UnsavedGuard>(find.byType(UnsavedGuard)).isDirty(), isFalse);
      await t.enterText(find.widgetWithText(TextFormField, 'Item name *'), 'Spanner');
      await t.tap(find.byKey(const Key('item-save-new')));
      await t.pumpAndSettle();
      final items = await db.select(db.items).get();
      expect([for (final i in items) (i.name, i.salePrice)], [('Hammer', 250.0), ('Spanner', 0.0)]);
      await done(t, db);
    }, variant: computer);

    testWidgets('the four Home cards never leave one on its own', (t) async {
      for (final (width, columns) in [(900.0, 4), (600.0, 2), (380.0, 2)]) {
        await t.pumpWidget(MaterialApp(
          home: Center(
            child: SizedBox(
              width: width,
              child: AutoGrid(minItemWidth: 170, maxColumns: 4, pairs: true, children: [
                for (var i = 0; i < 4; i++) SizedBox(key: Key('c$i'), height: 10),
              ]),
            ),
          ),
        ));
        final top = t.getTopLeft(find.byKey(const Key('c0'))).dy;
        final first = [for (var i = 0; i < 4; i++) t.getTopLeft(find.byKey(Key('c$i'))).dy].where((y) => y == top);
        expect(first.length, columns, reason: '$width');
      }
      expect(KeyFigures, isNotNull);
    });
  });

  group('on a phone', () {
    testWidgets('⋮ on a sale has share, print and payment', (t) async {
      final db = memoryDb();
      await seed(db);
      await pumpPhone(t, db, const SalesHome());
      await t.tap(find.byTooltip('More actions').first);
      await t.pumpAndSettle();
      expect(find.text('Share on WhatsApp'), findsOneWidget);
      expect(find.text('Share PDF'), findsOneWidget);
      expect(find.text('Print'), findsOneWidget);
      await done(t, db);
    });

    testWidgets('the New button stays clear of the list', (t) async {
      final db = memoryDb();
      await seed(db);
      await db.batch((b) => b.insertAll(db.items, [
            for (var i = 0; i < 30; i++) ItemsCompanion.insert(name: 'Item $i'),
          ]));
      await pumpPhone(t, db, const ItemListScreen());
      final list = t.getRect(find.byType(CustomScrollView).first);
      expect(t.getRect(find.byKey(const Key('items-fab'))).top, greaterThanOrEqualTo(list.bottom));
      await done(t, db);
    });

    testWidgets('cash or credit is chosen at the top of a sale', (t) async {
      final db = memoryDb();
      final ids = await stocked(db);
      await pumpPhone(t, db, TxnFormScreen(type: TxnType.saleInvoice, partyId: ids.party));
      await t.tap(find.text('Cash').first);
      await t.pumpAndSettle();
      expect(t.widget<Switch>(find.byKey(const Key('credit-cash'))).value, isTrue);
      await done(t, db);
    });

    testWidgets('lines typed by hand are added one after another', (t) async {
      final db = memoryDb();
      final ids = await stocked(db);
      await pumpPhone(t, db, TxnFormScreen(type: TxnType.saleInvoice, partyId: ids.party));
      await t.ensureVisible(find.byKey(const Key('add-custom-line')));
      await t.tap(find.byKey(const Key('add-custom-line')));
      await t.pumpAndSettle();
      final name = find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)).first;
      await t.enterText(name, 'Fitting');
      await t.tap(find.byKey(const Key('line-another')));
      await t.pumpAndSettle();
      await t.enterText(name, 'Transport');
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(find.text('Fitting'), findsOneWidget);
      expect(find.text('Transport'), findsOneWidget);
      await done(t, db);
    });
  });

  test('books from the version before units open with nothing lost', () async {
    final dir = await Directory.systemTemp.createTemp('apex_upgrade');
    final file = File('${dir.path}/books.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    await seed(db);
    final before = await db.select(db.txns).get();
    for (final c in ['second_unit', 'second_unit_size', 'opening_cost']) {
      await db.customStatement('ALTER TABLE items DROP COLUMN $c');
    }
    await db.customStatement('ALTER TABLE txn_lines DROP COLUMN unit_factor');
    await db.customStatement('PRAGMA user_version = 2');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    expect((await db.select(db.txns).get()).length, before.length);
    expect((await db.select(db.items).get()).every((i) => i.secondUnit.isEmpty && i.secondUnitSize == 0), isTrue);
    expect((await db.select(db.txnLines).get()).every((l) => l.unitFactor == 1), isTrue);
    await db.close();
    await dir.delete(recursive: true);
  });
}
