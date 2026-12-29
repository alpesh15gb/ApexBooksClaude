import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'doc_form_test.dart' show stocked;
import 'sales_flow_test.dart' show memoryDb, pumpScreen;

void main() {
  FadeSlideIn.enabled = false;
  const computer = TargetPlatformVariant({TargetPlatform.windows});

  /// The key of the text box that has the cursor.
  Key? focused() {
    final at = FocusManager.instance.primaryFocus?.context;
    return at?.findAncestorWidgetOfExactType<TextField>()?.key;
  }

  Future<void> type(WidgetTester t, String text) async {
    t.testTextInput.enterText(text);
    await t.pumpAndSettle();
  }

  Future<void> enter(WidgetTester t) async {
    await t.testTextInput.receiveAction(TextInputAction.next);
    await t.pumpAndSettle();
  }

  testWidgets('a bill is made without the mouse', (t) async {
    final db = memoryDb();
    final ids = await stocked(db);
    await pumpScreen(t, db, const TxnFormScreen(type: TxnType.saleInvoice), size: const Size(1366, 768));
    expect(focused(), const Key('party-field'));
    await type(t, 'kav');
    await enter(t);
    expect(focused(), const ValueKey('item-0'));
    await type(t, 'steel');
    await enter(t);
    expect(focused(), const ValueKey('qty-0'));
    await type(t, '3');
    await enter(t);
    expect(focused(), const ValueKey('price-0'), reason: 'past the unit');
    await type(t, '450');
    await enter(t);
    expect(focused(), const ValueKey('item-1'));
    await enter(t);
    expect(focused(), const Key('paid-amount'), reason: 'nothing more to add');
    await type(t, '100');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    final all = await db.select(db.txns).get();
    final made = all.reduce((a, b) => a.id > b.id ? a : b);
    expect((made.partyId, made.taxable, made.paid), (ids.party, 1350, 100));
    final lines = await db.select(db.txnLines).get();
    expect(lines.where((l) => l.txnId == made.id).length, 1);
  }, variant: computer);

  testWidgets('Ctrl Enter saves and starts the next bill', (t) async {
    final db = memoryDb();
    await stocked(db);
    final before = (await db.select(db.txns).get()).length;
    await pumpScreen(t, db, const TxnFormScreen(type: TxnType.saleInvoice), size: const Size(1366, 768));
    await type(t, 'kav');
    await enter(t);
    await type(t, 'steel');
    await enter(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect((await db.select(db.txns).get()).length, before + 1);
    expect(find.byType(TxnFormScreen), findsOneWidget);
    expect(focused(), const Key('party-field'));
    await t.pump(const Duration(seconds: 10));
  }, variant: computer);

  testWidgets('a phone or tablet does not open the keyboard by itself', (t) async {
    final db = memoryDb();
    await stocked(db);
    await pumpScreen(t, db, const TxnFormScreen(type: TxnType.saleInvoice), size: const Size(1366, 768));
    expect(focused(), isNull);
  });
}
