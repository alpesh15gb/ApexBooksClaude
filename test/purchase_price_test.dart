import 'package:apexbooks/core/format.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/gst_reports.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/items/item_logic.dart';
import 'package:apexbooks/features/items/price_update.dart';
import 'package:apexbooks/features/transactions/doc_draft.dart';
import 'package:apexbooks/features/transactions/line_editor_sheet.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/ui/ui.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_flow_test.dart' show memoryDb, pumpScreen, seed;

const _gstin = '27AAPFU0939F1ZV';

/// A shop, registered or not, with a supplier and one item at 18%.
Future<({int supplier, int item})> _shop(AppDatabase db,
    {bool registered = true, String supplierGstin = _gstin, double price = 0, bool incl = false}) async {
  if (registered) await SettingsRepo(db).set('business.gstin', _gstin);
  final supplier = await PartyRepo(db).save(PartiesCompanion.insert(
      name: 'Gupta Wholesale', partyType: const Value('supplier'), gstin: Value(supplierGstin)));
  final item = await ItemRepo(db).save(ItemsCompanion.insert(
      name: 'Soap',
      salePrice: const Value(150),
      taxRate: const Value(18),
      purchasePrice: Value(price),
      purchasePriceInclTax: Value(incl)));
  return (supplier: supplier, item: item);
}

Future<int> _bill(AppDatabase db, int supplier, List<LineDraft> lines,
    {DateTime? date, String refNo = '', int? id, int number = 1}) async {
  final p = await PartyRepo(db).byId(supplier);
  return TxnRepo(db).save(
    docCompanion(
      id: id,
      type: TxnType.purchaseBill,
      prefix: 'PB',
      number: number,
      refNo: refNo,
      date: date ?? DateTime(2026, 12, 1),
      party: p,
      partyName: '',
      placeOfSupply: '27',
      interState: false,
      totals: totalsFor(lines, interState: false, roundOff: false),
      paid: 0,
      accountId: null,
      paymentMode: 'Cash',
      notes: '',
      terms: '',
    ),
    [for (final l in lines) l.toCompanion(false)],
  );
}

