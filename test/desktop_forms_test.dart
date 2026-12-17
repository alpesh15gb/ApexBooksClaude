import 'dart:ui' show Tristate;

import 'package:apexbooks/app/shell.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/home/dashboard_screen.dart';
import 'package:apexbooks/features/nav.dart';
import 'package:apexbooks/features/settings/settings_screen.dart';
import 'package:apexbooks/features/transactions/payment_form_screen.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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
}
