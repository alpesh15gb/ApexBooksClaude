// What a saved document shows and shares: status, later receipts, returns,
// the cancel reason, sharing on WhatsApp, and lists that keep their place.
import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/sales/sales_home.dart';
import 'package:apexbooks/features/sales/sales_logic.dart';
import 'package:apexbooks/features/sharing/share_actions.dart';
import 'package:apexbooks/features/transactions/doc_draft.dart';
import 'package:apexbooks/features/transactions/returns.dart';
import 'package:apexbooks/features/transactions/txn_detail_screen.dart';
import 'package:apexbooks/ui/ui.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_flow_test.dart' show memoryDb, seed;
import 'sales_phone_test.dart' show done, pumpPhone;

/// Saves a one-line document for the seeded customer.
Future<int> addDoc(AppDatabase db, TxnType type, int number,
    {int? partyId, int? itemId, double qty = 1, double rate = 100, String refNo = '', double paid = 0, DateTime? date}) async {
  final lines = [LineDraft(itemId: itemId, name: 'Steel bottle', qty: qty, rate: rate)];
  final party = partyId == null ? null : await PartyRepo(db).byId(partyId);
  return TxnRepo(db).save(
    docCompanion(
      type: type,
      prefix: 'X-',
      number: number,
      refNo: refNo,
      date: date ?? DateTime(2026, 12, 12),
      party: party,
      partyName: '',
      placeOfSupply: '27',
      interState: false,
      totals: totalsFor(lines, interState: false),
      paid: paid,
      paymentMode: 'Cash',
      notes: '',
      terms: '',
    ),
    [for (final l in lines) l.toCompanion(false)],
  );
}

