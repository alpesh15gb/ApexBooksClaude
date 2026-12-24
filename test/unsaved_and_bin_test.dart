// Unsaved work, line order, businesses without a GSTIN, the recycle bin and
// the lighter loading of the books.
import 'dart:convert';

import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/cashbank/cash_bank_screen.dart';
import 'package:apexbooks/features/items/item_form_screen.dart';
import 'package:apexbooks/features/nav.dart';
import 'package:apexbooks/features/reports/business_reports.dart';
import 'package:apexbooks/features/sales/sales_home.dart';
import 'package:apexbooks/features/sales/sales_logic.dart';
import 'package:apexbooks/features/settings/settings_screen.dart';
import 'package:apexbooks/features/transactions/doc_draft.dart';
import 'package:apexbooks/features/transactions/recycle_bin_screen.dart';
import 'package:apexbooks/features/transactions/taxed_docs_screen.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:apexbooks/widgets/period.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_flow_test.dart' show memoryDb, pumpScreen, seed;

const phone = Size(360, 800);
const desk = Size(1400, 1000);

Future<void> close(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await db.close();
}

Future<void> unregister(AppDatabase db) => SettingsRepo(db).setMany({'business.gstin': ''});

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  group('unsaved work', () {
    testWidgets('leaving a form that was filled in asks first', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(tester, db, const SalesHome(), size: phone);
      push(tester.element(find.byType(SalesHome)), const TxnFormScreen(type: TxnType.saleInvoice));
      await tester.pumpAndSettle();

      // Nothing entered: closes at once.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TxnFormScreen), findsNothing);

      push(tester.element(find.byType(SalesHome)), const TxnFormScreen(type: TxnType.saleInvoice));
      await tester.pumpAndSettle();
      final note = find.byKey(const Key('add-note'));
      await tester.dragUntilVisible(note, find.byType(ListView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(note);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('doc-notes')), 'Deliver on Monday');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Deliver on Monday'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.byType(TxnFormScreen), findsNothing);
      await close(tester, db);
    });
  });

  group('line order', () {
    test('a line moves to the place asked for and survives being kept as a draft', () {
      final lines = [for (final n in ['A', 'B', 'C', 'D']) LineDraft(name: n, qty: 1, rate: 10)];
      moveLine(lines, 0, 2);
      expect(lines.map((l) => l.name), ['B', 'C', 'A', 'D']);
      moveLine(lines, 3, 0);
      expect(lines.map((l) => l.name), ['D', 'B', 'C', 'A']);
      final back = [
        for (final l in lines) LineDraft.fromJson(jsonDecode(jsonEncode(l.toJson())) as Map<String, dynamic>),
      ];
      expect(back.map((l) => l.name), ['D', 'B', 'C', 'A']);
    });

    testWidgets('moving a line on a phone changes the saved order', (tester) async {
      final db = memoryDb();
      final ids = await seed(db);
      final repo = TxnRepo(db);
      final doc = (await repo.load(ids.inv1))!;
      final l = doc.lines.single;
      await repo.save(doc.txn.toCompanion(true), [
        for (final (i, n) in ['First', 'Second'].indexed)
          l.toCompanion(true).copyWith(id: const Value.absent(), name: Value(n), sortOrder: Value(i)),
      ]);
      await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleInvoice, convertFromIdForCopy: ids.inv1), size: const Size(360, 2000));
      final handle = find.byKey(const ValueKey('move-line-0'));
      await tester.tap(handle);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move down'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      // The seeded item has no stock left, which the form asks about.
      await tester.tap(find.text('Save anyway'));
      await tester.pumpAndSettle();
      final copy = (await db.select(db.txns).get()).last;
      expect(copy.id, isNot(ids.inv2));
      expect([for (final x in (await repo.load(copy.id))!.lines) x.name], ['Second', 'First']);
      await close(tester, db);
    });
  });

  group('without a GSTIN', () {
    testWidgets('the invoice and item forms say nothing about GST', (tester) async {
      for (final size in [phone, desk]) {
        final db = memoryDb();
        await seed(db);
        await unregister(db);
        for (final screen in const [TxnFormScreen(type: TxnType.saleInvoice), ItemFormScreen()]) {
          await pumpScreen(tester, db, screen, size: size);
          for (final word in ['GST', 'HSN', 'Place of supply', 'Tax']) {
            expect(find.textContaining(word), findsNothing, reason: '$word in ${screen.runtimeType} at $size');
          }
          await tester.pumpWidget(const SizedBox());
        }
        await db.close();
      }
    });

    testWidgets('settings offer to register and list documents that charged GST', (tester) async {
      final db = memoryDb();
      await seed(db);
      await unregister(db);
      await pumpScreen(tester, db, const SettingsScreen(), size: const Size(800, 3000));
      expect(find.byKey(const Key('add-gstin')), findsOneWidget);
      await tester.tap(find.byKey(const Key('taxed-docs')));
      await tester.pumpAndSettle();
      expect(find.byType(TaxedDocsScreen), findsOneWidget);
      expect(find.textContaining('INV1'), findsOneWidget);
      expect(find.textContaining('INV2'), findsOneWidget);
      await close(tester, db);
    });

    testWidgets('a registered business sees neither', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(tester, db, const SettingsScreen(), size: const Size(800, 3000));
      expect(find.byKey(const Key('add-gstin')), findsNothing);
      expect(find.byKey(const Key('taxed-docs')), findsNothing);
      await close(tester, db);
    });
  });

  group('recycle bin', () {
    testWidgets('restores one document and empties the rest for good', (tester) async {
      final db = memoryDb();
      final ids = await seed(db);
      final repo = TxnRepo(db);
      await repo.delete(ids.inv1);
      await repo.delete(ids.inv2);
      await pumpScreen(tester, db, const RecycleBinScreen(), size: phone);
      await tester.tap(find.byKey(Key('restore-${ids.inv1}')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('bin-${ids.inv1}')), findsNothing);
      expect((await repo.load(ids.inv1))!.txn.status, 'active');

      await tester.tap(find.byKey(const Key('empty-bin')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete 1 document'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing here'), findsOneWidget);
      expect(await repo.load(ids.inv2), isNull);
      await close(tester, db);
    });
  });

  testWidgets('an account below zero says how to put it right', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const CashBankScreen(), size: phone);
    expect(find.byKey(const Key('below-zero')), findsNothing);
    final cash = (await AccountRepo(db).all()).first;
    await (db.update(db.accounts)..where((a) => a.id.equals(cash.id)))
        .write(const AccountsCompanion(openingBalance: Value(-5000)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('below-zero')), findsOneWidget);
    await close(tester, db);
  });

  test('charts stop at this month unless something is dated later', () async {
    final db = memoryDb();
    await seed(db);
    final docs = await db.select(db.txns).get();
    final now = DateTime.now();
    final year = Period(PeriodPreset.custom, DateTime(now.year, now.month - 3), DateTime(now.year, now.month + 6, 0));
    expect(trendPoints(docs, year, (t) => t.total), hasLength(4));
    final later = docs.first.copyWith(date: DateTime(now.year, now.month + 2, 3));
    expect(trendPoints([later], year, (t) => t.total), hasLength(6));
    await db.close();
  });

  group('loading', () {
    test('a changed setting does not reload the books, a changed document does', () async {
      final db = memoryDb();
      final ids = await seed(db);
      final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
      var loads = 0;
      c.listen(snapshotProvider, (_, n) {
        if (n.hasValue && !n.isLoading) loads++;
      });
      await c.read(snapshotProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final before = loads;
      await SettingsRepo(db).setMany({'app.creditDays': '15'});
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(loads, before);
      expect((await c.read(prefsProvider.future)).creditDays, 15);
      await TxnRepo(db).delete(ids.inv1);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(loads, greaterThan(before));
      c.dispose();
      await db.close();
    });

    test('recent items and this month\'s lines leave out binned documents', () async {
      final db = memoryDb();
      final ids = await seed(db);
      final repo = TxnRepo(db);
      final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
      expect(await c.read(recentItemsProvider(TxnSide.sale).future), [ids.item]);
      expect(await c.read(recentItemsProvider(TxnSide.purchase).future), isEmpty);
      expect(await repo.linesSince(DateTime(2026, 12)), hasLength(1));
      await repo.delete(ids.inv2);
      expect(await repo.linesSince(DateTime(2026, 12)), isEmpty);
      c.dispose();
      await db.close();
    });
  });
}
