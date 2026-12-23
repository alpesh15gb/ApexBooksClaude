import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/gst_filing.dart';
import 'package:apexbooks/data/insights.dart';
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
      toAccountId: null,
      paymentMode: 'Cash',
      category: category,
      notes: '',
      terms: '',
      status: status,
      linkedTxnId: null,
      createdAt: date,
      updatedAt: date,
    );

Party _party(int id, String name, {double creditLimit = 0}) => Party(
      id: id,
      name: name,
      partyType: 'customer',
      phone: '',
      email: '',
      gstin: '',
      stateCode: '27',
      billingAddress: '',
      shippingAddress: '',
      openingBalance: 0,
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
    expect(s.attentionCount, 3);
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

  test('receivable ageing buckets unpaid invoices by invoice age', () {
    final txns = [
      _txn(1, date: DateTime(2026, 12, 1), total: 100, taxable: 100),
      _txn(2, date: DateTime(2026, 10, 20), total: 200, taxable: 200),
      _txn(3, date: DateTime(2026, 7, 1), total: 300, taxable: 300),
      _txn(4, date: DateTime(2026, 7, 1), total: 400, taxable: 400, paid: 400),
    ];
    final b = receivableAgeing(txns, {1: 100, 2: 200, 3: 300, 4: 0}, now: _now);
    expect(b.map((x) => x.amount), [100, 200, 0, 300]);
    expect(b.map((x) => x.count), [1, 1, 0, 1]);
  });
}