Future<void> addPayment(AppDatabase db, int partyId, double amount, {int? on}) => TxnRepo(db).save(
      TxnsCompanion.insert(
        type: 'paymentIn',
        number: const Value(1),
        date: DateTime(2026, 12, 11),
        partyId: Value(partyId),
        partyName: const Value('Kaveri Stores'),
        total: Value(amount),
      ),
      const [],
      settles: [if (on != null) (docId: on, amount: amount)],
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  testWidgets('money received later is a row of its own, so the figures add up', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await addPayment(db, ids.party, 500, on: ids.inv1);
    await pumpPhone(tester, db, TxnDetailScreen(txnId: ids.inv1), size: const Size(360, 2400));
    final row = find.widgetWithText(AmountLine, 'From payments and credits');
    expect(find.descendant(of: row, matching: find.text('₹500.00')), findsOneWidget);
    expect(find.descendant(of: find.widgetWithText(AmountLine, 'Balance due'), matching: find.text('₹680.00')),
        findsOneWidget);
    await done(tester, db);
  });

  testWidgets('a document in the recycle bin says Deleted, not Paid', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await TxnRepo(db).delete(ids.inv1);
    final t = (await TxnRepo(db).load(ids.inv1))!.txn;
    expect(docStatus(t, 0), DocStatus.deleted);
    expect(dueSentence(t, 0), 'Deleted');
    for (final size in [const Size(360, 2000), const Size(1300, 1200)]) {
      await pumpPhone(tester, db, TxnDetailScreen(txnId: ids.inv1), size: size);
      expect(find.text('Paid'), findsNothing);
      expect(find.text('Paid in full'), findsNothing);
      expect(find.text('Deleted'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    }
    await done(tester, db);
  });

  testWidgets('cancelling takes a reason and shows it in the timeline', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await pumpPhone(tester, db, TxnDetailScreen(txnId: ids.inv1), size: const Size(360, 2400));
    await tester.tap(find.byKey(const Key('detail-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('cancel-reason')), 'Wrong customer');
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel sale'));
    await tester.pumpAndSettle();
    expect((await TxnRepo(db).load(ids.inv1))!.txn.status, 'cancelled');
    expect(find.text('Cancelled: Wrong customer'), findsOneWidget);
    await done(tester, db);
  });

  testWidgets('returns show on the invoice, and the note names its invoice', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    final note = await addDoc(db, TxnType.saleReturn, 3, partyId: ids.party, itemId: ids.item, refNo: 'INV1');
    await pumpPhone(tester, db, TxnDetailScreen(txnId: ids.inv1), size: const Size(360, 2400));
    expect(find.text('₹100.00 returned on credit note X-3'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pumpPhone(tester, db, TxnDetailScreen(txnId: note), size: const Size(360, 2400));
    expect(find.text('Return of sale INV1'), findsOneWidget);
    await done(tester, db);
  });

  test('returnedSoFar counts live notes against the same number and party only', () async {
    final db = memoryDb();
    final ids = await seed(db);
    final repo = TxnRepo(db);
    final inv = (await repo.load(ids.inv1))!;
    final first = await addDoc(db, TxnType.saleReturn, 1, partyId: ids.party, itemId: ids.item, refNo: 'INV1');
    final cancelled = await addDoc(db, TxnType.saleReturn, 2, partyId: ids.party, itemId: ids.item, refNo: 'INV1');
    await repo.setStatus(cancelled, 'cancelled');
    await addDoc(db, TxnType.saleReturn, 3, itemId: ids.item, refNo: 'INV1'); // a walk-in
    await addDoc(db, TxnType.saleReturn, 4, partyId: ids.party, itemId: ids.item, refNo: 'INV2');
    final key = returnKey(ids.item, '');
    expect(await returnedSoFar(repo, inv.txn), {key: 1.0});
    expect(await returnedSoFar(repo, inv.txn, except: first), isEmpty);

    final source = [for (final l in inv.lines) LineDraft.fromLine(l)];
    expect(linesToReturn(source, {key: 1}).single.qty, 1);
    expect(linesToReturn(source, {key: 2}), isEmpty);
    expect(returnedTooMuch(source, {key: 1}, [source.first.copy()..qty = 1], purchase: false), isEmpty);
    expect(returnedTooMuch(source, {key: 1}, source, purchase: false),
        ['Steel bottle: 2 sold, 1 returned before, 2 on this note']);
    expect(returnSourceOf(await repo.byType(TxnType.saleInvoice),
            noteType: TxnType.saleReturn, refNo: 'INV1', partyId: ids.party)?.id,
        ids.inv1);
    await db.close();
  });

  group('sharing on WhatsApp', () {
    const printing = MethodChannel('net.nfet.printing');
    final calls = <MethodCall>[];
    final launched = <Object?>[];

    Future<void> share(WidgetTester tester, TargetPlatform platform) async {
      calls.clear();
      launched.clear();
      final m = tester.binding.defaultBinaryMessenger;
      m.setMockMethodCallHandler(printing, (c) async {
        calls.add(c);
        return 1;
      });
      m.setMockMessageHandler('dev.flutter.pigeon.url_launcher_android.UrlLauncherApi.launchUrl', (_) async {
        launched.add('android');
        return null;
      });
      addTearDown(() => m.setMockMethodCallHandler(printing, null));
      debugDefaultTargetPlatformOverride = platform;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => shareOnWhatsApp(context,
                  phone: '9876543210', message: 'Hello', pdfBytes: Uint8List(4), filename: 'a.pdf'),
              child: const Text('go'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
    }

    testWidgets('Android: one share sheet with the PDF and the message', (tester) async {
      await share(tester, TargetPlatform.android);
      expect(calls.single.method, 'sharePdf');
      expect((calls.single.arguments as Map)['body'], 'Hello');
      expect(launched, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('iPhone: the PDF alone, then the message is offered', (tester) async {
      await share(tester, TargetPlatform.iOS);
      expect((calls.single.arguments as Map)['body'], isNull);
      expect(find.text('Send message'), findsOneWidget);
    });
  });

  testWidgets('Clear filters clears the search too', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpPhone(tester, db, const SalesHome());
    await tester.tap(find.byKey(const Key('phone-search-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('phone-search')), 'nobody');
    await tester.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.byType(PhoneListRow), findsNWidgets(2));
    expect(find.byKey(const Key('phone-search')), findsNothing);
    await done(tester, db);
  });

  testWidgets('the list keeps its search, filter and place after opening a document', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    for (var i = 10; i < 40; i++) {
      await addDoc(db, TxnType.saleInvoice, i, partyId: ids.party, date: DateTime(2026, 12, 1));
    }
    await pumpPhone(tester, db, const SalesHome());
    await tester.tap(find.byKey(const Key('phone-search-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('phone-search')), 'X-');
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
    final row = find.byType(PhoneListRow).at(3);
    final before = tester.getTopLeft(row);
    final text = tester.widgetList<Text>(find.descendant(of: row, matching: find.byType(Text))).map((t) => t.data);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(TxnDetailScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(TxnDetailScreen))).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('phone-search'))).controller!.text, 'X-');
    expect(tester.getTopLeft(find.byType(PhoneListRow).at(3)), before);
    expect(
        tester
            .widgetList<Text>(find.descendant(of: find.byType(PhoneListRow).at(3), matching: find.byType(Text)))
            .map((t) => t.data),
        text);
    await done(tester, db);
  });

  test('the due of an invoice follows later payments', () async {
    final db = memoryDb();
    final ids = await seed(db);
    await addPayment(db, ids.party, 500, on: ids.inv1);
    final dues = documentDues(
        await PartyRepo(db).all(), await db.select(db.txns).get(), await db.select(db.settlements).get());
    expect(dues[ids.inv1], 680);
    await db.close();
  });
}
