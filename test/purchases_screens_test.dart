import 'package:apexbooks/core/theme.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/items/item_detail_screen.dart';
import 'package:apexbooks/features/items/item_form_screen.dart';
import 'package:apexbooks/features/items/item_list_screen.dart';
import 'package:apexbooks/features/purchases/purchases_home.dart';
import 'package:apexbooks/features/transactions/expense_form_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

AppDatabase memoryDb() =>
    AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));

Future<void> pumpScreen(WidgetTester tester, AppDatabase db, Widget screen, {Size size = const Size(420, 900)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: MaterialApp(theme: AppTheme.light(), home: screen),
  ));
  await settle(tester);
}

/// Lets real database work finish, then draws every frame it caused.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
  }
}

/// Scrolls a horizontal chip bar until [text] shows, then taps it.
Future<void> tapChip(WidgetTester tester, String text) async {
  final target = find.text(text).first;
  final bar = find.ancestor(of: target, matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.right)).first;
  await tester.dragUntilVisible(target, bar, const Offset(-120, 0));
  await tester.pumpAndSettle();
  await tester.tap(target);
  await settle(tester);
}

Future<void> seed(AppDatabase db) async {
  await db.batch((b) => b.insertAll(db.appSettings, [
        AppSettingsCompanion.insert(key: 'business.name', value: 'Shree Traders'),
        AppSettingsCompanion.insert(key: 'business.stateCode', value: '27'),
      ]));
  final supplier = await PartyRepo(db).save(
      PartiesCompanion.insert(name: 'Gupta Wholesale', partyType: const Value('supplier')));
  final now = DateTime.now();
  await TxnRepo(db).save(
    TxnsCompanion.insert(
      type: TxnType.purchaseBill.name,
      prefix: const Value('PB-'),
      number: const Value(1),
      date: now,
      partyId: Value(supplier),
      partyName: const Value('Gupta Wholesale'),
      refNo: const Value('GW/441'),
      total: const Value(11800),
    ),
    const [],
  );
  await TxnRepo(db).save(
    TxnsCompanion.insert(
      type: TxnType.expense.name,
      prefix: const Value('EXP-'),
      number: const Value(1),
      date: now,
      category: const Value('Rent'),
      total: const Value(25000),
      paid: const Value(25000),
    ),
    const [],
  );
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  testWidgets('purchases hub shows bills, filters and switches tabs', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const PurchasesHome(), size: const Size(820, 1000));
    expect(find.text('Purchases'), findsWidgets);
    expect(find.text('Gupta Wholesale'), findsOneWidget);
    expect(find.text('To pay'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'nothing like this');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();

    await tapChip(tester, 'Expenses');
    expect(find.text('Rent'), findsWidgets);

    await tapChip(tester, 'Orders');
    expect(find.text('New order'), findsWidgets);
    await db.close();
  });

  testWidgets('wide purchases hub opens a preview beside the list', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const PurchasesHome(), size: const Size(1400, 900));
    // The newest bill opens in the preview straight away.
    expect(find.text('Record payment'), findsOneWidget);
    expect(find.text('Gupta Wholesale'), findsNWidgets(2));
    await tapChip(tester, 'Expenses');
    expect(find.text('Record payment'), findsNothing);
    await db.close();
  });

  testWidgets('quick expense saves with GST split', (tester) async {
    final db = memoryDb();
    await seed(db);
    await db.cashAccountId();
    await pumpScreen(tester, db, const ExpenseFormScreen(type: TxnType.expense));

    await tester.enterText(find.byKey(const Key('expense-amount')), '1180');
    await tester.scrollUntilVisible(find.text('Rent'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Rent').first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('More details'), 200, scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More details'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Amount includes GST'), 200, scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Amount includes GST'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('18%'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('18%'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save'));
    await settle(tester);

    final saved = (await TxnRepo(db).byType(TxnType.expense)).firstWhere((t) => t.total == 1180);
    expect(saved.category, 'Rent');
    expect(saved.taxable, 1000);
    expect(saved.cgst + saved.sgst, 180);
    expect(saved.paid, 1180);
    await db.close();
  });

  testWidgets('items: empty state, add an item and see it listed', (tester) async {
    final db = memoryDb();
    await pumpScreen(tester, db, const ItemListScreen());
    expect(find.text('Add your first item'), findsOneWidget);
    expect(find.text('Add Item'), findsOneWidget);

    await tester.tap(find.text('Add Item'));
    await tester.pumpAndSettle();
    expect(find.byType(ItemFormScreen), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Item name *'), 'Basmati rice 5 kg');
    await tester.enterText(find.widgetWithText(TextField, 'Sale price'), '590');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save item'));
    await settle(tester);

    expect(find.text('Basmati rice 5 kg'), findsOneWidget);
    final items = await ItemRepo(db).all();
    expect(items.single.salePrice, 590);
    await db.close();
  });

  testWidgets('item detail adjusts stock', (tester) async {
    final db = memoryDb();
    final id = await ItemRepo(db).save(ItemsCompanion.insert(
      name: 'Sugar 1 kg',
      salePrice: const Value(50),
      purchasePrice: const Value(40),
      openingStock: const Value(10),
      lowStockAlert: const Value(5),
    ));
    await pumpScreen(tester, db, ItemDetailScreen(itemId: id));
    expect(find.text('Sugar 1 kg'), findsWidgets);
    expect(find.text('Opening stock'), findsWidgets);

    await tester.tap(find.text('Adjust stock'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('adjust-qty')), '4');
    await tester.pumpAndSettle();
    expect(find.text('New stock'), findsOneWidget);
    expect(find.textContaining('14'), findsWidgets);
    await tester.tap(find.textContaining('Add 4'));
    await settle(tester);

    final adj = await ItemRepo(db).adjustments(id);
    expect(adj.single.qty, 4);
    await db.close();
  });
}
