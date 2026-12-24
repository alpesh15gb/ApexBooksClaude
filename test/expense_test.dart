import 'dart:io';

import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/insights.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/purchases/bill_attachments.dart';
import 'package:apexbooks/features/purchases/purchases_home.dart';
import 'package:apexbooks/features/purchases/purchase_logic.dart';
import 'package:apexbooks/features/transactions/expense_form_screen.dart';
import 'package:apexbooks/features/transactions/txn_detail_screen.dart';
import 'package:apexbooks/ui/ui.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'purchases_phone_test.dart' show pick, pumpPhone, settle, tapKey;
import 'sales_flow_test.dart' show memoryDb, pumpScreen;

const _gstin = '27AAPFU0939F1ZV';

/// A registered shop with one supplier.
Future<int> _shop(AppDatabase db, {String supplierGstin = ''}) async {
  await SettingsRepo(db).setMany({'business.gstin': _gstin, 'business.stateCode': '27'});
  await db.cashAccountId();
  return PartyRepo(db).save(PartiesCompanion.insert(
      name: 'Gupta Wholesale', partyType: const Value('supplier'), gstin: Value(supplierGstin)));
}

class _FailingRepo extends TxnRepo {
  _FailingRepo(super.db);
  @override
  Future<int> save(TxnsCompanion txn, List<TxnLinesCompanion> lines, {int? convertedFromId, List<SettleLink>? settles}) =>
      throw StateError('disk full');
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;
  // No files, and no waiting for the real app folder.
  BillAttachments.rootDir = () async => Directory('no-such-folder');

  test('an unpaid expense is owed to the supplier until a payment settles it', () async {
    final db = memoryDb();
    final supplier = await _shop(db);
    final cash = await db.cashAccountId();
    final repo = TxnRepo(db);
    final id = await repo.save(
        TxnsCompanion.insert(
            type: TxnType.expense.name, date: DateTime(2026, 12, 1), partyId: Value(supplier), total: const Value(500)),
        const []);
    // An imported expense whose paid amount was never filled in is still paid.
    await repo.save(
        TxnsCompanion.insert(
            type: TxnType.expense.name,
            date: DateTime(2026, 12, 1),
            partyId: Value(supplier),
            accountId: Value(cash),
            total: const Value(70)),
        const []);
    final parties = await PartyRepo(db).all();
    final accounts = await AccountRepo(db).all();
    var txns = await repo.all();
    final expense = txns.firstWhere((t) => t.id == id);
    expect(isUnpaidExpense(expense), isTrue);
    expect(partyBalances(parties, txns)[supplier], -500);
    expect(accountBalances(accounts, txns)[cash], -70);
    expect(cashEffect(expense), 0);
    expect(documentDues(parties, txns)[id], 500);
    expect(partyLedger(parties.single, txns).last.balance, -500);

    await repo.save(
        TxnsCompanion.insert(
            type: TxnType.paymentOut.name,
            date: DateTime(2026, 12, 5),
            partyId: Value(supplier),
            accountId: Value(cash),
            total: const Value(500)),
        const [],
        settles: [(docId: id, amount: 500)]);
    txns = await repo.all();
    expect(partyBalances(parties, txns)[supplier], 0);
    expect(accountBalances(accounts, txns)[cash], -570);
    expect(documentDues(parties, txns)[id], 500);
    expect(documentDues(parties, txns, await repo.settlements())[id], 0);
    expect(matchesFilter(expense, PurchaseFilter.paid, 0), isTrue);
    await db.close();
  });

