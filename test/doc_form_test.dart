import 'dart:io';

import 'package:apexbooks/core/theme.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/purchases/bill_attachments.dart';
import 'package:apexbooks/features/transactions/doc_draft.dart';
import 'package:apexbooks/features/transactions/doc_form/doc_frame.dart';
import 'package:apexbooks/features/transactions/last_rates.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_flow_test.dart' show memoryDb, pumpScreen, seed;
import 'sales_phone_test.dart' show done, pumpPhone;

const desk = Size(1400, 1100);

/// Opens a saved document. Its files are looked up on the disk, which needs
/// real time to pass.
Future<void> settleFiles(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
  }
}

/// [seed] with plenty of stock, so nothing asks about it.
Future<({int party, int item, int inv1, int inv2})> stocked(AppDatabase db) async {
  final ids = await seed(db);
  final item = (await ItemRepo(db).byId(ids.item))!;
  await ItemRepo(db).save(item.toCompanion(false).copyWith(openingStock: const Value(100)));
  return ids;
}

/// Fails the first save, like a full disk or a locked file would.
class FailsOnce extends TxnRepo {
  FailsOnce(super.db);
  int calls = 0;

  @override
  Future<int> save(TxnsCompanion txn, List<TxnLinesCompanion> lines, {int? convertedFromId, List<SettleLink>? settles}) {
    if (calls++ == 0) throw StateError('disk is full');
    return super.save(txn, lines, convertedFromId: convertedFromId, settles: settles);
  }
}

Future<void> scrollTo(WidgetTester tester, Finder finder, {double by = 200}) async {
  await tester.scrollUntilVisible(finder, by, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.check_rounded).last);
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(ValueKey(key)), text);
  await tester.pumpAndSettle();
}

String text(WidgetTester tester, String key) =>
    tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;

Future<List<Txn>> docs(AppDatabase db, TxnType t) async =>
    [for (final x in await db.select(db.txns).get()) if (x.type == t.name) x];

/// Saves a document straight into the books.
Future<int> book(AppDatabase db, TxnType type, int number, List<LineDraft> lines,
    {int? partyId, String partyName = '', String refNo = '', double? paid, String prefix = '', DateTime? date}) async {
  final party = partyId == null ? null : await PartyRepo(db).byId(partyId);
  final totals = totalsFor(lines, interState: party != null);
  return TxnRepo(db).save(
    docCompanion(
      type: type,
      prefix: prefix.isEmpty ? type.defaultPrefix : prefix,
      number: number,
      refNo: refNo,
      date: date ?? DateTime(2026, 12, 5),
      party: party,
      partyName: partyName,
      placeOfSupply: party == null ? '27' : '29',
      interState: party != null,
      totals: totals,
      paid: paid ?? 0,
      paymentMode: 'Cash',
      notes: '',
      terms: '',
    ),
    [for (final l in lines) l.toCompanion(party != null)],
  );
}

