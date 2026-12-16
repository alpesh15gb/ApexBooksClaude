// Made-up demo books for screenshots and manual checks. Never real data.
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/transactions/doc_draft.dart';
import 'package:drift/drift.dart';

/// Seeds a Maharashtra business with customers, suppliers, items, sales,
/// purchases, payments and expenses spread over the last few months.
Future<void> seedDemoBooks(AppDatabase db) async {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  DateTime ago(int days) => today.subtract(Duration(days: days));

  await db.batch((b) => b.insertAll(db.appSettings, [
        AppSettingsCompanion.insert(key: 'business.name', value: 'Shree Traders'),
        AppSettingsCompanion.insert(key: 'business.stateCode', value: '27'),
        AppSettingsCompanion.insert(key: 'business.gstin', value: '27AAPFU0939F1ZV'),
        AppSettingsCompanion.insert(key: 'business.phone', value: '9820012345'),
        AppSettingsCompanion.insert(key: 'business.address', value: '12 Market Road, Pune'),
      ]));

  final parties = PartyRepo(db);
  final items = ItemRepo(db);
  final txns = TxnRepo(db);
  final bank = await AccountRepo(db).save(AccountsCompanion.insert(name: 'HDFC Current', kind: const Value('bank')));

  Future<Party> party(String name, String phone, String state, {String type = 'customer', String gstin = ''}) async {
    final id = await parties.save(PartiesCompanion.insert(
      name: name,
      phone: Value(phone),
      stateCode: Value(state),
      partyType: Value(type),
      gstin: Value(gstin),
      billingAddress: Value('Shop 4, Main Street'),
    ));
    return (await parties.byId(id))!;
  }

  final customers = [
    await party('Kaveri Stores', '9876543210', '29', gstin: '29ABCDE1234F1Z5'),
    await party('Sai Enterprises', '9822011111', '27', gstin: '27AAACS1234K1Z2'),
    await party('Gupta General Store', '9811122233', '27'),
    await party('Mehta Distributors Private Limited', '9898989898', '24', gstin: '24AAFCM5678L1Z9'),
    await party('Anand Medicals', '9765432100', '27'),
    await party('Sharma Hardware', '9123456780', '27'),
  ];
  final suppliers = [
    await party('Bharat Steel Works', '9000011111', '27', type: 'supplier', gstin: '27AABCB1111M1Z1'),
    await party('Om Packaging', '9000022222', '27', type: 'supplier'),
    await party('National Plastics', '9000033333', '24', type: 'supplier', gstin: '24AAACN2222P1Z3'),
  ];

  Future<Item> item(String name, double sale, double purchase, double tax, String unit,
      {String hsn = '', double stock = 50, String category = ''}) async {
    final id = await items.save(ItemsCompanion.insert(
      name: name,
      salePrice: Value(sale),
      purchasePrice: Value(purchase),
      taxRate: Value(tax),
      unit: Value(unit),
      hsn: Value(hsn),
      openingStock: Value(stock),
      category: Value(category),
    ));
    return (await items.byId(id))!;
  }

  final catalogue = [
    await item('Steel bottle 1 L', 450, 300, 18, 'NOS', hsn: '7323', category: 'Kitchen'),
    await item('Lunch box 3 tier', 780, 520, 18, 'NOS', hsn: '7323', category: 'Kitchen'),
    await item('Pressure cooker 5 L', 2150, 1600, 12, 'NOS', hsn: '7615', stock: 12, category: 'Kitchen'),
    await item('Plastic chair', 640, 410, 18, 'PCS', hsn: '9401', stock: 4, category: 'Furniture'),
    await item('Water tank 500 L', 4800, 3900, 18, 'NOS', hsn: '3925', stock: 0, category: 'Storage'),
    await item('Packing tape', 45, 28, 18, 'ROL', hsn: '3919', stock: 300, category: 'Supplies'),
    await item('Copper wire 1.5 mm', 1850, 1500, 18, 'ROL', hsn: '7408', category: 'Electrical'),
    await item('LED bulb 9 W', 95, 60, 12, 'PCS', hsn: '8539', stock: 200, category: 'Electrical'),
  ];

  var saleNo = 1;
  var purchaseNo = 1;
  Future<int> doc(TxnType type, Party p, List<(Item, double)> lines, DateTime date,
      {double paidShare = 0, int dueDays = 15, int? number}) {
    final drafts = [for (final (it, q) in lines) LineDraft.fromItem(it, salePrice: type.usesSalePrice, qty: q)];
    final inter = isInterState('27', p.stateCode);
    final totals = totalsFor(drafts, interState: inter, roundOff: true);
    final n = number ?? (type.side == TxnSide.purchase ? purchaseNo++ : saleNo++);
    return txns.save(
      docCompanion(
        type: type,
        prefix: type.defaultPrefix,
        number: n,
        refNo: '',
        date: date,
        dueDate: type == TxnType.saleInvoice || type == TxnType.purchaseBill ? date.add(Duration(days: dueDays)) : null,
        party: p,
        partyName: '',
        placeOfSupply: p.stateCode,
        interState: inter,
        totals: totals,
        paid: totals.total * paidShare,
        accountId: paidShare > 0 ? 1 : null,
        paymentMode: 'Cash',
        notes: '',
        terms: '',
      ),
      [for (final l in drafts) l.toCompanion(inter)],
    );
  }

  final c = customers;
  final it = catalogue;
  await doc(TxnType.saleInvoice, c[0], [(it[0], 20), (it[1], 10)], ago(70), paidShare: 1);
  await doc(TxnType.saleInvoice, c[1], [(it[2], 4)], ago(55), paidShare: 1);
  await doc(TxnType.saleInvoice, c[3], [(it[6], 6), (it[7], 40)], ago(40), paidShare: 0);
  await doc(TxnType.saleInvoice, c[2], [(it[5], 60), (it[3], 6)], ago(30), paidShare: 0.5);
  await doc(TxnType.saleInvoice, c[4], [(it[7], 25)], ago(18), paidShare: 1);
  await doc(TxnType.saleInvoice, c[0], [(it[1], 12), (it[0], 30), (it[5], 20)], ago(9), paidShare: 0);
  await doc(TxnType.saleInvoice, c[5], [(it[6], 2), (it[7], 10)], ago(4), paidShare: 0);
  await doc(TxnType.saleInvoice, c[1], [(it[2], 2), (it[3], 4)], ago(1), paidShare: 1);
  await doc(TxnType.saleInvoice, c[3], [(it[0], 50)], today, paidShare: 0, dueDays: 30);
  await doc(TxnType.estimate, c[2], [(it[4], 2)], ago(3), number: 1);
  await doc(TxnType.saleReturn, c[0], [(it[0], 2)], ago(60), number: 1);

  final s = suppliers;
  await doc(TxnType.purchaseBill, s[0], [(it[0], 100), (it[1], 40)], ago(75), paidShare: 1);
  await doc(TxnType.purchaseBill, s[2], [(it[3], 30), (it[4], 3)], ago(35), paidShare: 0.4);
  await doc(TxnType.purchaseBill, s[1], [(it[5], 400)], ago(12), paidShare: 0, dueDays: 7);
  await doc(TxnType.purchaseOrder, s[0], [(it[2], 10)], ago(2), number: 1);

  var rcpt = 1;
  Future<void> payment(TxnType type, Party p, double amount, DateTime date, {String mode = 'UPI', int? account}) =>
      txns.save(
          TxnsCompanion(
            type: Value(type.name),
            prefix: Value(type.defaultPrefix),
            number: Value(rcpt++),
            date: Value(date),
            partyId: Value(p.id),
            partyName: Value(p.name),
            partyGstin: Value(p.gstin),
            partyPhone: Value(p.phone),
            total: Value(amount),
            paid: Value(amount),
            accountId: Value(account ?? bank),
            paymentMode: Value(mode),
          ),
          const []);
  await payment(TxnType.paymentIn, c[3], 10000, ago(20));
  await payment(TxnType.paymentIn, c[2], 1500, ago(6), mode: 'Cash', account: 1);
  await payment(TxnType.paymentOut, s[2], 8000, ago(10), mode: 'Bank Transfer');

  var exp = 1;
  Future<void> expense(String category, double amount, DateTime date, {String mode = 'Cash'}) => txns.save(
      TxnsCompanion(
        type: Value(TxnType.expense.name),
        prefix: const Value('EXP'),
        number: Value(exp++),
        date: Value(date),
        category: Value(category),
        gross: Value(amount),
        taxable: Value(amount),
        total: Value(amount),
        paid: Value(amount),
        accountId: Value(mode == 'Cash' ? 1 : bank),
        paymentMode: Value(mode),
      ),
      const []);
  await expense('Rent', 18000, ago(45), mode: 'Bank Transfer');
  await expense('Electricity', 2340, ago(28));
  await expense('Transport', 850, ago(8));
  await expense('Rent', 18000, ago(14), mode: 'Bank Transfer');
  await expense('Food & Refreshments', 420, ago(2));
}
