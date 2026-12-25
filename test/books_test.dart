import 'package:apexbooks/core/gst.dart';
import 'package:apexbooks/core/gstin.dart';
import 'package:apexbooks/data/backup.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/gst_reports.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

AppDatabase memoryDb() => AppDatabase(NativeDatabase.memory());

Future<int> saveDoc(
  AppDatabase db, {
  required TxnType type,
  required DateTime date,
  required int partyId,
  required String partyName,
  String partyGstin = '',
  required String pos,
  required bool inter,
  List<(int itemId, double qty, double rate, double taxRate)> lines = const [],
  double amount = 0,
  double paid = 0,
  int? accountId,
  int number = 1,
}) async {
  final inputs = [for (final l in lines) LineInput(qty: l.$2, rate: l.$3, taxRate: l.$4)];
  final totals = calcDoc(inputs, interState: inter, roundOff: false);
  final total = lines.isEmpty ? amount : totals.total;
  return TxnRepo(db).save(
    TxnsCompanion.insert(
      type: type.name,
      prefix: Value(type.defaultPrefix),
      number: Value(number),
      date: date,
      partyId: Value(partyId),
      partyName: Value(partyName),
      partyGstin: Value(partyGstin),
      placeOfSupply: Value(pos),
      interState: Value(inter),
      gross: Value(totals.gross),
      taxable: Value(totals.taxable),
      cgst: Value(totals.cgst),
      sgst: Value(totals.sgst),
      igst: Value(totals.igst),
      total: Value(total),
      paid: Value(paid),
      accountId: Value(accountId),
    ),
    [
      for (final l in lines)
        () {
          final c = calcLine(LineInput(qty: l.$2, rate: l.$3, taxRate: l.$4), interState: inter);
          return TxnLinesCompanion.insert(
            txnId: 0,
            itemId: Value(l.$1),
            name: 'Steel bottle',
            hsn: const Value('7323'),
            unit: const Value('PCS'),
            qty: Value(l.$2),
            rate: Value(l.$3),
            taxRate: Value(l.$4),
            taxable: Value(c.taxable),
            cgst: Value(c.cgst),
            sgst: Value(c.sgst),
            igst: Value(c.igst),
            total: Value(c.total),
          );
        }(),
    ],
  );
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late int customer, supplier, item, cash;
  final from = DateTime(2026, 11, 1);
  final to = DateTime(2026, 11, 30);
  final supplierGstin = '29AAPFU0939F1Z${Gstin.checkChar('29AAPFU0939F1Z')}';

  setUp(() async {
    db = memoryDb();
    cash = (await (db.select(db.accounts)).getSingle()).id;
    await SettingsRepo(db).set('business.gstin', '27AAPFU0939F1ZV');
    customer = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'Mehta Stores', gstin: const Value('27AAPFU0939F1ZV'), stateCode: const Value('27')));
    supplier = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'Bengaluru Metals', partyType: const Value('supplier'), gstin: Value(supplierGstin), stateCode: const Value('29')));
    item = await db.into(db.items).insert(ItemsCompanion.insert(
        name: 'Steel bottle',
        hsn: const Value('7323'),
        salePrice: const Value(500),
        purchasePrice: const Value(300),
        taxRate: const Value(18),
        openingStock: const Value(10)));

    await saveDoc(db,
        type: TxnType.purchaseBill,
        date: DateTime(2026, 11, 2),
        partyId: supplier,
        partyName: 'Bengaluru Metals',
        partyGstin: supplierGstin,
        pos: '27',
        inter: true,
        lines: [(item, 5, 300, 18)]);
    await saveDoc(db,
        type: TxnType.saleInvoice,
        date: DateTime(2026, 11, 5),
        partyId: customer,
        partyName: 'Mehta Stores',
        partyGstin: '27AAPFU0939F1ZV',
        pos: '27',
        inter: false,
        lines: [(item, 2, 500, 18)],
        paid: 180,
        accountId: cash);
    await saveDoc(db,
        type: TxnType.saleInvoice,
        date: DateTime(2026, 11, 8),
        partyId: customer,
        partyName: 'Mehta Stores',
        partyGstin: '27AAPFU0939F1ZV',
        pos: '27',
        inter: false,
        lines: [(item, 1, 500, 18)],
        number: 2);
    await saveDoc(db,
        type: TxnType.paymentIn,
        date: DateTime(2026, 11, 10),
        partyId: customer,
        partyName: 'Mehta Stores',
        pos: '',
        inter: false,
        amount: 1200,
        accountId: cash);
  });

  tearDown(() => db.close());

  Future<BooksSnapshot> snapshot(AppDatabase d) =>
      ProviderContainer(overrides: [databaseProvider.overrideWithValue(d)]).read(snapshotProvider.future);

  test('party balances, dues, stock and cash', () async {
    final s = await snapshot(db);
    expect(s.partyBalance[customer], 390);
    expect(s.partyBalance[supplier], -1770);
    final invoices = s.txns.where((t) => t.type == TxnType.saleInvoice.name).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    // The payment was not put on an invoice, so both stay open.
    expect(s.dueOf(invoices[0]), 1000);
    expect(s.dueOf(invoices[1]), 590);
    expect(s.stock[item], 12);
    expect(s.accountBalance[cash], 1380);
  });

  test('GSTR-1, GSTR-3B and profit and loss', () async {
    final s = await snapshot(db);
    final lines = await db.select(db.txnLines).get();
    final g1 = buildGstr1(s.txns, lines, from: from, to: to, businessState: '27');
    expect(g1.b2b.length, 2);
    expect(g1.b2cs, isEmpty);
    expect(g1.total.taxable, 1500);
    expect(g1.total.cgst, 135);
    expect(g1.total.sgst, 135);
    expect(g1.hsnB2b.values.single.qty, 3);

    final g3 = buildGstr3b(s.txns, lines, from: from, to: to, businessState: '27');
    expect(g3.outward.tax, 270);
    expect(g3.itc.igst, 270);
    expect(g3.payable.igst + g3.payable.cgst + g3.payable.sgst, 0);

    final pl = buildProfitLoss(s.txns, lines, s.allItems, from: from, to: to);
    expect(pl.sales, 1500);
    expect(pl.costOfGoodsSold, 900);
    expect(pl.directCosts, 0);
    expect(pl.grossProfit, 600);
  });

  test('profit and loss counts purchases that never become stock', () async {
    final service = await db
        .into(db.items)
        .insert(ItemsCompanion.insert(name: 'Courier', itemType: const Value('service')));
    Future<void> doc(TxnType type, DateTime date, List<(int?, double)> lines) {
      final taxable = lines.fold(0.0, (a, l) => a + l.$2);
      return TxnRepo(db).save(
        TxnsCompanion.insert(
          type: type.name,
          date: date,
          partyId: Value(supplier),
          partyName: const Value('Bengaluru Metals'),
          partyGstin: Value(supplierGstin),
          taxable: Value(taxable),
          igst: Value(taxable * 0.18),
          total: Value(taxable * 1.18),
        ),
        [
          for (final l in lines)
            TxnLinesCompanion.insert(
              txnId: 0,
              itemId: Value(l.$1),
              name: 'Line',
              rate: Value(l.$2),
              taxRate: const Value(18),
              taxable: Value(l.$2),
              igst: Value(l.$2 * 0.18),
              total: Value(l.$2 * 1.18),
            ),
        ],
      );
    }

    // Typed-in hosting, a saved service, and stock on one bill.
    await doc(TxnType.purchaseBill, DateTime(2026, 11, 12), [(null, 200), (service, 100), (item, 300)]);
    await doc(TxnType.purchaseReturn, DateTime(2026, 11, 14), [(null, 50), (item, 300)]);
    await doc(TxnType.purchaseBill, DateTime(2026, 12, 1), [(null, 999)]);

    final s = await snapshot(db);
    final lines = await db.select(db.txnLines).get();
    final pl = buildProfitLoss(s.txns, lines, s.allItems, from: from, to: to);
    expect(pl.directCosts, 250);
    expect(pl.costOfGoodsSold, 900);
    expect(pl.grossProfit, 350);
    expect(pl.netProfit, 350);
  });

  test('GSTR-3B counts GST on expenses from registered suppliers as input credit', () async {
    Future<void> expense(String gstin) => TxnRepo(db).save(
          TxnsCompanion.insert(
            type: TxnType.expense.name,
            date: DateTime(2026, 11, 12),
            partyName: const Value('Office rent'),
            partyGstin: Value(gstin),
            category: const Value('Rent'),
            accountId: Value(cash),
            taxable: const Value(1000),
            cgst: const Value(90),
            sgst: const Value(90),
            total: const Value(1180),
            paid: const Value(1180),
          ),
          const [],
        );
    await expense(supplierGstin);
    await expense('');
    final s = await snapshot(db);
    final lines = await db.select(db.txnLines).get();
    final g3 = buildGstr3b(s.txns, lines, from: from, to: to, businessState: '27');
    expect(g3.itc.igst, 270);
    expect(g3.itc.cgst, 90);
    expect(g3.itc.sgst, 90);
  });

  test('backup restores the same books into a new database', () async {
    final json = await exportBackup(db);
    expect(inspectBackup(json).txns, 4);
    final other = memoryDb();
    addTearDown(other.close);
    await restoreBackup(other, json);
    final s = await snapshot(other);
    expect(s.partyBalance[customer], 390);
    expect(s.stock[item], 12);
    expect(s.accountBalance[cash], 1380);
    expect(() => inspectBackup('{"format":"other"}'), throwsFormatException);
  });
}