  testWidgets('phone: an expense saved as not paid yet, with its bill number', (tester) async {
    final db = memoryDb();
    await _shop(db);
    await pumpPhone(tester, db, const ExpenseFormScreen(type: TxnType.expense));
    await tapKey(tester, 'expense-category');
    await pick(tester, 'Rent');
    await tester.enterText(find.byKey(const Key('expense-amount')), '500');
    await tester.enterText(find.byKey(const Key('expense-ref-no')), 'R/12');
    await tapKey(tester, 'payment-account');
    await pick(tester, 'Not paid yet');
    expect(find.text('Amount owed'), findsOneWidget);

    // It can't be owed to nobody.
    await tester.tap(find.byKey(const Key('save')));
    await settle(tester);
    expect(find.text('Pick who you owe this to'), findsOneWidget);
    await tapKey(tester, 'expense-party');
    await tester.tap(find.text('Gupta Wholesale').last);
    await settle(tester);
    await tester.tap(find.byKey(const Key('save')));
    await settle(tester);

    final t = (await TxnRepo(db).byType(TxnType.expense)).single;
    expect((t.refNo, t.paid, t.accountId, t.partyName), ('R/12', 0, null, 'Gupta Wholesale'));
    expect(isUnpaidExpense(t), isTrue);

    await tester.pumpWidget(const SizedBox());
    await pumpPhone(tester, db, TxnDetailScreen(txnId: t.id));
    expect(find.text('Pay'), findsOneWidget);
    expect(find.text('Still to pay'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());

    // Opening it again keeps it unpaid.
    await pumpPhone(tester, db, ExpenseFormScreen(type: TxnType.expense, editId: t.id));
    expect(find.text('Not paid yet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await pumpPhone(tester, db, const PurchasesHome(initialTab: PurchaseTab.expenses));
    expect(find.text('Unpaid'), findsOneWidget);
    await tapKey(tester, 'expense-category-filter');
    await pick(tester, 'Not paid yet');
    expect(find.byType(PhoneListRow), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  for (final wide in [false, true]) {
    testWidgets('credit is promised only with a GSTIN, ${wide ? 'desktop' : 'phone'}', (tester) async {
      final db = memoryDb();
      final supplier = await _shop(db, supplierGstin: _gstin);
      Future<int> expense(int? party) => TxnRepo(db).save(
          TxnsCompanion.insert(
              type: TxnType.expense.name,
              date: DateTime.now(),
              partyId: Value(party),
              partyName: Value(party == null ? '' : 'Gupta Wholesale'),
              category: const Value('Rent'),
              accountId: const Value(1),
              taxable: const Value(1000),
              cgst: const Value(90),
              sgst: const Value(90),
              paid: const Value(1180),
              total: const Value(1180)),
          const []);
      final without = await expense(null), withGstin = await expense(supplier);
      Future<void> open(int id) async {
        final form = ExpenseFormScreen(key: ValueKey(id), type: TxnType.expense, editId: id);
        wide ? await pumpScreen(tester, db, form, size: const Size(1280, 900)) : await pumpPhone(tester, db, form);
        for (var i = 0; i < 20 && find.text('Save').evaluate().isEmpty; i++) {
          await settle(tester);
        }
      }

      await open(without);
      expect(find.text('Pick a supplier with a GSTIN to claim this'), findsOneWidget);
      expect(find.textContaining('You can claim'), findsNothing);
      await open(withGstin);
      expect(find.text('You can claim ₹180.00 as input tax'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });

    testWidgets('new other income has no GST, old entries keep theirs, ${wide ? 'desktop' : 'phone'}',
        (tester) async {
      final db = memoryDb();
      await _shop(db);
      Future<void> open(Widget form) async {
        wide ? await pumpScreen(tester, db, form, size: const Size(1280, 900)) : await pumpPhone(tester, db, form);
        for (var i = 0; i < 20 && find.text('Save').evaluate().isEmpty; i++) {
          await settle(tester);
        }
      }

      await open(const ExpenseFormScreen(type: TxnType.otherIncome));
      expect(find.byKey(const Key('expense-gst')), findsNothing);
      expect(find.text('Sold goods or services with GST? Make a sale invoice instead'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      final id = await TxnRepo(db).save(
          TxnsCompanion.insert(
              type: TxnType.otherIncome.name,
              date: DateTime.now(),
              category: const Value('Commission'),
              refNo: const Value('C1'),
              accountId: const Value(1),
              taxable: const Value(1000),
              cgst: const Value(90),
              sgst: const Value(90),
              paid: const Value(1180),
              total: const Value(1180)),
          const []);
      await open(ExpenseFormScreen(type: TxnType.otherIncome, editId: id));
      expect(find.byKey(const Key('expense-gst')), findsOneWidget);
      expect(find.textContaining('You can claim'), findsNothing);
      await tester.tap(find.text('Save').last);
      await settle(tester);
      final t = (await TxnRepo(db).load(id))!.txn;
      expect((t.taxable, t.cgst, t.sgst, t.total, t.refNo), (1000, 90, 90, 1180, 'C1'));
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });
  }

  testWidgets('a failed save says so and Save works again', (tester) async {
    final db = memoryDb();
    await _shop(db);
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        txnRepoProvider.overrideWithValue(_FailingRepo(db)),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: const ExpenseFormScreen(type: TxnType.expense)),
    ));
    await settle(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Rent'));
    await tester.enterText(find.byKey(const Key('expense-amount')), '100');
    await settle(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Save').last);
      await settle(tester);
      expect(find.textContaining('Could not save'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byKey(const Key('expense-amount')))).clearSnackBars();
      await settle(tester);
      expect(find.textContaining('Could not save'), findsNothing);
    }
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });
}
