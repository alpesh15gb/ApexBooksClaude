// Purchases, expenses and items on a 360 px phone (area B of the phone
// revamp): list screens, the expense form and the item screens.
import 'package:apexbooks/core/theme.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/items/item_detail_screen.dart';
import 'package:apexbooks/features/items/item_form_screen.dart';
import 'package:apexbooks/features/items/item_list_screen.dart';
import 'package:apexbooks/features/purchases/purchases_home.dart';
import 'package:apexbooks/features/transactions/expense_form_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:apexbooks/ui/phone.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

AppDatabase memoryDb() =>
    AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));

const phone = Size(360, 800);

Future<void> pumpPhone(WidgetTester tester, AppDatabase db, Widget screen) async {
  tester.view.physicalSize = phone;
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

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await settle(tester);
}

/// Picks [label] in an open choice sheet.
Future<void> pick(WidgetTester tester, String label) async {
  final f = find.descendant(of: find.byType(BottomSheet), matching: find.text(label));
  await tester.ensureVisible(f.last);
  await tester.tap(f.last);
  await settle(tester);
}

Future<void> seed(AppDatabase db) async {
  await db.batch((b) => b.insertAll(db.appSettings, [
        AppSettingsCompanion.insert(key: 'business.name', value: 'Shree Traders'),
        AppSettingsCompanion.insert(key: 'business.stateCode', value: '27'),
        AppSettingsCompanion.insert(key: 'business.gstin', value: '27AAPFU0939F1ZV'),
      ]));
  final supplier = await PartyRepo(db)
      .save(PartiesCompanion.insert(name: 'Gupta Wholesale', partyType: const Value('supplier')));
  final now = DateTime.now();
  await TxnRepo(db).save(
    TxnsCompanion.insert(
      type: TxnType.purchaseBill.name,
      prefix: const Value('PB-'),
      number: const Value(1),
      date: now,
      dueDate: Value(now.subtract(const Duration(days: 3))),
      partyId: Value(supplier),
      partyName: const Value('Gupta Wholesale'),
      refNo: const Value('GW/441'),
      total: const Value(11800),
    ),
    const [],
  );
  await TxnRepo(db).save(
    TxnsCompanion.insert(
      type: TxnType.purchaseBill.name,
      prefix: const Value('PB-'),
      number: const Value(2),
      date: now,
      partyId: Value(supplier),
      partyName: const Value('Gupta Wholesale'),
      total: const Value(5000),
      paid: const Value(5000),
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

  testWidgets('purchases list on a phone: summary, filters, status chips', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpPhone(tester, db, const PurchasesHome());

    expect(find.byType(PhoneListScaffold), findsOneWidget);
    expect(find.byType(SummaryStrip), findsOneWidget);
    expect(find.text('To pay'), findsOneWidget);
    expect(find.text('Overdue'), findsWidgets); // summary figure and the bill's chip
    expect(find.text('Paid'), findsOneWidget);
    expect(find.byType(PhoneListRow), findsNWidgets(2));
    expect(find.text('New purchase'), findsOneWidget);

    // Status filter: only the overdue bill.
    await tapKey(tester, 'purchase-status');
    await pick(tester, 'Overdue');
    expect(find.byType(PhoneListRow), findsOneWidget);
    expect(find.textContaining('GW/441'), findsOneWidget);

    // Expenses behind the document type filter.
    await tapKey(tester, 'purchase-type');
    await pick(tester, 'Expenses');
    expect(find.text('Rent'), findsWidgets); // the row and the top-category figure
    expect(find.text('New expense'), findsOneWidget);
    expect(find.text('This month'), findsOneWidget);

    // Search.
    await tester.tap(find.byKey(const Key('phone-search-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('phone-search')), 'nothing like this');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await db.close();
  });

  testWidgets('long-press a bill for its quick actions', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpPhone(tester, db, const PurchasesHome());
    await tester.longPress(find.textContaining('GW/441'));
    await tester.pumpAndSettle();
    expect(find.text('Record payment'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    await db.close();
  });

  testWidgets('expense on a phone: category, amount with GST, saved', (tester) async {
    final db = memoryDb();
    await seed(db);
    await db.cashAccountId();
    await pumpPhone(tester, db, const ExpenseFormScreen(type: TxnType.expense));

    expect(find.byType(PhoneFormScaffold), findsOneWidget);
    expect(find.text('New expense'), findsOneWidget);
    expect(find.byKey(const ValueKey('price-0')), findsNothing); // no desktop grid

    await tapKey(tester, 'expense-category');
    await pick(tester, 'Electricity');
    await tester.enterText(find.byKey(const Key('expense-amount')), '1180');
    await settle(tester);
    await tapKey(tester, 'expense-gst');
    await pick(tester, 'GST 18%');
    expect(find.text('₹90.00'), findsNWidgets(2)); // CGST + SGST
    expect(find.text('₹1,180.00'), findsWidgets);

    await tester.tap(find.byKey(const Key('save')));
    await settle(tester);
    final saved = (await TxnRepo(db).byType(TxnType.expense)).firstWhere((t) => t.total == 1180);
    expect(saved.category, 'Electricity');
    expect(saved.taxable, 1000);
    expect(saved.cgst + saved.sgst, 180);
    expect(saved.paid, 1180);
    expect(tester.takeException(), isNull);
    await db.close();
  });

  testWidgets('expense split into lines saves every line', (tester) async {
    final db = memoryDb();
    await seed(db);
    await db.cashAccountId();
    await pumpPhone(tester, db, const ExpenseFormScreen(type: TxnType.expense));

    await tapKey(tester, 'expense-category');
    await pick(tester, 'Rent');
    await tester.enterText(find.byKey(const Key('expense-amount')), '500');
    await settle(tester);
    await tapKey(tester, 'split-lines');
    expect(find.byKey(const Key('expense-amount')), findsNothing);
    expect(find.byKey(const Key('add-line')), findsOneWidget);
    expect(find.text('₹500.00'), findsWidgets);

    await tester.tap(find.byKey(const Key('save')));
    await settle(tester);
    final saved = (await TxnRepo(db).byType(TxnType.expense)).firstWhere((t) => t.total == 500);
    expect(saved.category, 'Rent');
    final doc = await TxnRepo(db).load(saved.id);
    expect(doc!.lines.single.rate, 500);
    await db.close();
  });

  testWidgets('items on a phone: empty, add, listed, low stock filter', (tester) async {
    final db = memoryDb();
    await SettingsRepo(db).set('business.gstin', '27AAPFU0939F1ZV');
    await pumpPhone(tester, db, const ItemListScreen());
    expect(find.text('Add your first item'), findsOneWidget);
    expect(find.text('New item'), findsOneWidget);

    await tester.tap(find.text('New item'));
    await tester.pumpAndSettle();
    expect(find.byType(ItemFormScreen), findsOneWidget);
    expect(find.byType(PhoneFormScaffold), findsOneWidget);

    // Saving without a name shows the error and stays.
    await tester.tap(find.byKey(const Key('item-save')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('item-name')), 'Basmati rice 5 kg');
    await tester.enterText(find.byKey(const Key('item-sale-price')), '590');
    await tapKey(tester, 'item-gst');
    await pick(tester, '5%');
    await tester.enterText(find.byKey(const Key('item-opening')), '3');
    await tester.enterText(find.byKey(const Key('item-low')), '5');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('item-save')));
    await settle(tester);

    final item = (await ItemRepo(db).all()).single;
    expect(item.salePrice, 590);
    expect(item.taxRate, 5);
    expect(item.openingStock, 3);
    expect(find.text('Basmati rice 5 kg'), findsOneWidget);
    expect(find.text('Low stock'), findsWidgets); // summary label and the row's chip
    expect(find.byType(StatusChip), findsOneWidget);

    await ItemRepo(db).save(ItemsCompanion.insert(name: 'Fitting charges', itemType: const Value('service')));
    await settle(tester);
    expect(find.byType(PhoneListRow), findsNWidgets(2));
    expect(find.text('Service'), findsOneWidget);
    await tapKey(tester, 'items-filter');
    await pick(tester, 'Low stock');
    expect(find.byType(PhoneListRow), findsOneWidget);
    expect(tester.takeException(), isNull);
    await db.close();
  });

  testWidgets('item detail on a phone: header, actions, adjust stock', (tester) async {
    final db = memoryDb();
    final id = await ItemRepo(db).save(ItemsCompanion.insert(
      name: 'Sugar 1 kg',
      salePrice: const Value(50),
      purchasePrice: const Value(40),
      openingStock: const Value(10),
      lowStockAlert: const Value(5),
      unit: const Value('KGS'),
    ));
    await pumpPhone(tester, db, ItemDetailScreen(itemId: id));
    expect(find.text('Sugar 1 kg'), findsOneWidget);
    expect(find.byType(ActionStrip), findsOneWidget);
    expect(find.text('10 KGS'), findsWidgets);
    expect(find.text('Opening stock'), findsWidgets);

    await tester.tap(find.text('Adjust stock'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('adjust-qty')), '4');
    await tester.pumpAndSettle();
    expect(find.text('New stock'), findsOneWidget);
    await tester.tap(find.textContaining('Add 4'));
    await settle(tester);

    final adj = await ItemRepo(db).adjustments(id);
    expect(adj.single.qty, 4);
    expect(find.text('14 KGS'), findsWidgets);
    expect(tester.takeException(), isNull);
    await db.close();
  });
}
