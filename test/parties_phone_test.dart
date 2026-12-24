// Parties, payments and bank on a 360 x 800 phone: the list, a party's
// page and form, recording a payment that settles invoices oldest first,
// cash and bank, and moving money between accounts.
import 'package:apexbooks/core/theme.dart';
import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/cashbank/cash_bank_screen.dart';
import 'package:apexbooks/features/parties/party_detail_screen.dart';
import 'package:apexbooks/features/parties/party_form_screen.dart';
import 'package:apexbooks/features/parties/party_list_screen.dart';
import 'package:apexbooks/features/transactions/payment_form_screen.dart';
import 'package:apexbooks/features/transactions/transfer_form_screen.dart';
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

/// A business, a customer with three unpaid invoices (₹1,000, ₹500 and ₹300,
/// oldest first) and a supplier with nothing owed.
Future<({int customer, int supplier})> seed(AppDatabase db) async {
  await db.batch((b) => b.insertAll(db.appSettings, [
        AppSettingsCompanion.insert(key: 'business.name', value: 'Shree Traders'),
        AppSettingsCompanion.insert(key: 'business.stateCode', value: '27'),
      ]));
  final customer = await PartyRepo(db).save(PartiesCompanion.insert(
      name: 'Kaveri Stores', phone: const Value('9876543210'), stateCode: const Value('29')));
  final supplier = await PartyRepo(db).save(PartiesCompanion.insert(
      name: 'Deccan Supplies', partyType: const Value('supplier'), gstin: const Value('27AAPFU0939F1ZV')));
  final repo = TxnRepo(db);
  var n = 0;
  for (final (date, total) in [(DateTime(2026, 11, 1), 1000.0), (DateTime(2026, 11, 20), 500.0), (DateTime(2026, 12, 1), 300.0)]) {
    n++;
    await repo.save(
      TxnsCompanion(
        type: Value(TxnType.saleInvoice.name),
        prefix: const Value('INV'),
        number: Value(n),
        date: Value(date),
        partyId: Value(customer),
        partyName: const Value('Kaveri Stores'),
        total: Value(total),
        paid: const Value(0),
      ),
      const [],
    );
  }
  return (customer: customer, supplier: supplier);
}