LineDraft bottle(int item, double qty, {double rate = 500}) =>
    LineDraft(itemId: item, name: 'Steel bottle', unit: 'NOS', qty: qty, rate: rate, taxRate: 18);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  late Directory files;
  setUp(() {
    files = Directory.systemTemp.createTempSync('doc_form');
    BillAttachments.rootDir = () async => files;
  });
  tearDown(() => files.deleteSync(recursive: true));

  group('money on an edited invoice', () {
    testWidgets('a higher total leaves the cash received as it was', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleInvoice, editId: ids.inv2), size: desk);
      await settleFiles(tester);
      await type(tester, 'qty-0', '3');
      expect(find.text('Balance ₹590.00'), findsOneWidget);
      await save(tester);
      final t = (await TxnRepo(db).load(ids.inv2))!.txn;
      expect((t.total, t.paid), (1770, 1180));
      await done(tester, db);
    });

    for (final keep in [true, false]) {
      testWidgets('a lower total asks what happens to the extra (keep: $keep)', (tester) async {
        final db = memoryDb();
        final ids = await stocked(db);
        await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleInvoice, editId: ids.inv2), size: desk);
        await settleFiles(tester);
        await type(tester, 'qty-0', '1');
        expect(find.text('Extra, kept as advance'), findsOneWidget);
        await save(tester);
        expect(find.textContaining('the extra ₹590.00 stays as an advance'), findsOneWidget);
        expect((await TxnRepo(db).load(ids.inv2))!.txn.total, 1180);
        await tester.tap(find.text(keep ? 'Keep ₹1,180.00' : 'Lower to ₹590.00'));
        await tester.pumpAndSettle();
        final t = (await TxnRepo(db).load(ids.inv2))!.txn;
        expect((t.total, t.paid), (590, keep ? 1180 : 590));
        await done(tester, db);
      });
    }
  });

  group('prices', () {
    testWidgets('with and without GST converts item prices, keeps typed ones and is remembered', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final draft = await book(db, TxnType.estimate, 1, [bottle(ids.item, 1)], partyId: ids.party);
      await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleInvoice, convertFromId: draft), size: desk);
      await tester.tap(find.byKey(const Key('add-row')));
      await tester.pumpAndSettle();
      await type(tester, 'item-1', 'Repair');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await type(tester, 'price-1', '100');
      expect(find.text('₹708.00'), findsWidgets);

      final mode = tester.widget<SmallDropdown<bool>>(find.byKey(const Key('price-mode')));
      mode.onChanged(true);
      await tester.pumpAndSettle();
      expect(text(tester, 'price-0'), '590');
      expect(text(tester, 'price-1'), '100');
      expect(find.textContaining('Prices you typed keep their number'), findsOneWidget);
      expect(find.text('₹690.00'), findsWidgets);
      await tester.pumpWidget(const SizedBox());

      await pumpScreen(tester, db, const TxnFormScreen(type: TxnType.saleInvoice, key: ValueKey('next')), size: desk);
      expect(tester.widget<SmallDropdown<bool>>(find.byKey(const Key('price-mode'))).value, isTrue);
      await done(tester, db);
    });

    testWidgets('a typed line amount is what gets saved, and typed lines start at 18% GST', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleInvoice, partyId: ids.party), size: desk);
      await type(tester, 'item-0', 'Mixed goods');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await type(tester, 'qty-0', '7');
      await type(tester, 'amount-0', '1000');
      await save(tester);
      final d = (await docs(db, TxnType.saleInvoice)).firstWhere((t) => t.number == 3);
      final line = (await TxnRepo(db).load(d.id))!.lines.single;
      expect((d.total, line.total, line.taxRate), (1000, 1000, 18));
      await done(tester, db);
    });

    testWidgets('a discount on the whole bill comes off every GST rate', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final est = await book(db, TxnType.estimate, 1,
          [bottle(ids.item, 2), LineDraft(name: 'Book', qty: 1, rate: 1000, taxRate: 0)],
          partyId: ids.party);
      await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleInvoice, convertFromId: est), size: desk);
      await type(tester, 'bill-discount', '200');
      expect(find.text('Spread over the items, taken off before GST'), findsOneWidget);
      expect(find.text('Subtotal'), findsOneWidget);
      expect(find.text('− ₹200.00'), findsOneWidget);
      await save(tester);
      final d = (await docs(db, TxnType.saleInvoice)).firstWhere((t) => t.number == 3);
      expect((d.discount, d.taxable, d.igst, d.total), (200, 1800, 162, 1962));
      expect([for (final l in (await TxnRepo(db).load(d.id))!.lines) l.discount], [100, 100]);
      await done(tester, db);
    });

    test('the last prices for a customer, newest first', () async {
      final db = memoryDb();
      final ids = await stocked(db);
      await book(db, TxnType.saleInvoice, 9, [bottle(ids.item, 1, rate: 450)],
          partyId: ids.party, date: DateTime(2026, 12, 20));
      await book(db, TxnType.saleInvoice, 10, [bottle(ids.item, 1, rate: 1)], date: DateTime(2026, 12, 21));
      final rates = await lastRates(db, itemId: ids.item, partyId: ids.party, side: TxnSide.sale);
      expect([for (final r in rates) r.rate], [450, 500, 500]);
      expect(rates.first.number, 'INV9');
      final incl = bottle(ids.item, 1)..priceIncludesTax = true;
      expect(rates.first.rateFor(incl), closeTo(531, 0.001));
      await db.close();
    });

    testWidgets('earlier prices are one click away on desktop', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final est = await book(db, TxnType.estimate, 1, [bottle(ids.item, 1, rate: 650)], partyId: ids.party);
      await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleInvoice, convertFromId: est), size: desk);
      await tester.tap(find.byKey(const ValueKey('past-rates-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('₹500.00 on').first);
      await tester.pumpAndSettle();
      expect(text(tester, 'price-0'), '500');
      expect(text(tester, 'amount-0'), '590.00');
      await done(tester, db);
    });
  });

  group('numbers', () {
    test('zeros in a number stay and carry on', () async {
      expect(splitDocNumber('INV-0012'), ('INV-00', 12));
      expect(splitDocNumber('INV100'), ('INV', 100));
      expect(splitDocNumber('INV-'), isNull);
      expect(splitDocNumber('INV-000'), isNull);

      final db = memoryDb();
      final repo = TxnRepo(db);
      final line = [LineDraft(name: 'A', rate: 1)];
      await book(db, TxnType.saleInvoice, 12, line, prefix: 'INV-00');
      expect(await repo.nextDocNumber(TxnType.saleInvoice, 'INV-'), ('INV-00', 13));
      await book(db, TxnType.saleInvoice, 99, line, prefix: 'INV-00');
      expect(await repo.nextDocNumber(TxnType.saleInvoice, 'INV-'), ('INV-0', 100));
      expect(await repo.nextDocNumber(TxnType.saleInvoice, 'INV'), ('INV', 100));
      // A new year's numbering counts its own padded numbers.
      await repo.restartNumbering(TxnType.saleInvoice, '26-27/');
      expect(await repo.nextDocNumber(TxnType.saleInvoice, '26-27/'), ('26-27/', 1));
      await book(db, TxnType.saleInvoice, 1, line, prefix: '26-27/00');
      expect(await repo.nextDocNumber(TxnType.saleInvoice, '26-27/'), ('26-27/00', 2));
      await db.close();
    });

    testWidgets('a number that is taken offers the next free one', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final est = await book(db, TxnType.estimate, 1, [bottle(ids.item, 1)], partyId: ids.party);
      await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleInvoice, convertFromId: est), size: desk);
      await type(tester, 'doc-number', 'INV');
      await save(tester);
      expect(find.text('End the invoice number with a number above 0'), findsOneWidget);
      expect(await docs(db, TxnType.saleInvoice), hasLength(2));

      await type(tester, 'doc-number', 'INV2');
      await save(tester);
      expect(find.text('Keep INV2'), findsOneWidget);
      await tester.tap(find.text('Use INV3'));
      await tester.pumpAndSettle();
      expect((await docs(db, TxnType.saleInvoice)).map((t) => t.number), [1, 2, 3]);
      await done(tester, db);
    });

    testWidgets('saving one tab moves the number of the other', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final est = await book(db, TxnType.estimate, 1, [bottle(ids.item, 1)], partyId: ids.party);
      await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleInvoice, convertFromId: est), size: desk);
      await tester.tap(find.byTooltip('Open another sale'));
      await tester.pumpAndSettle();
      expect(text(tester, 'doc-number'), 'INV3');
      await tester.tap(find.text('Sale #1'));
      await tester.pumpAndSettle();
      await save(tester);
      expect(text(tester, 'doc-number'), 'INV4');
      await done(tester, db);
    });
  });

  testWidgets('a save that fails says so, keeps the form and works the next time, once', (tester) async {
    final db = memoryDb();
    final ids = await stocked(db);
    final est = await book(db, TxnType.estimate, 1, [bottle(ids.item, 1)], partyId: ids.party);
    final repo = FailsOnce(db);
    tester.view.physicalSize = desk;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), txnRepoProvider.overrideWithValue(repo)],
      child: MaterialApp(
          theme: AppTheme.light(), home: TxnFormScreen(type: TxnType.saleInvoice, convertFromId: est)),
    ));
    await tester.pumpAndSettle();
    await save(tester);
    expect(find.textContaining('Could not save'), findsOneWidget);
    expect(text(tester, 'price-0'), '500');
    expect(await docs(db, TxnType.saleInvoice), hasLength(2));

    final button = find.byIcon(Icons.check_rounded).last;
    await tester.tap(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(await docs(db, TxnType.saleInvoice), hasLength(3));
    await done(tester, db);
  });

  group('returns', () {
    testWidgets('a second return starts with what is left and warns above it', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final sale = await book(db, TxnType.saleInvoice, 7, [bottle(ids.item, 5)], partyId: ids.party);
      await book(db, TxnType.saleReturn, 1, [bottle(ids.item, 2)], partyId: ids.party, refNo: 'INV7');
      await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleReturn, returnOfId: sale), size: desk);
      expect(text(tester, 'qty-0'), '3');
      expect(find.textContaining('Part of INV7 was returned already'), findsOneWidget);
      await type(tester, 'qty-0', '4');
      await save(tester);
      expect(find.text('More than was sold'), findsOneWidget);
      expect(find.textContaining('5 sold, 2 returned before, 4 on this note'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await type(tester, 'qty-0', '3');
      await save(tester);
      expect(await docs(db, TxnType.saleReturn), hasLength(2));
      await done(tester, db);
    });

    testWidgets('a credit note made from an invoice settles that one, not the oldest', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final sale = await book(db, TxnType.saleInvoice, 7, [bottle(ids.item, 5)], partyId: ids.party);
      await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleReturn, returnOfId: sale), size: desk);
      await type(tester, 'qty-0', '2');
      await save(tester);
      final note = (await docs(db, TxnType.saleReturn)).single;
      final link = (await TxnRepo(db).settlements()).single;
      expect((link.sourceId, link.docId, link.amount), (note.id, sale, 1180));
      expect([for (final t in await TxnRepo(db).returnsOf(sale)) t.id], [note.id]);

      final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
      final books = (await tester.runAsync(() => c.read(snapshotProvider.future)))!;
      c.dispose();
      expect((books.dues[sale], books.dues[ids.inv1]), (1770, 1180));
      await done(tester, db);
    });

    testWidgets('a walk-in cash sale can be returned for cash', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final sale = await book(db, TxnType.saleInvoice, 7, [bottle(ids.item, 1)], partyName: 'Cash sale', paid: 590);
      await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleReturn, returnOfId: sale), size: desk);
      await save(tester);
      final note = (await docs(db, TxnType.saleReturn)).single;
      expect((note.partyId, note.partyName, note.total, note.paid), (null, 'Cash refund', 590, 590));
      await done(tester, db);
    });
  });

  testWidgets('an estimate for a plain name, billed later as credit to a real customer', (tester) async {
    final db = memoryDb();
    await stocked(db);
    await pumpScreen(tester, db, const TxnFormScreen(type: TxnType.estimate), size: desk);
    await tester.enterText(find.byKey(const Key('party-field')), 'Ravi, Pune');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await type(tester, 'item-0', 'Wiring');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await type(tester, 'price-0', '100');
    await save(tester);
    final est = (await docs(db, TxnType.estimate)).single;
    expect((est.partyId, est.partyName, est.total), (null, 'Ravi, Pune', 118));

    await tester.pumpWidget(const SizedBox());
    await pumpScreen(tester, db,
        TxnFormScreen(key: const ValueKey('bill'), type: TxnType.saleInvoice, convertFromId: est.id),
        size: desk);
    expect(tester.widget<CreditCashToggle>(find.byType(CreditCashToggle)).cash, isFalse);
    await save(tester);
    expect(find.textContaining('Pick "Ravi, Pune" from the list'), findsOneWidget);
    await done(tester, db);
  });

  group('purchases', () {
    testWidgets('the same supplier bill twice asks first', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      await book(db, TxnType.purchaseBill, 1, [bottle(ids.item, 1)], partyId: ids.party, refNo: 'KS / 88');
      await pumpScreen(tester, db, TxnFormScreen(type: TxnType.purchaseBill, partyId: ids.party), size: desk);
      await type(tester, 'item-0', 'Bottles');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await type(tester, 'price-0', '100');
      await type(tester, 'ref-no', 'ks/88');
      await save(tester);
      expect(find.text('This bill may be entered already'), findsOneWidget);
      await tester.tap(find.text('Save anyway'));
      await tester.pumpAndSettle();
      expect(await docs(db, TxnType.purchaseBill), hasLength(2));
      await done(tester, db);
    });

    for (final open in [true, false]) {
      testWidgets('part of an order arrives (keep open: $open)', (tester) async {
        final db = memoryDb();
        final ids = await stocked(db);
        final order = await book(db, TxnType.purchaseOrder, 1, [bottle(ids.item, 10)], partyId: ids.party);
        await pumpScreen(tester, db, TxnFormScreen(type: TxnType.purchaseBill, convertFromId: order), size: desk);
        await type(tester, 'qty-0', '6');
        await save(tester);
        expect(find.text('Keep the order open for the rest?'), findsOneWidget);
        expect(find.textContaining('Steel bottle: 4 NOS'), findsOneWidget);
        await tester.tap(find.text(open ? 'Keep it open' : 'Close the order'));
        await tester.pumpAndSettle();
        final bill = (await docs(db, TxnType.purchaseBill)).single;
        expect(bill.total, 3540);
        final o = (await TxnRepo(db).load(order))!;
        expect((o.txn.status, o.lines.single.qty, o.txn.total),
            open ? ('active', 4, 2360) : ('converted', 10, 5900));
        await done(tester, db);
      });
    }
  });

  group('on a phone', () {
    Future<int> estimate(AppDatabase db, LineDraft line, int party) =>
        book(db, TxnType.estimate, 1, [line], partyId: party);

    Future<void> openLine(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Steel bottle').first);
      await tester.tap(find.text('Steel bottle').first);
      await tester.pumpAndSettle();
    }

    testWidgets('opening a line and pressing Done changes nothing', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final line = bottle(ids.item, 1.375, rate: 399.995)..discountPercent = 100 / 3;
      final est = await estimate(db, line, ids.party);
      await pumpPhone(tester, db, TxnFormScreen(type: TxnType.estimate, editId: est));
      await settleFiles(tester);
      await openLine(tester);
      expect(find.text('1.375'), findsWidgets);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save')));
      await tester.pumpAndSettle();
      final l = (await TxnRepo(db).load(est))!.lines.single;
      expect((l.qty, l.rate, l.discountPercent), (1.375, 399.995, 100 / 3));
      await done(tester, db);
    });

    testWidgets('an earlier price is used with a tap', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final est = await estimate(db, bottle(ids.item, 1, rate: 650), ids.party);
      await pumpPhone(tester, db, TxnFormScreen(type: TxnType.estimate, editId: est));
      await settleFiles(tester);
      await openLine(tester);
      expect(find.text('Earlier prices'), findsOneWidget);
      final chip = find.byKey(const ValueKey('past-rate-0'));
      expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
      await tester.tap(chip);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('₹590.00'), findsWidgets);
      await done(tester, db);
    });

    testWidgets('closing a one-off line leaves nothing on the bill', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      await pumpPhone(tester, db, TxnFormScreen(type: TxnType.saleInvoice, partyId: ids.party));
      Future<void> oneOff() async {
        await tester.ensureVisible(find.byKey(const Key('add-items')));
        await tester.tap(find.byKey(const Key('add-items')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('One-off line'));
        await tester.pumpAndSettle();
      }

      await oneOff();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('No items yet. Add what you are billing.'), findsOneWidget);

      await oneOff();
      await tester.enterText(find.widgetWithText(TextField, 'Item name'), 'Repair');
      await tester.enterText(find.widgetWithText(TextField, 'Rate per unit'), '100');
      await tester.pumpAndSettle();
      expect(find.text('Cancel'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Repair'), findsOneWidget);
      expect(find.text('₹118.00'), findsWidgets);
      await done(tester, db);
    });

    testWidgets('a scanned code and Enter adds the item', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final item = (await ItemRepo(db).byId(ids.item))!;
      await ItemRepo(db).save(item.toCompanion(false).copyWith(code: const Value('8901')));
      await pumpPhone(tester, db, TxnFormScreen(type: TxnType.saleInvoice, partyId: ids.party));
      await tester.ensureVisible(find.byKey(const Key('add-items')));
      await tester.tap(find.byKey(const Key('add-items')));
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await tester.enterText(find.byType(TextField).last, '8901');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Add 1'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 NOS'), findsOneWidget);
      await done(tester, db);
    });

    testWidgets('number with zeros, vehicle, and an estimate for just a name', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final est = await estimate(db, bottle(ids.item, 1), ids.party);
      await pumpPhone(tester, db, TxnFormScreen(type: TxnType.saleInvoice, convertFromId: est));
      await tester.tap(find.byKey(const Key('doc-number')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('doc-number-phone')), '000');
      await tester.pumpAndSettle();
      expect(find.text('Enter a number above 0'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('doc-number-phone')), '0012');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.byKey(const Key('add-transport')));
      await tester.tap(find.byKey(const Key('add-transport')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('vehicle')), 'MH12AB1234');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save')));
      await tester.pumpAndSettle();
      final d = (await docs(db, TxnType.saleInvoice)).firstWhere((t) => t.number == 12);
      expect((d.prefix, d.category), ('INV00', 'Vehicle no.: MH12AB1234'));

      await tester.pumpWidget(const SizedBox());
      await pumpPhone(tester, db, const TxnFormScreen(key: ValueKey('est'), type: TxnType.estimate));
      await tester.tap(find.byKey(const Key('pick-party')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Ravi');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('name-only')));
      await tester.pumpAndSettle();
      expect(find.text('Name only, no account'), findsOneWidget);
      await done(tester, db);
    });

    testWidgets('the form and the line editor fit a small phone with large text', (tester) async {
      final db = memoryDb();
      final ids = await stocked(db);
      final sale = await book(db, TxnType.saleInvoice, 7,
          [bottle(ids.item, 12.375), LineDraft(name: 'Old stock without tax', qty: 3, rate: 99999)],
          partyId: ids.party);
      await pumpPhone(tester, db, TxnFormScreen(type: TxnType.saleInvoice, editId: sale),
          textScale: 1.3, size: const Size(360, 740));
      await settleFiles(tester);
      await scrollTo(tester, find.byKey(const Key('bill-discount')));
      await tester.enterText(find.byKey(const Key('bill-discount')), '12345.5');
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Steel bottle'), by: -200);
      await openLine(tester);
      expect(tester.takeException(), isNull);
      await done(tester, db);
    });
  });
}
