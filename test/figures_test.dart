import 'package:apexbooks/core/format.dart';
import 'package:apexbooks/core/gst.dart';
import 'package:apexbooks/data/backup.dart';
import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/gst_reports.dart';
import 'package:apexbooks/data/import/vyapar_import.dart';
import 'package:apexbooks/data/item_costs.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/purchases/purchase_logic.dart';
import 'package:apexbooks/features/transactions/doc_draft.dart';
import 'package:apexbooks/features/transactions/last_rates.dart';
import 'package:apexbooks/features/transactions/returns.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'vyapar_import_test.dart' as v;

const _gstin = '27AAPFU0939F1ZV';

void main() {
  late AppDatabase db;
  late TxnRepo repo;
  var number = 0;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = TxnRepo(db);
    number = 0;
    await SettingsRepo(db).saveBusiness(const BusinessProfile(name: 'T', gstin: _gstin, stateCode: '27'));
  });
  tearDown(() => db.close());

  Future<int> item({double cost = 0, double opening = 0}) => ItemRepo(db).save(ItemsCompanion.insert(
      name: 'Soap', taxRate: const Value(18), purchasePrice: Value(cost), openingStock: Value(opening)));

  LineDraft line(int id, double qty, double rate, {String unit = 'PCS', double factor = 1}) =>
      LineDraft(itemId: id, name: 'Soap', unit: unit, unitFactor: factor, qty: qty, rate: rate, taxRate: 18);

  Future<int> doc(TxnType t, List<LineDraft> l, int day, {String? gstin, int? from}) => repo.save(
        docCompanion(
          type: t,
          prefix: t.defaultPrefix,
          number: ++number,
          refNo: '',
          date: DateTime(2026, 11, day),
          partyName: 'X',
          placeOfSupply: '27',
          interState: false,
          totals: totalsFor(l, interState: false, roundOff: false),
          paid: 0,
          paymentMode: 'Cash',
          notes: '',
          terms: '',
        ).copyWith(partyGstin: Value(gstin ?? (t.side == TxnSide.purchase ? _gstin : ''))),
        [for (final x in l) x.toCompanion(false)],
        convertedFromId: from,
      );

  Future<double> stock(int id) async =>
      stockLevels(await ItemRepo(db).all(), await repo.stockMovements(), await repo.adjustmentTotals())[id]!;

  Future<ProfitLoss> profit() async => buildProfitLoss(
      await repo.all(), await repo.allLines(), await ItemRepo(db).all(),
      from: DateTime(2026, 11), to: DateTime(2026, 11, 30), registered: true,
      adjustments: await db.select(db.stockAdjustments).get());

  Future<ItemCosts> costs({DateTime? until}) async => ItemCosts.fromBooks(
      await repo.all(), await repo.allLines(), await ItemRepo(db).all(),
      registered: true, adjustments: await db.select(db.stockAdjustments).get(), until: until);

  Future<Item> only() async => (await ItemRepo(db).all()).single;

  group('CGST and SGST', () {
    test('are equal on every price', () {
      for (var p = 1; p <= 20000; p++) {
        for (final r in [5.0, 18.0, 40.0]) {
          for (final incl in [false, true]) {
            final c = calcLine(LineInput(qty: 1, rate: p / 100, taxRate: r, priceIncludesTax: incl), interState: false);
            if (c.cgst != c.sgst) fail('$p at $r: ${c.cgst} and ${c.sgst}');
            // A price with GST is what the customer pays, to the paisa.
            if (incl && round2(c.total) != p / 100) fail('$p at $r with GST comes to ${c.total}');
          }
        }
      }
    });

    test('are equal on an expense, which keeps its total', () {
      for (var p = 1; p <= 5000; p++) {
        final s = expenseTaxSplit(p / 100, 18);
        expect(s.cgst, s.sgst);
        expect(round2(s.taxable + s.cgst + s.sgst), p / 100);
      }
    });
  });

  group('units', () {
    test('2 boxes of 12 add 24 pieces, and a return takes them back', () async {
      final id = await item(cost: 10);
      await doc(TxnType.purchaseBill, [line(id, 2, 120, unit: 'BOX', factor: 12)], 1);
      expect(await stock(id), 24);
      expect((await costs()).of(await only()), 10);
      await doc(TxnType.saleInvoice, [line(id, 5, 20)], 2);
      expect(await stock(id), 19);
      expect((await profit()).costOfGoodsSold, 50);
      final box = line(id, 2, 120, unit: 'BOX', factor: 12);
      final left = linesToReturn([box], {returnKey(id, 'Soap'): 12});
      expect((left.single.qty, left.single.unit), (1, 'BOX'));
      expect(returnedTooMuch([box], const {}, [line(id, 24, 10)], purchase: true), isEmpty);
      expect(returnedTooMuch([box], const {}, [line(id, 25, 10)], purchase: true), hasLength(1));
    });

    test('changing the unit changes the item price, not a typed one', () async {
      final l = LineDraft(itemId: 1, name: 'Soap', unit: 'PCS', rate: 10, rateFromItem: true)..setUnit('BOX', 12);
      expect((l.rate, l.unitFactor), (120, 12));
      l.setUnit('PCS', 1);
      expect(l.rate, 10);
      final typed = LineDraft(itemId: 1, name: 'Soap', unit: 'PCS', rate: 11)..setUnit('BOX', 12);
      expect(typed.rate, 11);
      expect(LineDraft.fromJson(typed.toJson().cast<String, dynamic>()).unitFactor, 12);
      final past = PastRate(rate: 120, includesTax: false, date: DateTime(2026), number: '1', unitFactor: 12);
      expect(past.rateFor(LineDraft(name: 'Soap', unit: 'PCS')), 10);
    });

    test('are in a backup only when used, and come back', () async {
      final id = await item(cost: 10);
      await doc(TxnType.purchaseBill, [line(id, 2, 120)], 1);
      final plain = await exportBackup(db);
      expect(plain.contains('unitFactor'), isFalse);
      expect(plain.contains('secondUnit'), isFalse);
      await ItemRepo(db).save(
          ItemsCompanion(id: Value(id), secondUnit: const Value('BOX'), secondUnitSize: const Value(12)));
      await doc(TxnType.purchaseBill, [line(id, 1, 120, unit: 'BOX', factor: 12)], 2);
      final full = await exportBackup(db);
      final other = AppDatabase(NativeDatabase.memory());
      addTearDown(other.close);
      await restoreBackup(other, full);
      final i = (await ItemRepo(other).all()).single;
      expect((i.secondUnit, i.secondUnitSize), ('BOX', 12));
      expect([for (final l in await TxnRepo(other).allLines()) l.unitFactor], [1, 12]);
      await restoreBackup(other, plain);
      expect([for (final l in await TxnRepo(other).allLines()) l.unitFactor], [1]);
    });
  });

  group('cost of what was sold', () {
    test('is what the bills say: bought at 100 and 150, all sold', () async {
      final id = await item();
      await doc(TxnType.purchaseBill, [line(id, 10, 100)], 1);
      await doc(TxnType.purchaseBill, [line(id, 10, 150)], 2);
      await doc(TxnType.saleInvoice, [line(id, 20, 160)], 3);
      final pl = await profit();
      expect((pl.costOfGoodsSold, pl.grossProfit), (2500, 700));
    });

    test('is the average on the day of the sale; a later price does not change it', () async {
      final id = await item();
      await doc(TxnType.purchaseBill, [line(id, 10, 100)], 1);
      await doc(TxnType.saleInvoice, [line(id, 5, 160)], 2);
      await doc(TxnType.purchaseBill, [line(id, 5, 200)], 3);
      expect((await profit()).costOfGoodsSold, 500);
      expect((await costs()).of(await only()), 150);
      expect((await costs(until: DateTime(2026, 11, 2))).of(await only()), 100);
    });

    test('of opening stock is the price it had, also after the price moved on', () async {
      final id = await item(cost: 80, opening: 10);
      await doc(TxnType.purchaseBill, [line(id, 10, 120)], 1);
      await ItemRepo(db).save(ItemsCompanion(id: Value(id), purchasePrice: const Value(120)));
      await doc(TxnType.saleInvoice, [line(id, 10, 160)], 2);
      expect((await profit()).costOfGoodsSold, 1000);
    });

    test('of goods billed after they were sold is the bill\'s', () async {
      final id = await item(cost: 70);
      await doc(TxnType.saleInvoice, [line(id, 4, 160)], 1);
      await doc(TxnType.purchaseBill, [line(id, 10, 100)], 2);
      expect((await profit()).costOfGoodsSold, 400);
    });

    test('holds GST that cannot be claimed', () async {
      final id = await item();
      await doc(TxnType.purchaseBill, [line(id, 10, 100)], 1, gstin: '');
      await doc(TxnType.saleInvoice, [line(id, 1, 160)], 2);
      expect((await profit()).costOfGoodsSold, 118);
    });

    test('is the same worked out from the few columns the home page loads', () async {
      final id = await item(cost: 80, opening: 3);
      await doc(TxnType.purchaseBill, [line(id, 2, 1200, unit: 'BOX', factor: 12)], 1);
      await doc(TxnType.saleInvoice, [line(id, 5, 160)], 2);
      await doc(TxnType.purchaseReturn, [line(id, 1, 1200, unit: 'BOX', factor: 12)], 3);
      final all = await costs();
      final few = ItemCosts.fromMoves(await repo.costMoves(registered: true), await ItemRepo(db).all(), registered: true);
      final i = await only();
      expect(few.of(i), closeTo(all.of(i), 1e-9));
      for (final l in await repo.allLines()) {
        expect(few.ofLine(l, i), all.ofLine(l, i));
      }
    });
  });

  test('an open challan takes stock out once, also after it is billed', () async {
    final id = await item(cost: 10, opening: 50);
    final challan = await doc(TxnType.deliveryChallan, [line(id, 20, 20)], 2);
    expect(await stock(id), 30);
    final bill = await doc(TxnType.saleInvoice, [line(id, 20, 20)], 3, from: challan);
    expect(await stock(id), 30);
    await repo.setStatus(bill, 'cancelled');
    expect(await stock(id), 30, reason: 'the challan is open again');
  });

  group('a Vyapar bill with discount and GST on the whole bill', () {
    Future<void> check(String discount, String tax, String balance, List<double> prices,
        (double, double, double, double, double) want) async {
      final gross = prices.fold(0.0, (a, b) => a + b);
      final plan = readVyaparBackup(await v.buildSqlite([
        ...v.vyaparSchema,
        "INSERT INTO kb_firms (firm_id, firm_name, firm_gstin_number, firm_state) VALUES (1,'D','29ABCDE1234F1Z5','Karnataka')",
        "INSERT INTO kb_paymentTypes (paymentType_id, paymentType_type, paymentType_name) VALUES (1,'CASH','Cash')",
        "INSERT INTO kb_tax_code VALUES (24, 'GST@18%', 18, 1, NULL)",
        "INSERT INTO kb_items (item_id, item_name, item_type) VALUES (1,'W',1)",
        "INSERT INTO kb_names (name_id, full_name, amount, name_type, name_state) VALUES (1,'A',$balance,1,'Karnataka')",
        "INSERT INTO kb_transactions (txn_id, txn_name_id, txn_cash_amount, txn_balance_amount, txn_type, txn_date, txn_ref_number_char, txn_discount_amount, txn_tax_amount, txn_tax_id) VALUES (1,1,0,$balance,1,'2026-11-05','1',$discount,$tax,24)",
        for (final p in prices)
          "INSERT INTO kb_lineitems (lineitem_txn_id, item_id, quantity, priceperunit, total_amount) VALUES (1,1,1,$p,$p)",
      ]));
      final t = plan.txns.first;
      expect((t.taxable.value, t.cgst.value, t.sgst.value, t.additionalCharges.value, t.total.value), want);
      expect(t.gross.value, closeTo(gross, 0.001));
      double sum(double Function(TxnLinesCompanion l) f) => round2(plan.lines.fold(0.0, (a, l) => a + f(l)));
      expect(sum((l) => l.taxable.value), want.$1);
      expect(sum((l) => l.cgst.value), want.$2);
      expect(sum((l) => l.sgst.value), want.$3);
      expect(plan.lines.every((l) => l.taxRate.value == 18), isTrue);
      expect(plan.expectedSalesTax, round2(want.$2 + want.$3));
    }

    test('has its GST in the return', () => check('100', '162', '1062', [1000], (900, 81, 81, 0, 1062)));
    test('spreads both over the lines to the paisa',
        () => check('10', '16.18', '106.07', [33.33, 33.33, 33.23], (89.89, 8.09, 8.09, 0, 106.07)));
  });
}
