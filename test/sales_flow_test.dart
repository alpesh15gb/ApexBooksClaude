import 'package:apexbooks/core/theme.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/sales/sales_home.dart';
import 'package:apexbooks/features/sales/sales_logic.dart';
import 'package:apexbooks/features/transactions/doc_draft.dart';
import 'package:apexbooks/features/transactions/txn_detail_screen.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

AppDatabase memoryDb() =>
    AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));

final today = DateTime(2026, 12, 10);

/// Seeds a business in Maharashtra, one customer in Karnataka, one item and
/// two invoices: INV1 unpaid and overdue, INV2 paid in full today.
Future<({int party, int item, int inv1, int inv2})> seed(AppDatabase db) async {
  await db.batch((b) => b.insertAll(db.appSettings, [
        AppSettingsCompanion.insert(key: 'business.name', value: 'Shree Traders'),
        AppSettingsCompanion.insert(key: 'business.stateCode', value: '27'),
        AppSettingsCompanion.insert(key: 'business.gstin', value: '27AAPFU0939F1ZV'),
      ]));
  final party = await PartyRepo(db).save(PartiesCompanion.insert(
      name: 'Kaveri Stores', phone: const Value('9876543210'), stateCode: const Value('29')));
  final item = await ItemRepo(db).save(ItemsCompanion.insert(
      name: 'Steel bottle', salePrice: const Value(500), taxRate: const Value(18), unit: const Value('NOS')));
  final p = (await PartyRepo(db).byId(party))!;
  final it = (await ItemRepo(db).byId(item))!;
  final repo = TxnRepo(db);

  Future<int> invoice(int number, DateTime date, double paidShare, {DateTime? due}) {
    final lines = [LineDraft.fromItem(it, salePrice: true, qty: 2)];
    final totals = totalsFor(lines, interState: true, roundOff: true);
    return repo.save(
      docCompanion(
        type: TxnType.saleInvoice,
        prefix: 'INV',
        number: number,
        refNo: '',
        date: date,
        dueDate: due,
        party: p,
        partyName: '',
        placeOfSupply: '29',
        interState: true,
        totals: totals,
        paid: totals.total * paidShare,
        paymentMode: 'Cash',
        notes: '',
        terms: '',
      ),
      [for (final l in lines) l.toCompanion(true)],
    );
  }

  final inv1 = await invoice(1, DateTime(2026, 11, 1), 0, due: DateTime(2026, 11, 15));
  final inv2 = await invoice(2, today, 1);
  return (party: party, item: item, inv1: inv1, inv2: inv2);
}

Future<void> pumpScreen(WidgetTester tester, AppDatabase db, Widget screen, {Size? size}) async {
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }
  await tester.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: MaterialApp(theme: AppTheme.light(), home: screen),
  ));
  await tester.pumpAndSettle();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  group('sales logic', () {
    test('status, filters, grouping and summary follow the books', () async {
      final db = memoryDb();
      final ids = await seed(db);
      final txns = await db.select(db.txns).get();
      final inv1 = txns.firstWhere((t) => t.id == ids.inv1);
      final inv2 = txns.firstWhere((t) => t.id == ids.inv2);
      // 2 x 500 + 18% IGST = 1180.
      expect(inv1.total, 1180);
      final dues = {inv1.id: 1180.0, inv2.id: 0.0};

      expect(docStatus(inv1, 1180, today: today), DocStatus.overdue);
      expect(docStatus(inv2, 0, today: today), DocStatus.paid);

      List<int> pick(StatusFilter f) => filterDocs(txns,
              type: TxnType.saleInvoice, status: f, query: '', dues: dues, today: today)
          .map((t) => t.id)
          .toList();
      expect(pick(StatusFilter.all), unorderedEquals([inv1.id, inv2.id]));
      expect(pick(StatusFilter.unpaid), [inv1.id]);
      expect(pick(StatusFilter.overdue), [inv1.id]);
      expect(pick(StatusFilter.paid), [inv2.id]);
      expect(
          filterDocs(txns, type: TxnType.saleInvoice, status: StatusFilter.all, query: 'INV2', dues: dues)
              .map((t) => t.id),
          [inv2.id]);

      final groups = groupByDate([inv2, inv1], today: today);
      expect(groups.first.label, 'Today');
      expect(groups.length, 2);

      final sum = docSummary(txns, TxnType.saleInvoice, dues, today: today);
      expect(sum.thisMonth, 1180);
      expect(sum.unpaid, 1180);
      expect(sum.overdue, 1180);
      expect(sum.overdueCount, 1);

      expect(recentPartyIds(txns, TxnSide.sale), [ids.party]);
      final lines = await db.select(db.txnLines).get();
      expect(recentItemIds(txns, lines, TxnSide.sale), [ids.item]);

      expect(dueSentence(inv1, 1180, today: today), contains('Overdue'));
      expect(dueSentence(inv2, 0, today: today), 'Paid in full');
      expect(dueDateFor(DateTime(2026, 12, 1), 30), DateTime(2026, 12, 31));
      expect(dueDateFor(DateTime(2026, 12, 1), 0), isNull);
      await db.close();
    });
  });

  group('sales screens', () {
    testWidgets('sales hub lists invoices with status and filters by chip', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(tester, db, const SalesHome(), size: const Size(800, 1600));
      expect(find.text('Sales'), findsWidgets);
      expect(find.textContaining('INV1'), findsWidgets);
      expect(find.textContaining('INV2'), findsWidgets);
      expect(find.text('Kaveri Stores'), findsWidgets);

      await tester.tap(find.text('Paid').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('INV1'), findsNothing);
      expect(find.textContaining('INV2'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });

    testWidgets('wide sales hub shows the list and a preview side by side', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(tester, db, const SalesHome(), size: const Size(1400, 900));
      expect(find.text('Pick a document'), findsOneWidget);
      await tester.tap(find.textContaining('INV1').first);
      await tester.pumpAndSettle();
      expect(find.text('Pick a document'), findsNothing);
      expect(find.text('Kaveri Stores'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });

    testWidgets('document detail shows amount, tax split and actions', (tester) async {
      final db = memoryDb();
      final ids = await seed(db);
      await pumpScreen(tester, db, TxnDetailScreen(txnId: ids.inv1), size: const Size(800, 2400));
      expect(find.textContaining('INV1'), findsWidgets);
      expect(find.textContaining('IGST'), findsWidgets);
      expect(find.text('Kaveri Stores'), findsWidgets);
      expect(find.textContaining('Record payment'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });

    testWidgets('new invoice: pick a recent customer, quick add an item, see live total', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(tester, db, const TxnFormScreen(type: TxnType.saleInvoice),
          size: const Size(800, 1600));
      expect(find.text('New sale invoice'), findsNothing); // title uses the short label
      expect(find.textContaining('Search or add a customer'), findsOneWidget);
      expect(find.text('Add items'), findsWidgets);

      // Recent customer chip.
      await tester.tap(find.widgetWithText(ActionChip, 'Kaveri Stores'));
      await tester.pumpAndSettle();
      expect(find.text('IGST'), findsWidgets); // Karnataka customer, Maharashtra business

      // Quick add the recent item; 1 x 500 + 18% = 590.
      await tester.tap(find.widgetWithText(ActionChip, 'Steel bottle'));
      await tester.pumpAndSettle();
      expect(find.text('1. Steel bottle'), findsOneWidget);
      expect(find.textContaining('590'), findsWidgets);

      // Stepper doubles the line.
      await tester.tap(find.byTooltip('More').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('1,180'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });
  });
}
