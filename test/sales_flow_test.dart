import 'package:apexbooks/core/theme.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/sales/sales_home.dart';
import 'package:apexbooks/features/sales/sales_logic.dart';
import 'package:apexbooks/features/transactions/doc_draft.dart';
import 'package:apexbooks/features/transactions/payment_form_screen.dart';
import 'package:apexbooks/features/transactions/transfer_form_screen.dart';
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
    testWidgets('sales hub lists invoices with status and filters them', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(tester, db, const SalesHome(), size: const Size(800, 1600));
      expect(find.text('Sales'), findsWidgets);
      expect(find.textContaining('INV1'), findsWidgets);
      expect(find.textContaining('INV2'), findsWidgets);
      expect(find.text('Kaveri Stores'), findsWidgets);

      // Below 840 px the status filter is one "All invoices ▾" button.
      await tester.tap(find.byKey(const Key('doc-status-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paid').last);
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
      // The newest document is open from the start.
      expect(find.text('Pick a document'), findsNothing);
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
      // Phone width: the action strip says "Record payment".
      expect(find.text('Record payment'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });

    testWidgets('new invoice on desktop: type a customer, fill the grid, save', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(tester, db, const TxnFormScreen(type: TxnType.saleInvoice),
          size: const Size(1400, 1000));
      expect(find.text('Sale'), findsWidgets);
      expect(find.text('Customer *'), findsOneWidget);
      expect(find.byKey(const Key('credit-cash')), findsOneWidget);
      expect(find.byKey(const Key('add-row')), findsOneWidget);

      // Type ahead picks the customer; Karnataka customer, Maharashtra business.
      await tester.enterText(find.byKey(const Key('party-field')), 'Kav');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kaveri Stores').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('IGST'), findsWidgets);
      expect(find.text('9876543210'), findsOneWidget);

      // Type in the first row and pick the item: 1 x 500 + 18% = 590.
      await tester.enterText(find.byKey(const ValueKey('item-0')), 'Steel');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Steel bottle').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('590'), findsWidgets);

      // Two of them.
      await tester.enterText(find.byKey(const ValueKey('qty-0')), '2');
      await tester.pumpAndSettle();
      expect(find.textContaining('1,180'), findsWidgets);

      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();
      // The seeded invoices already sold more bottles than were stocked.
      expect(find.text('Not enough stock'), findsOneWidget);
      await tester.tap(find.text('Save anyway'));
      await tester.pumpAndSettle();
      final txns = await db.select(db.txns).get();
      final saved = txns.firstWhere((t) => t.number == 3);
      expect(saved.total, 1180);
      expect(saved.igst, 180);
      expect(saved.paid, 0);
      expect(find.byType(TxnDetailScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });

    testWidgets('cash sale on desktop saves without a customer, fully received', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(tester, db, const TxnFormScreen(type: TxnType.saleInvoice),
          size: const Size(1400, 1000));
      await tester.tap(find.byKey(const Key('credit-cash')));
      await tester.pumpAndSettle();
      expect(find.text('Billing name'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('item-0')), 'Delivery charge');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('price-0')), '100');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();
      final saved = (await db.select(db.txns).get()).firstWhere((t) => t.number == 3);
      expect(saved.partyId, isNull);
      expect(saved.partyName, 'Cash sale');
      expect(saved.total, saved.paid);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });

    testWidgets('new invoice on a phone uses item cards', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(tester, db, const TxnFormScreen(type: TxnType.saleInvoice),
          size: const Size(400, 900));
      expect(find.text('Customer *'), findsOneWidget);
      expect(find.byKey(const Key('add-items')), findsOneWidget);
      expect(find.byKey(const Key('add-row')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });

    testWidgets('payment in on desktop: pick the customer, settle the oldest invoice', (tester) async {
      final db = memoryDb();
      await seed(db);
      await pumpScreen(tester, db, const PaymentFormScreen(type: TxnType.paymentIn),
          size: const Size(1400, 1000));
      expect(find.text('Payment-In'), findsWidgets);
      await tester.enterText(find.byKey(const Key('party-field')), 'Kav');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kaveri Stores').last);
      await tester.pumpAndSettle();
      expect(find.text('How this settles'), findsOneWidget);
      await tester.tap(find.textContaining('Full due').first);
      await tester.pumpAndSettle();
      expect(find.text('Cleared'), findsOneWidget);
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();
      final pay = (await db.select(db.txns).get()).firstWhere((t) => t.type == 'paymentIn');
      expect(pay.total, 1180);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });

    testWidgets('transfer on desktop moves cash into the bank', (tester) async {
      final db = memoryDb();
      await seed(db);
      final cash = await db.cashAccountId();
      final bank = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'HDFC Current'));
      await pumpScreen(tester, db, const TransferFormScreen(), size: const Size(1400, 1000));
      expect(find.text('Transfer'), findsWidgets);
      expect(find.text('HDFC Current'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('transfer-amount')), '500');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Deposit').last);
      await tester.pumpAndSettle();
      final t = (await db.select(db.txns).get()).firstWhere((t) => t.type == 'transfer');
      expect(t.total, 500);
      expect(t.accountId, cash);
      expect(t.toAccountId, bank);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });
  });
}
