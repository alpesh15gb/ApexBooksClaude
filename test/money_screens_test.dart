// Payments, parties and accounts end to end: paying one invoice, discounts,
// duplicate checks, hidden parties and accounts, unsaved work and reminders.
import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/cashbank/cash_bank_screen.dart';
import 'package:apexbooks/features/parties/money_kit.dart' show QuickChip;
import 'package:apexbooks/features/parties/party_actions.dart';
import 'package:apexbooks/features/parties/party_detail_screen.dart';
import 'package:apexbooks/features/parties/party_form_screen.dart';
import 'package:apexbooks/features/parties/party_list_screen.dart';
import 'package:apexbooks/features/parties/reminders_screen.dart';
import 'package:apexbooks/features/sharing/messages.dart';
import 'package:apexbooks/features/transactions/payment_form_screen.dart';
import 'package:apexbooks/features/transactions/transfer_form_screen.dart';
import 'package:apexbooks/features/transactions/txn_detail_screen.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'parties_phone_test.dart' show done, enter, memoryDb, pumpPhone, seed, tapKey;

const desktop = Size(1400, 1000);

Future<List<Txn>> txnsOf(AppDatabase db, TxnType type) async =>
    [for (final t in await db.select(db.txns).get()) if (t.type == type.name) t]..sort((a, b) => a.date.compareTo(b.date));

Future<Map<int, double>> duesOf(AppDatabase db) async => documentDues(
    await db.select(db.parties).get(), await db.select(db.txns).get(), await db.select(db.settlements).get());

