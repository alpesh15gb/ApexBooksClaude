import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/gst_filing.dart';
import 'package:apexbooks/data/insights.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 12, 10);

Txn _txn(
  int id, {
  String type = 'saleInvoice',
  required DateTime date,
  DateTime? dueDate,
  int? partyId = 1,
  String partyName = 'Mehta Stores',
  double total = 1180,
  double taxable = 1000,
  double paid = 0,
  int? accountId,
  String category = '',
  String status = 'active',
  int? toAccountId,
}) =>
    Txn(
      id: id,
      type: type,
      prefix: 'INV',
      number: id,
      refNo: '',
      date: date,
      dueDate: dueDate,
      partyId: partyId,
      partyName: partyName,
      partyGstin: '',
      partyPhone: '',
      billingAddress: '',
      shippingAddress: '',
      placeOfSupply: '27',
      interState: false,
      gross: taxable,
      discount: 0,
      taxable: taxable,
      cgst: (total - taxable) / 2,
      sgst: (total - taxable) / 2,
      igst: 0,
      additionalCharges: 0,
      roundOff: 0,
      total: total,
      paid: paid,
      accountId: accountId,
      toAccountId: toAccountId,
      paymentMode: 'Cash',
      category: category,
      notes: '',
      terms: '',
      status: status,
      linkedTxnId: null,
      createdAt: date,
      updatedAt: date,
    );

Party _party(int id, String name, {double creditLimit = 0, double opening = 0}) => Party(
      id: id,
      name: name,
      partyType: 'customer',
      phone: '',
      email: '',
      gstin: '',
      stateCode: '27',
      billingAddress: '',
      shippingAddress: '',
      openingBalance: opening,
      openingDate: DateTime(2026, 1, 1),
      creditLimit: creditLimit,
      creditDays: 0,
      isActive: true,
      createdAt: DateTime(2026, 1, 1),
    );

Item _item(int id, String name, {double lowStockAlert = 0}) => Item(
      id: id,
      name: name,
      itemType: 'product',
      code: '',
      hsn: '7323',
      unit: 'PCS',
      secondUnit: '',
      secondUnitSize: 0,
      category: '',
      salePrice: 100,
      salePriceInclTax: false,
      purchasePrice: 60,
      purchasePriceInclTax: false,
      mrp: 0,
      taxRate: 18,
      openingStock: 0,
      lowStockAlert: lowStockAlert,
      description: '',
      isActive: true,
      createdAt: DateTime(2026, 1, 1),
    );

final _cash = Account(
  id: 1,
  name: 'Cash',
  kind: 'cash',
  bankName: '',
  accountNumber: '',
  ifsc: '',
  upiId: '',
  openingBalance: 5000,
  isActive: true,
);

Insights _build(List<Txn> txns,
    {List<Party>? parties,
    List<Item> items = const [],
    Map<int, double> stock = const {},
    Map<int, double> partyBalance = const {},
    Map<int, double> dues = const {},
    bool gst = false}) =>
    buildInsights(
      txns: txns,
      lines: const [],
      parties: parties ?? [_party(1, 'Mehta Stores'), _party(2, 'Shah Traders')],
      items: items,
      accounts: [_cash],
      stock: stock,
      partyBalance: partyBalance,
      dues: dues,
      gstRegistered: gst,
      now: _now,
    );