LineDraft _soap(int item, double rate, {double qty = 10, double discount = 0, String unit = 'PCS'}) => LineDraft(
    itemId: item, name: 'Soap', unit: unit, qty: qty, rate: rate, discountPercent: discount, taxRate: 18);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  group('a purchase bill fills an empty purchase price', () {
    Future<Item> after({bool registered = true, String supplierGstin = _gstin, bool incl = false}) async {
      final db = memoryDb();
      final s = await _shop(db, registered: registered, supplierGstin: supplierGstin, incl: incl);
      await _bill(db, s.supplier, [_soap(s.item, 100, discount: 10)]);
      final item = (await ItemRepo(db).byId(s.item))!;
      await db.close();
      return item;
    }

    test('without GST when the shop claims it back', () async {
      final i = await after();
      expect(i.purchasePrice, 90);
      expect(unitCostOf(i, registered: true), 90);
    });

    test('with GST in the item price when the item keeps it that way', () async {
      final i = await after(incl: true);
      expect(i.purchasePrice, 106.2);
      expect(unitCostOf(i, registered: true), closeTo(90, 0.001));
    });

    test('with GST in the cost when the shop is not registered', () async {
      final i = await after(registered: false);
      expect(unitCostOf(i, registered: false), closeTo(106.2, 0.001));
    });

    test('with GST in the cost when the supplier has no GSTIN', () async {
      final i = await after(supplierGstin: '');
      expect(unitCostOf(i, registered: true), closeTo(106.2, 0.001));
    });
  });

  test('a different price is offered, not taken, and past profit stays', () async {
    final db = memoryDb();
    final s = await _shop(db, price: 100);
    final items = ItemRepo(db);
    // A sale from before costs were kept on lines.
    final sale = await db.into(db.txns).insert(
        TxnsCompanion.insert(type: TxnType.saleInvoice.name, date: DateTime(2026, 11, 1)));
    await db.into(db.txnLines).insert(TxnLinesCompanion.insert(txnId: sale, name: 'Soap', itemId: Value(s.item)));

    final bill = await _bill(db, s.supplier, [
      _soap(s.item, 110, qty: 5),
      _soap(s.item, 130, qty: 5),
      _soap(s.item, 0, qty: 1), // free
      _soap(s.item, 1200, qty: 1, unit: 'BOX'),
    ]);
    expect((await items.byId(s.item))!.purchasePrice, 100);
    final change = (await TxnRepo(db).purchasePriceChanges(bill)).single;
    expect(change.price, 120);

    // An older bill entered late doesn't bring its price back.
    final late = await _bill(db, s.supplier, [_soap(s.item, 80)], date: DateTime(2026, 10, 1), number: 2);
    expect(await TxnRepo(db).purchasePriceChanges(late), isEmpty);

    await items.saveAll([ItemsCompanion(id: Value(s.item), purchasePrice: Value(change.price))]);
    expect((await items.byId(s.item))!.purchasePrice, 120);
    final line = await (db.select(db.txnLines)..where((l) => l.txnId.equals(sale))).getSingle();
    expect(line.unitCost, 100);
    expect(await TxnRepo(db).purchasePriceChanges(bill), isEmpty);
    await db.close();
  });

  for (final size in const [Size(360, 740), Size(1280, 900)]) {
    testWidgets('the price update dialog also changes the sale price at ${size.width.round()} px', (tester) async {
      final db = memoryDb();
      final s = await _shop(db, price: 100);
      final bill = await _bill(db, s.supplier, [_soap(s.item, 120)]);
      await pumpScreen(
          tester,
          db,
          Consumer(
              builder: (context, ref, _) => Scaffold(
                  body: TextButton(onPressed: () => offerPriceUpdates(context, ref, bill), child: const Text('Go')))),
          size: size);
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(find.text('Update purchase price?'), findsOneWidget);
      expect(find.textContaining('Soap: ₹100.00 to ₹120.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byKey(const Key('new-sale-price-0')), '180');
      await tester.tap(find.byKey(const Key('update-prices')));
      await tester.pumpAndSettle();
      final item = (await ItemRepo(db).byId(s.item))!;
      expect((item.purchasePrice, item.salePrice), (120, 180));
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });
  }

  test('the same supplier bill number is found whatever its case and spaces', () async {
    final db = memoryDb();
    final s = await _shop(db);
    final repo = TxnRepo(db);
    final id = await _bill(db, s.supplier, [_soap(s.item, 100)], refNo: 'GW/ 441');
    expect((await repo.sameSupplierBill(s.supplier, 'gw/441 '))?.id, id);
    expect(await repo.sameSupplierBill(s.supplier, 'gw/441', except: id), isNull);
    expect(await repo.sameSupplierBill(s.supplier, ''), isNull);
    expect(await repo.sameSupplierBill(s.supplier + 1, 'gw/441'), isNull);
    await repo.setStatus(id, 'cancelled');
    expect(await repo.sameSupplierBill(s.supplier, 'gw/441'), isNull);
    await db.close();
  });

  test('cancelling reopens the order it came from, and restoring closes it', () async {
    final db = memoryDb();
    final s = await _shop(db);
    final repo = TxnRepo(db);
    final order = await db.into(db.txns).insert(
        TxnsCompanion.insert(type: TxnType.purchaseOrder.name, date: DateTime(2026, 11, 1)));
    final bill = await repo.save(
        TxnsCompanion.insert(type: TxnType.purchaseBill.name, date: DateTime(2026, 12, 1), partyId: Value(s.supplier)),
        const [],
        convertedFromId: order);
    Future<String> status() async => (await repo.load(order))!.txn.status;
    expect(await status(), 'converted');
    await repo.setStatus(bill, 'cancelled');
    expect(await status(), 'active');
    // Binning and restoring the cancelled bill leaves the order open.
    await repo.delete(bill);
    await repo.restore(bill);
    expect(await status(), 'active');
    await repo.setStatus(bill, 'active');
    expect(await status(), 'converted');
    await db.close();
  });

  test('quantities keep 3 decimals in fields', () {
    expect(qtyInput(0.125), '0.125');
    expect(qtyInput(2.5), '2.5');
    expect(qtyInput(1200), '1200');
    expect(qtyInput(0), '');
  });

  testWidgets('opening and closing a line keeps its quantity, rate and discount', (tester) async {
    // ₹50 off 3 x 333.333, kept as a long percentage.
    final line = LineDraft(name: 'Rice', qty: 0.125, rate: 333.3333, discountPercent: 5.000005, taxRate: 0);
    LineEditResult? result;
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () async => result = await showLineEditor(context, line, interState: false),
                    child: const Text('Go'))))));
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(find.text('0.125'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Item name'), 'Basmati rice');
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    expect(result!.line!.name, 'Basmati rice');
    expect((result!.line!.qty, result!.line!.rate, result!.line!.discountPercent), (0.125, 333.3333, 5.000005));

    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Discount %'), '10');
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    expect(result!.line!.discountPercent, 10);
  });

  test('a scanned code finds one item only', () async {
    final db = memoryDb();
    final repo = ItemRepo(db);
    for (final (name, code) in [('A', '8901'), ('B', 'X1'), ('C', 'x1')]) {
      await repo.save(ItemsCompanion.insert(name: name, code: Value(code)));
    }
    final items = await repo.all();
    expect(itemByCode(items, ' 8901')?.name, 'A');
    expect(itemByCode(items, '890'), isNull);
    expect(itemByCode(items, 'x1'), isNull);
    expect(itemByCode(items, ''), isNull);
    await db.close();
  });

  testWidgets('a sale started from an item has it on the first line', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    await pumpScreen(tester, db, TxnFormScreen(type: TxnType.saleInvoice, itemId: ids.item),
        size: const Size(1280, 900));
    expect(find.text('Steel bottle'), findsOneWidget);
    expect(find.text('590.00'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });
}