Future<BooksSnapshot> books(AppDatabase db) async {
  final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
  final s = await c.read(snapshotProvider.future);
  c.dispose();
  return s;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  testWidgets('Collect on a newer invoice settles that invoice', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    final invoices = await txnsOf(db, TxnType.saleInvoice);
    await pumpPhone(tester, db, PartyDetailScreen(partyId: ids.customer));
    final collect = find.byKey(ValueKey('collect-${invoices[1].id}'));
    await tester.scrollUntilVisible(collect, 100, scrollable: find.byType(Scrollable).first);
    expect(tester.getSize(collect).height, greaterThanOrEqualTo(48));
    await tester.tap(collect);
    await tester.pumpAndSettle();
    await tapKey(tester, 'payment-save');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final dues = await duesOf(db);
    expect([for (final t in invoices) dues[t.id]], [1000, 0, 300]);

    // Opening the payment again shows the same choice and saving keeps it.
    final pay = (await txnsOf(db, TxnType.paymentIn)).single;
    await tester.pumpWidget(const SizedBox());
    await pumpPhone(tester, db, PaymentFormScreen(type: TxnType.paymentIn, editId: pay.id));
    await tester.scrollUntilVisible(find.byKey(const ValueKey('settle-row-1')), 200,
        scrollable: find.byType(Scrollable).first);
    expect(tester.widget<Checkbox>(find.byKey(const ValueKey('settle-1'))).value, isTrue);
    await tapKey(tester, 'payment-save');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect((await duesOf(db))[invoices[1].id], 0);

    // The invoice lists the payment.
    await tester.pumpWidget(const SizedBox());
    await pumpPhone(tester, db, TxnDetailScreen(txnId: invoices[1].id));
    await tester.scrollUntilVisible(find.text('Payments'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Payment In'), findsWidgets);
    expect(tester.takeException(), isNull);
    await done(tester, db);
  });

  /// Types what goes to open invoice [i].
  Future<void> split(WidgetTester tester, int i, String v) async {
    final f = find.byKey(ValueKey('settle-amount-$i'));
    if (f.evaluate().isEmpty) {
      await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.enterText(f, v);
    await tester.pumpAndSettle();
  }

  String text(WidgetTester tester, String key) =>
      tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;

  for (final phone in [true, false]) {
    testWidgets('exact amounts per invoice, the rest kept and used later, ${phone ? 'phone' : 'desktop'}',
        (tester) async {
      final db = memoryDb();
      final ids = await seed(db);
      final invoices = await txnsOf(db, TxnType.saleInvoice);
      final size = phone ? const Size(360, 780) : desktop;
      Future<void> save() async {
        phone ? await tapKey(tester, 'payment-save') : await tester.tap(find.text('Save').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
      }

      await pumpPhone(tester, db, PaymentFormScreen(type: TxnType.paymentIn, partyId: ids.customer), size: size);
      await tester.enterText(find.byKey(const Key('payment-amount')), '900');
      await tester.pumpAndSettle();
      await split(tester, 0, '250');
      await split(tester, 1, '150');
      expect(text(tester, 'settle-amount-2'), '');
      expect(find.textContaining('₹500.00 is not on any invoice'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await save();
      var s = await books(db);
      expect([for (final t in invoices) s.dues[t.id]], [750, 350, 300]);
      final pay = (await txnsOf(db, TxnType.paymentIn)).single;
      expect((pay.total, s.settled.free[pay.id]), (900, 500));

      // An invoice offers the advance and takes no more than it needs.
      await tester.pumpWidget(const SizedBox());
      await pumpPhone(tester, db, TxnDetailScreen(txnId: invoices[2].id), size: size);
      final use = find.byKey(const Key('use-advance'));
      await tester.scrollUntilVisible(use, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(use);
      await tester.pumpAndSettle();
      expect(find.text('Use advance ₹300.00'), findsOneWidget);
      await tester.tap(use);
      await tester.pumpAndSettle();
      s = await books(db);
      expect([for (final t in invoices) s.dues[t.id]], [750, 350, 0]);
      expect(s.settled.free[pay.id], 200);

      // Opening it again shows the same split, and saving changes nothing.
      await tester.pumpWidget(const SizedBox());
      await pumpPhone(tester, db, PaymentFormScreen(type: TxnType.paymentIn, editId: pay.id), size: size);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('settle-amount-2')), 200,
          scrollable: find.byType(Scrollable).first);
      expect([for (var i = 0; i < 3; i++) text(tester, 'settle-amount-$i')], ['250', '150', '300']);
      phone ? await tapKey(tester, 'payment-save') : await tester.tap(find.text('Save changes').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      s = await books(db);
      expect([for (final t in invoices) s.dues[t.id]], [750, 350, 0]);
      expect(s.settled.free[pay.id], 200);
      await done(tester, db);
    });
  }

  testWidgets('a new bill names the advance that paid it, which can be taken off', (tester) async {
    final db = memoryDb();
    final p = await PartyRepo(db).save(PartiesCompanion.insert(name: 'Asha'));
    final repo = TxnRepo(db);
    Future<int> add(String type, double total, int day, {int? on}) => repo.save(
        TxnsCompanion.insert(
            type: type, number: Value(day), date: DateTime(2026, 11, day), total: Value(total), partyId: Value(p)),
        const [],
        settles: on == null ? null : [(docId: on, amount: 200)]);
    final first = await add('saleInvoice', 200, 1);
    final pay = await add('paymentIn', 700, 2, on: first);
    final bill = await add('saleInvoice', 500, 5);
    // Nothing goes to it by itself.
    expect((await books(db)).dues[bill], 500);
    await repo.useAdvance(bill, [(sourceId: pay, amount: 500)]);
    for (final size in [const Size(360, 2400), desktop]) {
      await pumpPhone(tester, db, TxnDetailScreen(txnId: bill), size: size);
      expect(find.textContaining('settled later'), findsNothing);
      expect(find.text('₹500.00 from Payment In 2'), findsOneWidget);
      expect(find.textContaining('advance from before this invoice'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final off = find.byKey(const Key('take-off'));
      await tester.ensureVisible(off);
      await tester.pumpAndSettle();
      await tester.tap(off);
      await tester.pumpAndSettle();
      final s = await books(db);
      expect((s.dues[first], s.dues[bill], s.settled.free[pay]), (0, 500, 500));
      // The bill offers it again.
      await tester.ensureVisible(find.byKey(const Key('use-advance')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('use-advance')));
      await tester.pumpAndSettle();
      expect((await books(db)).dues[bill], 0);
      await tester.pumpWidget(const SizedBox());
    }
    await done(tester, db);
  });

  testWidgets('changing the split keeps the money typed and the other lines', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await pumpPhone(tester, db, PaymentFormScreen(type: TxnType.paymentIn, partyId: ids.customer), size: desktop);
    // Nothing typed: the money follows the lines.
    await split(tester, 1, '200');
    expect(text(tester, 'payment-amount'), '200');
    await split(tester, 0, '100');
    expect(text(tester, 'payment-amount'), '300');
    // More than is due is cut to what is due.
    await split(tester, 2, '5000');
    expect(text(tester, 'payment-amount'), '600');
    await tester.tap(find.byKey(const Key('payment-notes')).evaluate().isEmpty
        ? find.text('How this settles')
        : find.byKey(const Key('payment-notes')));
    // Typed money stays when a line is left out, and goes nowhere by itself.
    await tester.tap(find.textContaining('Full due'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('payment-amount')), '1000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave out').first);
    await tester.pumpAndSettle();
    expect(text(tester, 'payment-amount'), '1000');
    expect([for (var i = 0; i < 3; i++) text(tester, 'settle-amount-$i')], ['', '', '']);
    // A line takes no more than is left of it.
    await split(tester, 1, '400');
    await split(tester, 0, '800');
    expect([for (var i = 0; i < 3; i++) text(tester, 'settle-amount-$i')], ['600', '400', '']);
    await split(tester, 2, '50');
    expect(find.textContaining('is already used'), findsOneWidget);
    expect(text(tester, 'payment-amount'), '1000');
    // All of it can stay as an advance, or go back to the oldest.
    await tester.ensureVisible(find.byKey(const Key('settle-none')));
    await tester.tap(find.byKey(const Key('settle-none')));
    await tester.pumpAndSettle();
    expect([for (var i = 0; i < 3; i++) text(tester, 'settle-amount-$i')], ['', '', '']);
    await tester.tap(find.byKey(const Key('settle-oldest')));
    await tester.pumpAndSettle();
    expect([for (var i = 0; i < 3; i++) text(tester, 'settle-amount-$i')], ['1000', '', '']);
    expect(text(tester, 'payment-amount'), '1000');
    await done(tester, db);
  });

  testWidgets('a discount after Full due comes off the money, not onto an advance', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await pumpPhone(tester, db, PaymentFormScreen(type: TxnType.paymentIn, partyId: ids.customer), size: desktop);
    await tester.tap(find.textContaining('Full due'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('payment-discount')), '50');
    await tester.pumpAndSettle();
    expect(text(tester, 'payment-amount'), '1750');
    await done(tester, db);
  });

  testWidgets('a saved payment stays on its invoice when an older one is entered', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    final invoices = await txnsOf(db, TxnType.saleInvoice);
    await pumpPhone(tester, db, PaymentFormScreen(type: TxnType.paymentIn, partyId: ids.customer), size: desktop);
    await tester.enterText(find.byKey(const Key('payment-amount')), '1000');
    await tester.pumpAndSettle();
    await split(tester, 0, '1000');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final old = await TxnRepo(db).save(
        TxnsCompanion.insert(
            type: 'saleInvoice', date: DateTime(2020), total: const Value(400), partyId: Value(ids.customer)),
        const []);
    final s = await books(db);
    expect((s.dues[invoices.first.id], s.dues[old]), (0, 400));
    // The party page has no advance to offer.
    await tester.pumpWidget(const SizedBox());
    await pumpPhone(tester, db, PartyDetailScreen(partyId: ids.customer));
    expect(find.text('MONEY NOT ON ANY INVOICE'), findsNothing);
    expect(find.byKey(const Key('party-oldest')), findsNothing);
    await done(tester, db);
  });

  testWidgets('a discount settles more than the money received', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    final cash = await db.cashAccountId();
    await pumpPhone(tester, db, PaymentFormScreen(type: TxnType.paymentIn, partyId: ids.customer), size: desktop);
    await tester.tap(find.text('Pay in full').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('payment-discount')), '50');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('payment-amount'))).controller!.text, '950');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    final pay = (await txnsOf(db, TxnType.paymentIn)).single;
    expect((pay.total, pay.discount), (1000, 50));
    final s = await books(db);
    expect(s.accountBalance[cash], 950);
    expect(s.dues[(await txnsOf(db, TxnType.saleInvoice)).first.id], 0);
    await done(tester, db);
  });

  testWidgets('a receipt number in use asks first; UPI offers to add a bank', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await db.cashAccountId();
    await TxnRepo(db).save(
        TxnsCompanion.insert(
            type: 'paymentIn', date: DateTime(2026, 11, 2), number: const Value(2), total: const Value(5), partyId: Value(ids.customer)),
        const []);
    await TxnRepo(db).save(
        TxnsCompanion.insert(
            type: 'paymentIn', date: DateTime(2026, 11, 3), number: const Value(1), total: const Value(5), partyId: Value(ids.customer)),
        const []);
    final first = (await txnsOf(db, TxnType.paymentIn)).first;
    await pumpPhone(tester, db, PaymentFormScreen(type: TxnType.paymentIn, editId: first.id));
    await tester.scrollUntilVisible(find.byKey(const Key('payment-number')), 100,
        scrollable: find.byType(Scrollable).first);
    await tapKey(tester, 'payment-number');
    await tester.enterText(find.byKey(const Key('payment-number-phone')), '1');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'payment-save');
    expect(find.text('Number already used'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.byKey(const Key('payment-mode')), 100,
        scrollable: find.byType(Scrollable).first);
    await tapKey(tester, 'payment-mode');
    await tester.tap(find.text('UPI').last);
    await tester.pumpAndSettle();
    await tapKey(tester, 'add-bank-inline');
    expect(find.byType(AccountFormScreen), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'HDFC');
    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountFormScreen), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const Key('payment-mode')), -100,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('HDFC'), findsOneWidget);
    expect(find.byKey(const Key('add-bank-inline')), findsNothing);
    await done(tester, db);
  });

  testWidgets('party form: phone check and an existing party', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpPhone(tester, db, const PartyFormScreen());
    await tester.enterText(find.byKey(const Key('party-name')), 'New one');
    await tester.enterText(find.byKey(const Key('party-phone')), '98765432');
    await tapKey(tester, 'party-save');
    expect(find.text('Check the phone number'), findsOneWidget);
    await tester.tap(find.text('Fix it'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('party-phone')), '+91 98765 43210');
    await tapKey(tester, 'party-save');
    expect(find.text('Kaveri Stores has the same phone number.'), findsOneWidget);
    await tester.tap(find.text('Open existing'));
    await tester.pumpAndSettle();
    expect(find.byType(PartyDetailScreen), findsOneWidget);
    expect(await db.select(db.parties).get(), hasLength(2));
    await done(tester, db);
  });

  testWidgets('credit period: due on receipt differs from the shop default', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await db.into(db.appSettings).insert(AppSettingsCompanion.insert(key: 'app.creditDays', value: '15'));
    await pumpPhone(tester, db, PartyFormScreen(party: await PartyRepo(db).byId(ids.customer)));
    await tester.scrollUntilVisible(find.byKey(const Key('party-credit-days')), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Shop default'), findsOneWidget);
    await tapKey(tester, 'party-credit-days');
    await tester.tap(find.text('Due on receipt'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'party-save');
    expect((await PartyRepo(db).byId(ids.customer))!.creditDays, dueOnReceipt);

    Future<DateTime?> dueOfNew(Widget form) async {
      final before = {for (final t in await txnsOf(db, TxnType.saleInvoice)) t.id};
      await tester.pumpWidget(const SizedBox());
      await pumpPhone(tester, db, form, size: desktop);
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle();
      return (await txnsOf(db, TxnType.saleInvoice)).firstWhere((t) => !before.contains(t.id)).dueDate;
    }

    final order = await TxnRepo(db).save(
      TxnsCompanion.insert(
          type: 'estimate', date: DateTime(2026, 11, 5), number: const Value(1), total: const Value(100), partyId: Value(ids.customer), partyName: const Value('Kaveri Stores')),
      [TxnLinesCompanion.insert(txnId: 0, name: 'Tea', qty: const Value(1), rate: const Value(100), taxable: const Value(100), total: const Value(100))],
    );
    final today = DateTime.now();
    expect(await dueOfNew(TxnFormScreen(type: TxnType.saleInvoice, convertFromId: order)),
        DateTime(today.year, today.month, today.day));
    await done(tester, db);
  });

  testWidgets('hidden party: filter, open and show again; one with a balance stays', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await TxnRepo(db).save(
        TxnsCompanion.insert(type: 'purchaseOrder', date: DateTime(2026, 11, 2), partyId: Value(ids.supplier)), const []);
    await pumpPhone(tester, db, PartyDetailScreen(partyId: ids.customer));
    await tapKey(tester, 'party-more');
    await tester.tap(find.text('Remove party'));
    await tester.pumpAndSettle();
    expect(find.textContaining('still owes you ₹1,800.00'), findsOneWidget);

    await PartyRepo(db).delete(ids.supplier);
    await tester.pumpWidget(const SizedBox());
    await pumpPhone(tester, db, const PartyListScreen());
    expect(find.text('Deccan Supplies'), findsNothing);
    await tapKey(tester, 'party-filter');
    await tester.tap(find.text('Hidden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deccan Supplies'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'party-unhide');
    expect((await PartyRepo(db).byId(ids.supplier))!.isActive, isTrue);
    await done(tester, db);
  });

  testWidgets('split view asks before leaving a form in the pane', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await pumpPhone(tester, db, const PartyListScreen(), size: desktop);
    await tester.tap(find.text('Kaveri Stores').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit party'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Changed');
    final other = find.text('Deccan Supplies');
    await tester.tap(other.first);
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.byType(PartyFormScreen), findsOneWidget);
    await tester.tap(other.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(PartyFormScreen), findsNothing);
    expect(tester.widget<PartyDetailScreen>(find.byType(PartyDetailScreen)).partyId, ids.supplier);
    await done(tester, db);
  });

  testWidgets('the list keeps its search, filter and place after Back', (tester) async {
    final db = memoryDb();
    await seed(db);
    for (var i = 0; i < 40; i++) {
      await PartyRepo(db).save(PartiesCompanion.insert(name: 'Shop ${i + 10}'));
    }
    await pumpPhone(tester, db, const PartyListScreen());
    await tapKey(tester, 'party-filter');
    await tester.tap(find.text('Customers').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Shop 40'), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    final at = tester.getTopLeft(find.text('Shop 40'));
    await tester.tap(find.text('Shop 40'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Shop 40')), at);
    expect(find.text('Customers'), findsOneWidget);
    await done(tester, db);
  });

  testWidgets('account form: overdrawn opening, unsaved changes, removal refused', (tester) async {
    final db = memoryDb();
    await db.cashAccountId();
    await pumpPhone(tester, db, const CashBankScreen());
    await tapKey(tester, 'add-bank');
    await tester.enterText(find.byType(TextFormField).first, 'OD account');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('account-overdrawn')), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.widgetWithText(TextFormField, 'Opening balance'), '2500');
    await tapKey(tester, 'account-overdrawn');
    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    final a = (await AccountRepo(db).all()).firstWhere((a) => a.name == 'OD account');
    expect(a.openingBalance, -2500);

    await tester.pumpWidget(const SizedBox());
    await pumpPhone(tester, db, AccountFormScreen(account: a));
    await tester.scrollUntilVisible(find.text('Remove this account'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Remove this account'));
    await tester.pumpAndSettle();
    expect(find.textContaining('₹2,500.00 below zero'), findsOneWidget);
    expect((await AccountRepo(db).all()), hasLength(2));
    await done(tester, db);
  });

  testWidgets('moving money warns only once an amount is typed', (tester) async {
    final db = memoryDb();
    await db.cashAccountId();
    final bank = await AccountRepo(db)
        .save(AccountsCompanion.insert(name: 'OD', openingBalance: const Value(-700)));
    await pumpPhone(tester, db, TransferFormScreen(fromId: bank), size: desktop);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    await tester.enterText(find.byKey(const Key('transfer-amount')), '10');
    await tester.pumpAndSettle();
    expect(find.text('OD is already ₹700.00 below zero'), findsOneWidget);
    await done(tester, db);
  });

  testWidgets('quick amounts are 48 px tall on a phone', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await pumpPhone(tester, db, PaymentFormScreen(type: TxnType.paymentIn, partyId: ids.customer));
    expect(tester.getSize(find.byType(QuickChip).first).height, greaterThanOrEqualTo(48));
    await enter(tester, 'payment-amount', '2000');
    await tester.scrollUntilVisible(find.text('Left as advance'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('₹200.00'), findsWidgets);
    await done(tester, db);
  });

  testWidgets('invoices and bills of one party are set off and put back', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await (db.update(db.parties)..where((p) => p.id.equals(ids.customer)))
        .write(const PartiesCompanion(partyType: Value('both')));
    final bill = await TxnRepo(db).save(
        TxnsCompanion.insert(
            type: 'purchaseBill', date: DateTime(2026, 11, 5), total: const Value(300), partyId: Value(ids.customer)),
        const []);
    final first = (await txnsOf(db, TxnType.saleInvoice)).first.id;
    final balance = (await books(db)).partyBalance[ids.customer];
    await pumpPhone(tester, db, PartyDetailScreen(partyId: ids.customer));
    await tapKey(tester, 'party-set-off');
    await tester.tap(find.text('Set off'));
    await tester.pumpAndSettle();
    var s = await books(db);
    expect((s.dues[bill], s.dues[first], s.partyBalance[ids.customer]), (0, 700, balance));

    await tester.pumpWidget(const SizedBox());
    await pumpPhone(tester, db, TxnDetailScreen(txnId: bill));
    await tester.scrollUntilVisible(find.text('Undo the set-off'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Undo the set-off'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo the set-off'));
    await tester.pumpAndSettle();
    s = await books(db);
    expect((s.dues[bill], s.dues[first]), (300, 1000));
    await done(tester, db);
  });

  testWidgets('a statement for chosen dates starts with the balance before them', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    final now = DateTime.now();
    await TxnRepo(db).save(
        TxnsCompanion.insert(
            type: 'saleInvoice', date: DateTime(now.year, now.month, now.day, 15), total: const Value(70), partyId: Value(ids.customer)),
        const []);
    await (db.update(db.txns)..where((t) => t.total.equals(70).not())).write(TxnsCompanion(date: Value(DateTime(2025, 1, 2))));
    await pumpPhone(tester, db, PartyDetailScreen(partyId: ids.customer));
    await tapKey(tester, 'statement-period');
    await tester.tap(find.text('Today').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('₹70.00'), 100, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('₹1,870.00'), findsWidgets);
    await tester.scrollUntilVisible(find.textContaining('Opening balance').last, 100, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('₹1,800.00'), findsWidgets);
    await done(tester, db);
  });

  testWidgets('a transfer number in use asks first', (tester) async {
    final db = memoryDb();
    final cash = await db.cashAccountId();
    final bank = await AccountRepo(db).save(AccountsCompanion.insert(name: 'Bank'));
    for (final n in [1, 2]) {
      await TxnRepo(db).save(
          TxnsCompanion.insert(
              type: 'transfer', date: DateTime(2026, 11, n), number: Value(n), total: const Value(5), accountId: Value(cash), toAccountId: Value(bank)),
          const []);
    }
    final second = (await txnsOf(db, TxnType.transfer)).last;
    await (db.update(db.txns)..where((t) => t.id.equals(second.id))).write(const TxnsCompanion(number: Value(1)));
    await pumpPhone(tester, db, TransferFormScreen(editId: second.id));
    await tester.tap(find.byKey(const Key('transfer-save')));
    await tester.pumpAndSettle();
    expect(find.text('Number already used'), findsOneWidget);
    await done(tester, db);
  });

  testWidgets('a removed account can be shown again', (tester) async {
    final db = memoryDb();
    await db.cashAccountId();
    final id = await AccountRepo(db).save(AccountsCompanion.insert(name: 'Old bank'));
    await AccountRepo(db).deactivate(id);
    await pumpPhone(tester, db, const CashBankScreen());
    await tapKey(tester, 'removed-accounts');
    await tester.ensureVisible(find.text('Show again'));
    await tester.tap(find.text('Show again'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('removed-accounts')), findsNothing);
    expect([for (final a in await AccountRepo(db).all()) a.name], contains('Old bank'));
    await done(tester, db);
  });

  testWidgets('reminders list names who is next', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    final first = (await txnsOf(db, TxnType.saleInvoice)).first;
    await (db.update(db.txns)..where((t) => t.id.equals(first.id)))
        .write(TxnsCompanion(dueDate: Value(DateTime(2026, 11, 5))));
    await pumpPhone(tester, db, const RemindersScreen());
    expect(find.byKey(ValueKey('remind-${ids.customer}')), findsOneWidget);
    expect(find.text('₹1,000.00 overdue on 1 invoice'), findsOneWidget);
    expect(find.text('Start with Kaveri Stores'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await done(tester, db);
  });

  test('reminders use what is due now, and due today is not overdue', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final ids = await seed(db);
    final today = DateTime(2026, 12, 24, 16);
    final list = await txnsOf(db, TxnType.saleInvoice);
    for (final (t, due) in [(list[0], DateTime(2026, 12, 1)), (list[1], DateTime(2026, 12, 24))]) {
      await (db.update(db.txns)..where((x) => x.id.equals(t.id))).write(TxnsCompanion(dueDate: Value(due)));
    }
    await TxnRepo(db).save(
        TxnsCompanion.insert(type: 'paymentIn', date: DateTime(2026, 12, 2), total: const Value(400), partyId: Value(ids.customer)),
        const [],
        settles: [(docId: list[0].id, amount: 400)]);
    final s = await books(db);
    final overdue = overdueInvoices(s, ids.customer, today: today);
    expect([for (final t in overdue) t.id], [list[0].id]);
    final text = reminderMessage(const BusinessProfile(name: 'Shree Traders'),
        partyName: 'Kaveri Stores', amount: s.partyBalance[ids.customer]!, overdue: overdue, dues: s.dues, today: today);
    expect(text, contains('₹1,400.00'));
    expect(text, contains('₹600.00'));
    expect(text, isNot(contains('₹1,000.00')));

    // Money not on an invoice yet is still taken off what is asked for.
    final less = reminderMessage(const BusinessProfile(name: 'Shree Traders'),
        partyName: 'Kaveri Stores', amount: 450, overdue: overdue, dues: s.dues, today: today);
    expect(less, contains('Less ₹150.00 already on your account'));
    expect(text, isNot(contains('Less')));

    // A supplier paid in advance owes goods, not money.
    await TxnRepo(db).save(
        TxnsCompanion.insert(type: 'paymentOut', date: DateTime(2026, 12, 2), total: const Value(400), partyId: Value(ids.supplier)),
        const []);
    final after = await books(db);
    expect(canRemind(after, after.partyById[ids.supplier]!), isFalse);
    expect(canRemind(after, after.partyById[ids.customer]!), isTrue);
    expect(paymentTypesFor(after.partyById[ids.supplier]!, 400), [TxnType.paymentOut, TxnType.paymentIn]);
  });

  test('party search matches phone numbers by digits', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final p = (await PartyRepo(db).byId((await seed(db)).customer))!;
    for (final q in ['98765 43210', '+91 98765', '4321', 'kaveri']) {
      expect(partyMatches(p, q), isTrue, reason: q);
    }
    expect(partyMatches(p, '55'), isFalse);
    expect(partyMatches(p, 'Shop 4'), isFalse);
  });
}