Future<void> pumpPhone(WidgetTester tester, AppDatabase db, Widget screen,
    {Size size = phone, ThemeData? theme}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: MaterialApp(theme: theme ?? AppTheme.light(), home: screen),
  ));
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester, String key, String text, {bool up = false}) async {
  final f = find.byKey(Key(key));
  await tester.scrollUntilVisible(f, up ? -150 : 150, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.enterText(f, text);
  await tester.pumpAndSettle();
}

Future<void> done(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await db.close();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  testWidgets('parties list on a phone: totals, filter, rows and quick actions', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await pumpPhone(tester, db, const PartyListScreen());

    expect(tester.takeException(), isNull);
    expect(find.byType(SummaryStrip), findsOneWidget);
    expect(find.text('To collect'), findsWidgets);
    expect(find.byKey(const Key('party-filter')), findsOneWidget);
    expect(find.byKey(ValueKey('party-row-${ids.customer}')), findsOneWidget);
    expect(find.byKey(ValueKey('party-row-${ids.supplier}')), findsOneWidget);
    expect(find.text('₹1,800.00'), findsWidgets);
    expect(find.text('9876543210'), findsOneWidget);
    expect(find.text('27AAPFU0939F1ZV'), findsOneWidget);

    // Filter to suppliers.
    await tapKey(tester, 'party-filter');
    await tester.tap(find.text('Suppliers').last);
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('party-row-${ids.customer}')), findsNothing);
    expect(find.byKey(ValueKey('party-row-${ids.supplier}')), findsOneWidget);

    await tapKey(tester, 'party-filter');
    await tester.tap(find.text('All parties').last);
    await tester.pumpAndSettle();

    // Long-press offers call, WhatsApp and recording a payment.
    await tester.longPress(find.byKey(ValueKey('party-row-${ids.customer}')));
    await tester.pumpAndSettle();
    expect(find.text('Call 9876543210'), findsOneWidget);
    expect(find.text('WhatsApp reminder'), findsOneWidget);
    expect(find.text('Record payment in'), findsOneWidget);
    await tester.tapAt(const Offset(180, 40));
    await tester.pumpAndSettle();

    // The floating button opens the phone party form.
    await tapKey(tester, 'new-party');
    expect(find.text('New party'), findsWidgets);
    expect(find.byType(PhoneFormScaffold), findsOneWidget);
    await done(tester, db);
  });

  testWidgets('party page on a phone: balance, remind, actions and statement', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await pumpPhone(tester, db, PartyDetailScreen(partyId: ids.customer));

    expect(tester.takeException(), isNull);
    expect(find.text('Kaveri Stores'), findsWidgets);
    expect(find.text('Owes you'), findsOneWidget);
    expect(find.byKey(const Key('party-remind')), findsOneWidget);
    expect(find.byType(ActionStrip), findsOneWidget);
    expect(find.text('Payment in'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('UNPAID INVOICES'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('INV1'), findsWidgets);
    await tester.scrollUntilVisible(find.text('STATEMENT'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('STATEMENT'), findsOneWidget);
    expect(find.text('DEC 2026'), findsOneWidget);
    expect(find.text('NOV 2026'), findsOneWidget);
    await done(tester, db);
  });

  testWidgets('party form on a phone: GSTIN fills the state and saves', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpPhone(tester, db, const PartyFormScreen());

    // Name is required.
    await tapKey(tester, 'party-save');
    expect(find.text('Enter a name'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('party-name')), 'Malnad Traders');
    await tester.enterText(find.byKey(const Key('party-phone')), '9988776655');
    await tester.enterText(find.byKey(const Key('party-gstin')), '27AAPFU0939F1ZV');
    await tester.pumpAndSettle();
    expect(find.textContaining('Maharashtra'), findsOneWidget);
    await enter(tester, 'party-opening', '250');
    await tapKey(tester, 'party-save');
    // Deccan Supplies already has this GSTIN.
    expect(find.text('Deccan Supplies has the same GSTIN.'), findsOneWidget);
    await tester.tap(find.text('Save anyway'));
    await tester.pumpAndSettle();

    final p = (await db.select(db.parties).get()).firstWhere((p) => p.name == 'Malnad Traders');
    expect(p.phone, '9988776655');
    expect(p.gstin, '27AAPFU0939F1ZV');
    expect(p.stateCode, '27');
    expect(p.openingBalance, 250);
    await done(tester, db);
  });

  testWidgets('payment in on a phone: ticks pay the chosen invoices in full', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await pumpPhone(tester, db, PaymentFormScreen(type: TxnType.paymentIn, partyId: ids.customer));

    expect(tester.takeException(), isNull);
    expect(find.byType(PhoneFormScaffold), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('settle-row-2')), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('SETTLE INVOICES'), findsOneWidget);
    Checkbox sw(int i) => tester.widget<Checkbox>(find.descendant(
        of: find.byKey(ValueKey('settle-row-$i')), matching: find.byType(Checkbox)));
    for (var i = 0; i < 3; i++) {
      expect(sw(i).value, isFalse);
    }
    Future<void> tapRow(int i) async {
      final f = find.byKey(ValueKey('settle-row-$i'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    // Turning on the second invoice pays only that one; the first adds to it.
    Finder barAmount(String v) => find.descendant(of: find.byType(PhoneActionBar), matching: find.text(v));
    await tapRow(1);
    expect(barAmount('₹500.00'), findsOneWidget);
    expect(sw(0).value, isFalse);
    await tapRow(0);
    expect(barAmount('₹1,500.00'), findsOneWidget);
    expect(sw(0).value, isTrue);
    expect(sw(1).value, isTrue);
    expect(sw(2).value, isFalse);

    // Turning them off leaves nothing to pay.
    await tapRow(0);
    expect(barAmount('₹500.00'), findsOneWidget);
    expect(sw(1).value, isTrue);
    await tapRow(1);
    expect(sw(1).value, isFalse);

    // A typed amount goes nowhere until it is put somewhere.
    await enter(tester, 'payment-amount', '1200', up: true);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('settle-row-2')), 200,
        scrollable: find.byType(Scrollable).first);
    for (var i = 0; i < 3; i++) {
      expect(sw(i).value, isFalse);
    }
    // Ticks use it up in the order they are made.
    await tapRow(0);
    await tapRow(1);
    expect(sw(0).value, isTrue);
    expect(sw(1).value, isNull);
    expect(find.textContaining('₹300.00 left'), findsOneWidget);
    await tapRow(1);
    expect(sw(1).value, isFalse);
    await enter(tester, 'payment-amount', '1500', up: true);
    expect(barAmount('₹1,500.00'), findsOneWidget);
    await tapRow(1);
    expect(sw(1).value, isTrue);

    await tapKey(tester, 'payment-save');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    final txns = await db.select(db.txns).get();
    final pay = txns.firstWhere((t) => t.type == 'paymentIn');
    expect(pay.total, 1500);
    expect(pay.partyId, ids.customer);
    final parties = await db.select(db.parties).get();
    expect(partyBalances(parties, txns)[ids.customer], closeTo(300, 0.001));
    final dues = documentDues(parties, txns, await db.select(db.settlements).get());
    final invoices = txns.where((t) => t.type == 'saleInvoice').toList()..sort((a, b) => a.date.compareTo(b.date));
    expect(dues[invoices[0].id] ?? 0, closeTo(0, 0.001));
    expect(dues[invoices[1].id] ?? 0, closeTo(0, 0.001));
    expect(dues[invoices[2].id] ?? 0, closeTo(300, 0.001));
    await done(tester, db);
  });

  testWidgets('cash and bank on a phone: totals, account rows and statement', (tester) async {
    final db = memoryDb();
    await seed(db);
    await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'HDFC Current', openingBalance: const Value(5000)));
    await pumpPhone(tester, db, const CashBankScreen());

    expect(tester.takeException(), isNull);
    expect(find.byType(SummaryStrip), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('Deposit'), findsOneWidget);
    expect(find.text('HDFC Current'), findsOneWidget);
    expect(find.byKey(const Key('move-money')), findsOneWidget);
    expect(find.text('No money movements yet'), findsOneWidget);

    await tester.tap(find.text('HDFC Current'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-balance')), findsOneWidget);
    expect(find.text('Money in'), findsOneWidget);
    expect(find.text('No movements in this period'), findsOneWidget);
    await done(tester, db);
  });

  testWidgets('transfer on a phone: pick accounts, swap and deposit', (tester) async {
    final db = memoryDb();
    await seed(db);
    final cash = await db.cashAccountId();
    final bank = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'HDFC Current'));
    await pumpPhone(tester, db, const TransferFormScreen());

    expect(tester.takeException(), isNull);
    expect(find.byType(PhoneFormScaffold), findsOneWidget);
    expect(find.text('HDFC Current'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('transfer-amount')), '500');
    await tester.pumpAndSettle();
    // Cash has no money yet, so the form warns but still lets you save.
    expect(find.textContaining('has only'), findsOneWidget);

    // Swapping twice puts the accounts back.
    await tapKey(tester, 'transfer-swap');
    expect(find.text('Withdraw'), findsOneWidget);
    await tapKey(tester, 'transfer-swap');
    expect(find.text('Deposit'), findsOneWidget);

    await tapKey(tester, 'transfer-save');
    final t = (await db.select(db.txns).get()).firstWhere((t) => t.type == 'transfer');
    expect(t.total, 500);
    expect(t.accountId, cash);
    expect(t.toAccountId, bank);
    await done(tester, db);
  });
}
