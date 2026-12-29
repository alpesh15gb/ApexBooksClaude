import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/gst_reports.dart';
import 'package:apexbooks/data/item_costs.dart';
import 'package:apexbooks/data/report_figures.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/items/item_logic.dart';
import 'package:apexbooks/features/sales/sales_logic.dart';
import 'package:apexbooks/pdf/pdf_actions.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

final _from = DateTime(2026, 11), _to = DateTime(2026, 11, 30);
const _gstin = '27AAPFU0939F1ZV';

void main() {
  late AppDatabase db;
  late TxnRepo repo;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = TxnRepo(db);
    await SettingsRepo(db).setMany({'business.gstin': _gstin});
  });
  tearDown(() => db.close());

  Future<int> item(String name, {double cost = 60, double sale = 100, bool saleIncl = false}) =>
      ItemRepo(db).save(ItemsCompanion.insert(
          name: name,
          purchasePrice: Value(cost),
          salePrice: Value(sale),
          salePriceInclTax: Value(saleIncl),
          taxRate: const Value(18)));

  /// A document inside the state; each line is (item, quantity, rate).
  Future<int> doc(TxnType type, List<(int?, double, double)> lines,
      {DateTime? date,
      int number = 1,
      String gstin = '',
      double charges = 0,
      double discount = 0,
      double paid = 0,
      double? amount,
      int? account}) {
    final double taxable = amount ?? lines.fold<double>(0, (a, l) => a + l.$2 * l.$3);
    final tax = amount == null ? taxable * 0.18 : 0.0;
    return repo.save(
      TxnsCompanion.insert(
        type: type.name,
        number: Value(number),
        date: date ?? DateTime(2026, 11, 5),
        partyName: const Value('Asha'),
        partyGstin: Value(gstin),
        taxable: Value(taxable),
        cgst: Value(tax / 2),
        sgst: Value(tax / 2),
        additionalCharges: Value(charges),
        discount: Value(discount),
        total: Value(taxable + tax + charges),
        paid: Value(paid),
        accountId: Value(account),
      ),
      [
        for (final (id, qty, rate) in lines)
          TxnLinesCompanion.insert(
            txnId: 0,
            itemId: Value(id),
            name: 'Line',
            qty: Value(qty),
            rate: Value(rate),
            taxRate: const Value(18),
            taxable: Value(qty * rate),
            cgst: Value(qty * rate * 0.09),
            sgst: Value(qty * rate * 0.09),
            total: Value(qty * rate * 1.18),
          ),
      ],
    );
  }

  Future<void> adjust(int itemId, double qty, String reason, DateTime date) => db.into(db.stockAdjustments).insert(
      StockAdjustmentsCompanion.insert(itemId: itemId, qty: qty, note: Value(reason), date: date));

  test('profit and loss counts purchase charges, payment discounts and lost stock', () async {
    final pen = await item('Pen');
    await doc(TxnType.saleInvoice, [(pen, 10, 100)]);
    await doc(TxnType.purchaseBill, [(pen, 20, 60)], charges: 50, gstin: _gstin);
    await doc(TxnType.purchaseReturn, [(pen, 1, 60)], charges: 20, gstin: _gstin);
    await doc(TxnType.paymentIn, const [], amount: 900, discount: 25);
    await doc(TxnType.paymentOut, const [], amount: 500, discount: 10);
    await adjust(pen, -2, 'Damaged', DateTime(2026, 11, 8));
    await adjust(pen, -5, 'Stock count', DateTime(2026, 11, 9));
    await adjust(pen, -3, 'Expired', DateTime(2026, 12, 9));
    final pl = buildProfitLoss(await repo.all(), await repo.allLines(), await db.select(db.items).get(),
        from: _from, to: _to, registered: true, adjustments: await db.select(db.stockAdjustments).get());
    expect((pl.netSales, pl.costOfGoodsSold), (1000, 600));
    expect((pl.purchaseCharges, pl.stockWrittenOff), (30, 120));
    expect(pl.grossProfit, 250); // 1000 - 600 - 30 - 120
    expect((pl.discountGiven, pl.discountReceived), (25, 10));
    expect(pl.netProfit, 235);
    expect(pl.noCostItems, isEmpty);
  });

  test('profit by bill and by item agree with the profit and loss', () async {
    final pen = await item('Pen'), pad = await item('Pad', cost: 0);
    await doc(TxnType.saleInvoice, [(pen, 10, 100), (pad, 1, 40)], charges: 15);
    await doc(TxnType.saleInvoice, [(null, 1, 70)], number: 2);
    await doc(TxnType.saleReturn, [(pen, 2, 100)]);
    final txns = await repo.all(), lines = await repo.allLines(), items = await db.select(db.items).get();
    final costs = ItemCosts.fromBooks(txns, lines, items, registered: true);
    final bills = billProfits(txns, lines, items, from: _from, to: _to, costs: costs);
    ProfitRow bill(String type, int number) => bills.firstWhere((b) => b.$1.type == type && b.$1.number == number).$2;
    expect((bill('saleInvoice', 1).sales, bill('saleInvoice', 1).cost, bill('saleInvoice', 1).profit), (1055, 600, 455));
    expect(bill('saleInvoice', 1).costMissing, isTrue);
    expect(bill('saleInvoice', 2).profit, 70);
    expect((bill('saleReturn', 1).sales, bill('saleReturn', 1).profit), (-200, -80));
    final byItem = itemProfits(txns, lines, items, from: _from, to: _to, costs: costs);
    expect((byItem[pen]!.qty, byItem[pen]!.sales, byItem[pen]!.cost, byItem[pen]!.profit), (8, 800, 480, 320));
    expect((byItem[pad]!.costMissing, byItem[typedInLines]!.sales), (true, 70));
    final pl = buildProfitLoss(txns, lines, items, from: _from, to: _to, registered: true);
    final profit = pl.netSales - pl.costOfGoodsSold;
    expect(profit, 445); // 455 + 70 - 80
    expect(bills.fold(0.0, (a, b) => a + b.$2.profit), profit);
    // Items leave out the 15 of extra charges.
    expect(byItem.values.fold(0.0, (a, r) => a + r.profit), profit - 15);
    expect(pl.noCostItems, {pad});
  });

  test('the item-wise totals keep a row for typed-in lines', () async {
    final pen = await item('Pen');
    await doc(TxnType.saleInvoice, [(pen, 10, 100), (null, 1, 70)]);
    final t = itemWiseTotals(await repo.all(), await repo.allLines(), from: _from, to: _to, side: TxnSide.sale);
    expect({for (final e in t.entries) e.key: e.value.amount}, {pen: 1000, typedInLines: 70});
  });

  test('stock value leaves out stock below zero and GST in the sale price', () async {
    final pen = await item('Pen'), pad = await item('Pad', cost: 10, sale: 118, saleIncl: true);
    final items = await db.select(db.items).get();
    final stock = {pen: -4.0, pad: 3.0};
    expect(stockValueAtCost(items, stock, ItemCosts.none()), 30);
    expect(stockValue(items, stock), 30, reason: 'the items screen shows the same');
    expect(stockValueAtSale(items, stock, registered: true), 300);
  });

  test('stock on a past date takes back what moved later', () async {
    final pen = await item('Pen');
    await doc(TxnType.purchaseBill, [(pen, 20, 60)], date: DateTime(2026, 11, 2));
    await doc(TxnType.saleInvoice, [(pen, 5, 100)], date: DateTime(2026, 11, 10, 15));
    await doc(TxnType.saleReturn, [(pen, 1, 100)], date: DateTime(2026, 11, 20));
    await adjust(pen, -3, 'Lost', DateTime(2026, 11, 25));
    final txns = await repo.all(), lines = await repo.allLines(), adj = await db.select(db.stockAdjustments).get();
    double on(int day) => stockOn(DateTime(2026, 11, day), {pen: 13}, txns, lines, adj)[pen]!;
    expect([on(1), on(2), on(9), on(10), on(20), on(25)], [0, 20, 20, 15, 16, 13]);
  });

  test('GST by rate and by supplier, for GSTR-2B', () async {
    final pen = await item('Pen');
    await doc(TxnType.saleInvoice, [(pen, 10, 100)]);
    await doc(TxnType.saleReturn, [(pen, 1, 100)]);
    await doc(TxnType.purchaseBill, [(pen, 10, 60)], gstin: _gstin);
    await doc(TxnType.purchaseReturn, [(pen, 1, 60)], gstin: _gstin);
    await doc(TxnType.purchaseBill, [(pen, 5, 60)], number: 2);
    final txns = await repo.all();
    final r = gstByRate(txns, await repo.allLines(), from: _from, to: _to);
    expect((r.sales[18]!.taxable, r.sales[18]!.tax), (900, 162));
    expect((r.purchases[18]!.taxable, r.purchases[18]!.tax), (540, 97.2));
    expect(r.unclaimed[18]!.taxable, 300);
    final s = purchaseGstBySupplier(txns, from: _from, to: _to).single;
    expect((s.gstin, s.docs.length, s.total.taxable, s.total.tax), (_gstin, 2, 540, 97.2));
  });

  test('cash at the start and end of a period', () async {
    final id = await AccountRepo(db).save(AccountsCompanion.insert(name: 'Till', openingBalance: const Value(1000)));
    await doc(TxnType.saleInvoice, [(null, 1, 100)], date: DateTime(2026, 10, 5), paid: 118, account: id);
    await doc(TxnType.saleInvoice, [(null, 1, 200)], number: 2, paid: 236, account: id);
    await doc(TxnType.expense, const [], amount: 50, account: id, date: DateTime(2026, 12, 1));
    final till = (await AccountRepo(db).all(includeInactive: true)).where((a) => a.id == id).toList();
    expect(cashBetween(till, await repo.all(), from: _from, to: _to), (opening: 1118, closing: 1354));
  });

  test('the due in 7 days chip counts today to a week ahead', () async {
    final id = await doc(TxnType.saleInvoice, [(null, 1, 100)]);
    final t = (await repo.load(id))!.txn;
    bool soon(int day, [double due = 118]) =>
        isDueSoon(t.copyWith(dueDate: Value(DateTime(2026, 11, day))), due, today: DateTime(2026, 11, 10, 18));
    expect([soon(9), soon(10), soon(17), soon(18), soon(12, 0)], [false, true, true, false, false]);
    expect(isActive(t), isTrue);
  });

  test('CSV opens in a spreadsheet as it is, without running text as a formula', () {
    expect(
      toCsv([
        ['=1+1', '+91 98', '-5.50', '-x', '@a', -12.5, 'a,b', 'say "hi"', '₹'],
      ]),
      '\uFEFF\'=1+1,\'+91 98,-5.50,\'-x,\'@a,-12.5,"a,b","say ""hi""",₹',
    );
  });
}
