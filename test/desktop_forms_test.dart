import 'dart:ui' show Tristate;

import 'package:apexbooks/app/sections.dart';
import 'package:apexbooks/app/shell.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/home/dashboard_screen.dart';
import 'package:apexbooks/features/nav.dart';
import 'package:apexbooks/features/settings/settings_screen.dart';
import 'package:apexbooks/features/transactions/doc_form/doc_frame.dart';
import 'package:apexbooks/features/transactions/payment_form_screen.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_flow_test.dart' show memoryDb, pumpScreen, seed;

Future<void> close(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await db.close();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  // The content pane is 1032 wide in a 1280 window and 890 in a 970 one.
  for (final width in [1032.0, 890.0]) {
    testWidgets('the item grid fits a ${width.round()} px pane', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(tester, db, const TxnFormScreen(type: TxnType.saleInvoice), size: Size(width, 1000));
      final amount = tester.getRect(find.byKey(const ValueKey('amount-0')));
      final remove = tester.getRect(find.byTooltip('Remove row 1'));
      expect(amount.right, lessThan(width));
      expect(remove.right, lessThan(width));
      expect(tester.getSize(find.byKey(const ValueKey('item-0'))).width, greaterThan(140));
      expect(tester.takeException(), isNull);
      await close(tester, db);
    });
  }

  testWidgets('clicking the customer box reopens a closed list', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const TxnFormScreen(type: TxnType.saleInvoice), size: const Size(1400, 1000));
    final field = find.byKey(const Key('party-field'));
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.text('Kaveri Stores'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Kaveri Stores'), findsNothing);
    await tester.tap(find.byIcon(Icons.search_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('Kaveri Stores'), findsOneWidget);
    await close(tester, db);
  });

  testWidgets('opening suggestions leaves the text box where it was in the accessibility tree', (tester) async {
    final handle = tester.ensureSemantics();
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const AppShell(), size: const Size(1400, 1000));
    openNewTxn(tester.element(find.byType(DashboardScreen)), TxnType.saleInvoice);
    await tester.pumpAndSettle();
    final box = find.descendant(of: find.byKey(const Key('party-field')), matching: find.byType(EditableText));
    List<int> path() => [
          for (SemanticsNode? n = tester.getSemantics(box); n != null; n = n.parent) n.id,
        ];
    final before = path();
    await tester.tap(box);
    await tester.pumpAndSettle();
    expect(find.text('Kaveri Stores'), findsWidgets);
    expect(path(), before);
    handle.dispose();
    await close(tester, db);
  });

  testWidgets('a saved payment is not counted twice behind the saved sheet', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await pumpScreen(tester, db, PaymentFormScreen(type: TxnType.paymentIn, partyId: ids.party),
        size: const Size(1400, 1000));
    await tester.enterText(find.byKey(const Key('payment-amount')), '700');
    await tester.pumpAndSettle();
    final before = tester.widget<Text>(find.textContaining('After this,')).data;
    expect(before, contains('still owe you'));
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect(find.text('Record another'), findsOneWidget);
    expect(tester.widget<Text>(find.textContaining('After this,')).data, before);
    await close(tester, db);
  });

  testWidgets('a switch that is off limits does not disable the rest of Settings', (tester) async {
    final handle = tester.ensureSemantics();
    final db = memoryDb();
    await seed(db);
    // With a UPI ID but no bank details, only one switch is off limits.
    await db.into(db.appSettings).insert(AppSettingsCompanion.insert(key: 'business.upiId', value: 'shree@okaxis'));
    await pumpScreen(tester, db, const AppShell(), size: const Size(1280, 2400));
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    // Only the switches themselves may be disabled, never a node around others.
    final disabled = <SemanticsNode>[];
    bool visit(SemanticsNode n) {
      if (n.flagsCollection.isEnabled == Tristate.isFalse) disabled.add(n);
      n.visitChildren(visit);
      return true;
    }

    visit(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
    expect(disabled, isNotEmpty);
    for (final n in disabled) {
      expect(n.childrenCount, 0, reason: 'disabled node "${n.label}" has children');
      expect(n.label, isNotEmpty);
    }
    handle.dispose();
    await close(tester, db);
  });

  Future<void> resize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size * tester.view.devicePixelRatio;
    await tester.pumpAndSettle();
  }

  testWidgets('a half-filled invoice survives a narrower window', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const AppShell(), size: const Size(1280, 900));
    openNewTxn(tester.element(find.byType(DashboardScreen)), TxnType.saleInvoice);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ref-no')), 'PO-778');
    await resize(tester, const Size(600, 900));
    expect(find.byType(TxnFormScreen), findsOneWidget);
    expect(find.byKey(const Key('sidebar')), findsNothing);
    expect(find.byKey(const Key('bottom-bar')), findsNothing);
    // On a phone it waits under More details, below the items.
    await tester.dragUntilVisible(find.text('PO-778'), find.byType(ListView).first, const Offset(0, -200));
    expect(find.text('PO-778'), findsOneWidget);
    await resize(tester, const Size(1280, 900));
    expect(find.text('PO-778'), findsOneWidget);
    // Closing it on the narrow window leads to the normal phone layout.
    await resize(tester, const Size(600, 900));
    Navigator.of(tester.element(find.byType(TxnFormScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(TxnFormScreen), findsNothing);
    expect(find.byKey(const Key('bottom-bar')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, db);
  });

  testWidgets('the icon rail shows every section and opens into the sidebar', (tester) async {
    final handle = tester.ensureSemantics();
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const AppShell(), size: const Size(970, 722));
    final rail = tester.getRect(find.descendant(of: find.byKey(const Key('sidebar')), matching: find.byType(ListView)));
    for (final name in ['Home', 'Sales', 'Purchases', 'Cash & Bank', 'Parties', 'Items', 'Reports']) {
      final item = find.descendant(of: find.byKey(const Key('sidebar')), matching: find.byWidgetPredicate((w) => w is Tooltip && w.message == name));
      expect(tester.getRect(item).bottom, lessThanOrEqualTo(rail.bottom), reason: name);
      expect(find.semantics.byLabel(name).evaluate().any((n) => n.flagsCollection.isButton), isTrue, reason: name);
    }
    expect(find.text('Reports'), findsNothing);
    await tester.tap(find.byKey(const Key('sidebar-toggle')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('sidebar')), matching: find.text('Reports')), findsOneWidget);
    expect(tester.takeException(), isNull);
    handle.dispose();
    await close(tester, db);
    // Rows are taller where they are tapped with a finger, and scroll there.
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('a new sale from Settings opens in Sales', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const AppShell(), size: const Size(1280, 900));
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    openNewTxn(tester.element(find.byType(SettingsScreen)), TxnType.saleInvoice);
    await tester.pumpAndSettle();
    expect(find.byType(TxnFormScreen), findsOneWidget);
    expect(ProviderScope.containerOf(tester.element(find.byType(AppShell))).read(sectionProvider), AppSection.sales);
    await close(tester, db);
  });

  testWidgets('messages show above the Save bar', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const AppShell(), size: const Size(1280, 900));
    openNewTxn(tester.element(find.byType(DashboardScreen)), TxnType.saleInvoice);
    await tester.pumpAndSettle();
    // A second tab has its own copy of the bar.
    await tester.tap(find.byTooltip('Open another sale'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Select a customer first'), findsOneWidget);
    expect(tester.getRect(find.text('Select a customer first')).bottom,
        lessThan(tester.getRect(find.byType(DocActionBar)).top));
    // Opening a screen while the message shows must not clash.
    openNewTxn(tester.element(find.byType(TxnFormScreen)), TxnType.expense);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await close(tester, db);
  });

  testWidgets('phone: the Save bar sits above the keyboard, and messages above the bar', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const TxnFormScreen(type: TxnType.saleInvoice), size: const Size(390, 844));
    final save = find.byKey(const Key('save'));
    tester.view.viewInsets = FakeViewPadding(bottom: 300 * tester.view.devicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getRect(save).bottom, lessThanOrEqualTo(844 - 300));
    expect(tester.getRect(save).bottom, greaterThan(844 - 300 - 80));
    await tester.tap(save);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(find.text('Select a customer first')).bottom, lessThan(tester.getRect(save).top));
    await close(tester, db);
  });

  testWidgets('a cash purchase needs no supplier', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const TxnFormScreen(type: TxnType.purchaseBill), size: const Size(1400, 1000));
    await tester.tap(find.byKey(const Key('credit-cash')));
    await tester.pumpAndSettle();
    expect(find.text('Supplier name (optional)'), findsWidgets);
    await tester.enterText(find.byKey(const ValueKey('item-0')), 'Server hosting');
    await tester.enterText(find.byKey(const ValueKey('qty-0')), '1');
    await tester.enterText(find.byKey(const ValueKey('price-0')), '500');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    final bill = (await db.select(db.txns).get()).singleWhere((t) => t.type == 'purchaseBill' && t.partyId == null);
    expect(bill.partyName, 'Cash purchase');
    expect(bill.paid, bill.total);
    expect(bill.total, greaterThan(0));
    await close(tester, db);
  });

  testWidgets('a cash sale keeps the billing name that was typed', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const TxnFormScreen(type: TxnType.saleInvoice), size: const Size(1400, 1000));
    await tester.tap(find.byKey(const Key('credit-cash')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('party-field')), 'Walk-in Anil');
    await tester.enterText(find.byKey(const ValueKey('item-0')), 'Repair');
    await tester.enterText(find.byKey(const ValueKey('qty-0')), '1');
    await tester.enterText(find.byKey(const ValueKey('price-0')), '100');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect((await db.select(db.txns).get()).where((t) => t.partyName == 'Walk-in Anil'), hasLength(1));
    await close(tester, db);
  });
}