void main() {
  test('pctChange is null when there is nothing to compare with', () {
    expect(pctChange(150, 100), 50);
    expect(pctChange(50, 100), -50);
    expect(pctChange(10, 0), isNull);
  });

  test('nextReturnDue rolls to next month after the due day', () {
    final early = nextReturnDue(GstReturn.gstr1, DateTime(2026, 12, 5));
    expect(early.date, DateTime(2026, 12, 11));
    expect(early.daysLeft, 6);
    expect(early.period, 'Nov 2026');

    final late = nextReturnDue(GstReturn.gstr3b, DateTime(2026, 12, 21));
    expect(late.date, DateTime(2027, 1, 20));
    expect(late.period, 'Dec 2026');

    // A month marked as filed is no longer due.
    final filed = nextReturnDue(GstReturn.gstr1, DateTime(2026, 12, 5),
        settings: {GstReturn.gstr1.key(DateTime(2026, 11)): '2026-12-04'});
    expect(filed.date, DateTime(2027, 1, 11));
    expect(filed.period, 'Dec 2026');
  });

  test('monthly sales net credit notes and skip cancelled documents', () {
    final s = _build([
      _txn(1, date: DateTime(2026, 12, 2), total: 1180),
      _txn(2, date: DateTime(2026, 12, 3), total: 590, taxable: 500),
      _txn(3, type: 'saleReturn', date: DateTime(2026, 12, 4), total: 118, taxable: 100),
      _txn(4, date: DateTime(2026, 12, 5), total: 9999, status: 'cancelled'),
      _txn(5, date: DateTime(2026, 11, 3), total: 1000, taxable: 1000),
    ]);
    expect(s.months, hasLength(12));
    expect(s.months.last.sales, closeTo(1652, 0.01));
    expect(s.months[10].sales, closeTo(1000, 0.01));
    expect(s.salesMonth, closeTo(1652, 0.01));
    // 1 to 10 November had one sale of 1000.
    expect(s.salesSameDaysLastMonth, closeTo(1000, 0.01));
    expect(s.salesDelta, closeTo(65.2, 0.1));
  });

  test('cash in and out and month-end cash balance', () {
    final s = _build([
      _txn(1, date: DateTime(2026, 12, 2), total: 1180, paid: 1180, accountId: 1),
      _txn(2, type: 'expense', partyId: null, date: DateTime(2026, 12, 3), total: 300, accountId: 1, category: 'Rent'),
    ]);
    expect(s.months.last.moneyIn, closeTo(1180, 0.01));
    expect(s.months.last.moneyOut, closeTo(300, 0.01));
    expect(s.cashBank, closeTo(5000 + 1180 - 300, 0.01));
    expect(s.expensesMonth, closeTo(300, 0.01));
    expect(s.expenseByCategory.keys.first, 'Rent');
  });

  test('overdue, due this week, low stock and credit limit', () {
    final s = _build(
      [
        _txn(1, date: DateTime(2026, 11, 1), dueDate: DateTime(2026, 11, 15), total: 2000, taxable: 2000),
        _txn(2, partyId: 2, partyName: 'Shah Traders', date: DateTime(2026, 12, 1), dueDate: DateTime(2026, 12, 14), total: 500, taxable: 500),
        _txn(3, date: DateTime(2026, 12, 1), dueDate: DateTime(2026, 12, 30), total: 800, taxable: 800, paid: 800),
      ],
      parties: [_party(1, 'Mehta Stores', creditLimit: 1000), _party(2, 'Shah Traders')],
      items: [_item(1, 'Steel bottle', lowStockAlert: 10), _item(2, 'Lunch box', lowStockAlert: 5)],
      stock: {1: 3, 2: 20},
      partyBalance: {1: 2000, 2: 500},
      dues: {1: 2000, 2: 500, 3: 0},
    );
    expect(s.overdue.map((o) => o.txn.id), [1]);
    expect(s.overdue.first.daysLate, 25);
    expect(s.overdueTotal, 2000);
    expect(s.dueThisWeek.map((o) => o.txn.id), [2]);
    expect(s.lowStock.map((l) => l.item.name), ['Steel bottle']);
    expect(s.overLimit.single.over, 1000);
    expect(s.toCollect, 2500);
    expect(s.attentionCount(), 3);
    expect(s.attentionCount(withLowStock: false), 2);
    expect(s.tips.any((t) => t.kind == TipKind.overdue), isTrue);
  });

  test('top customers rank by this month\'s net sales', () {
    final s = _build([
      _txn(1, date: DateTime(2026, 12, 2), total: 3000, taxable: 3000),
      _txn(2, partyId: 2, partyName: 'Shah Traders', date: DateTime(2026, 12, 3), total: 1000, taxable: 1000),
    ]);
    expect(s.topCustomers.map((c) => c.name), ['Mehta Stores', 'Shah Traders']);
    expect(s.topCustomers.first.share, closeTo(0.75, 0.001));
    expect(s.tips.any((t) => t.kind == TipKind.concentration), isTrue);
  });

  test('GST due dates only for registered businesses', () {
    expect(_build(const []).gstDue, isEmpty);
    final due = _build(const [], gst: true).gstDue;
    expect(due.map((d) => d.title), ['GSTR-1', 'GSTR-3B']);
    expect(due.first.date, DateTime(2026, 12, 11));
  });

  test('a missed return with documents is overdue until it is marked as filed', () {
    final nov = _txn(1, date: DateTime(2026, 11, 5)), sep = _txn(2, date: DateTime(2026, 9, 5));
    final today = DateTime(2026, 12, 14);
    final d = nextReturnDue(GstReturn.gstr1, today, txns: [nov, sep]);
    // Nothing was ever marked as filed, so September is left alone.
    expect((d.period, d.date, d.daysLeft, d.when), ('Nov 2026', DateTime(2026, 12, 11), -3, 'Overdue by 3 days'));
    // Once August is marked, September was missed too. October had no sales.
    String key(int month) => GstReturn.gstr1.key(DateTime(2026, month));
    final aug = {key(8): '2026-09-10'};
    expect(nextReturnDue(GstReturn.gstr1, today, txns: [nov, sep], settings: aug).period, 'Sep 2026');
    expect(nextReturnDue(GstReturn.gstr1, today, txns: [nov, sep], settings: {...aug, key(9): '2026-12-14'}).period,
        'Nov 2026');
    // An expense is in GSTR-3B but not in GSTR-1.
    final expense = _txn(3, type: 'expense', date: DateTime(2026, 11, 5));
    expect(nextReturnDue(GstReturn.gstr1, today, txns: [expense]).isOverdue, isFalse);
    expect(nextReturnDue(GstReturn.gstr3b, DateTime(2026, 12, 21), txns: [expense]).when, 'Overdue by 1 day');
  });

  test('a quarterly filer has one return for three months', () {
    final t = _txn(1, date: DateTime(2026, 11, 5));
    DueDate due(GstReturn r, DateTime today, String state) => nextReturnDue(r, today,
        txns: [t], settings: {quarterlyKey: '1', 'business.stateCode': state});
    final g1 = due(GstReturn.gstr1, DateTime(2027, 1, 5), '27');
    expect((g1.period, g1.date), ('Oct to Dec 2026', DateTime(2027, 1, 13)));
    // Maharashtra files by the 22nd, Delhi by the 24th; without a state it stays open.
    expect(due(GstReturn.gstr3b, DateTime(2027, 1, 5), '27').date, DateTime(2027, 1, 22));
    expect(due(GstReturn.gstr3b, DateTime(2027, 1, 5), '07').date, DateTime(2027, 1, 24));
    final open = due(GstReturn.gstr3b, DateTime(2027, 1, 5), '');
    expect((open.either, dueDateText(open.date, either: open.either)), (true, '22 or 24 Jan 2027'));
  });

  test('expenses and cash compare with the same day last month', () {
    final s = _build([
      _txn(1, type: 'expense', partyId: null, date: DateTime(2026, 11, 4), total: 200, accountId: 1),
      _txn(2, type: 'expense', partyId: null, date: DateTime(2026, 11, 25), total: 700, accountId: 1),
      _txn(3, type: 'expense', partyId: null, date: DateTime(2026, 12, 4), total: 300, accountId: 1),
    ]);
    expect(s.expensesSameDaysLastMonth, 200);
    expect(s.expensesDelta, 50);
    // 5000 - 200 on 10 November, 5000 - 200 - 700 - 300 now.
    expect((s.cashBankSameDayLastMonth, s.cashBank), (4800, 3800));
  });

  test('ageing of both sides adds up to the party balances', () {
    final parties = [_party(1, 'Mehta Stores', opening: 500), _party(2, 'Shah Traders'), _party(3, 'Rao Supply', opening: -250)];
    final txns = [
      _txn(1, date: DateTime(2026, 12, 1), total: 100, taxable: 100),
      _txn(2, partyId: 2, date: DateTime(2026, 7, 1), total: 300, taxable: 300),
      _txn(3, partyId: 2, date: DateTime(2026, 12, 2), total: 200, taxable: 200),
      _txn(4, type: 'purchaseBill', partyId: 3, date: DateTime(2026, 11, 20), total: 400, taxable: 400),
    ];
    final dues = {1: 100.0, 2: 300.0, 3: 200.0, 4: 400.0};
    // Shah has 80 with us that no invoice took up, so 420 of 500 is left.
    final balances = {1: 600.0, 2: 420.0, 3: -650.0};
    final collect = partyAgeing(parties, txns, dues, balances, side: TxnSide.sale);
    expect(collect.fold(0.0, (a, r) => a + r.amount), 1020);
    expect([for (final r in collect.where((r) => r.txn == null)) (r.label, r.amount)],
        [('Opening balance', 500.0), ('Less: advances and other credit', -80.0)]);
    // The 80 comes off Shah's oldest invoice: 220 is left of 300.
    expect(ageingBuckets(collect, now: _now).map((b) => b.amount), [300, 0, 0, 720]);
    final pay = partyAgeing(parties, txns, dues, balances, side: TxnSide.purchase);
    expect(ageingBuckets(pay, now: _now).map((b) => b.amount), [400, 0, 0, 250]);
  });

  test('receivable ageing buckets unpaid invoices by invoice age', () {
    final txns = [
      _txn(1, date: DateTime(2026, 12, 1), total: 100, taxable: 100),
      _txn(2, date: DateTime(2026, 10, 20), total: 200, taxable: 200),
      _txn(3, date: DateTime(2026, 7, 1), total: 300, taxable: 300),
      _txn(4, date: DateTime(2026, 7, 1), total: 400, taxable: 400, paid: 400),
    ];
    final b = ageingBuckets(
        partyAgeing([_party(1, 'Mehta Stores')], txns, {1: 100, 2: 200, 3: 300, 4: 0}, {1: 600}, side: TxnSide.sale),
        now: _now);
    expect(b.map((x) => x.amount), [100, 200, 0, 300]);
    expect(b.map((x) => x.count), [1, 1, 0, 1]);
  });
}
