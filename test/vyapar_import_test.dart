import 'dart:io';

import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/import/sqlite_reader.dart';
import 'package:apexbooks/data/import/vyapar_import.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:archive/archive.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds an SQLite file with [statements] and returns its bytes. Everything
/// in these tests is made-up data shaped like a Vyapar company file.
Future<Uint8List> buildSqlite(List<String> statements) async {
  final dir = await Directory.systemTemp.createTemp('vyp_test');
  final file = File('${dir.path}/company.vyp');
  final db = NativeDatabase.memory();
  final conn = DatabaseConnection(db);
  final exec = conn.executor;
  await exec.ensureOpen(_NoUser());
  for (final s in statements) {
    await exec.runCustom(s);
  }
  await exec.runCustom("VACUUM INTO '${file.path}'");
  await exec.close();
  final bytes = await file.readAsBytes();
  await dir.delete(recursive: true);
  return bytes;
}

class _NoUser extends QueryExecutorUser {
  @override
  int get schemaVersion => 1;
  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

const vyaparSchema = [
  '''CREATE TABLE kb_firms (firm_id integer primary key autoincrement, firm_name varchar(256) UNIQUE,
      firm_email varchar(256), firm_phone varchar(20), firm_address varchar(256), firm_gstin_number varchar(32) default '',
      firm_state varchar(32) default '', firm_bank_name VARCHAR(32) DEFAULT '', firm_bank_account_number VARCHAR(32) DEFAULT '',
      firm_bank_ifsc_code VARCHAR(32) DEFAULT '', firm_business_category varchar(50) default '', firm_pincode varchar(10) default '',
      firm_signature integer default null)''',
  '''CREATE TABLE kb_paymentTypes(paymentType_id integer primary key autoincrement, paymentType_type varchar(30) DEFAULT 'BANK',
      paymentType_name varchar(30) UNIQUE, paymentType_bankName varchar(30) DEFAULT '', paymentType_accountNumber varchar(30) DEFAULT '',
      paymentType_opening_balance double default 0, pt_bank_ifsc_code varchar(30) default '', pt_bank_upi_id varchar(30) default '')''',
  '''CREATE TABLE kb_tax_code ( tax_code_id integer primary key autoincrement, tax_code_name varchar(32) unique, tax_rate double,
      tax_code_type integer default 0, tax_rate_type integer default 4)''',
  'CREATE TABLE kb_item_units(unit_id integer primary key autoincrement, unit_name varchar(50) unique, unit_short_name varchar(10) unique)',
  '''CREATE TABLE kb_items(item_id integer primary key autoincrement, item_name varchar(256), item_sale_unit_price double,
      item_purchase_unit_price double, item_stock_quantity double default 0, item_min_stock_quantity double default 0,
      item_type integer default 1, category_id integer default null, item_code varchar(32) unique default null,
      base_unit_id integer, secondary_unit_id integer, item_hsn_sac_code varchar(32) default '', item_tax_id INTEGER DEFAULT NULL,
      item_tax_type integer default 2, item_description varchar(256) default '', item_is_active integer default 1,
      item_tax_type_purchase integer default 2, item_mrp double default null, UNIQUE(item_name,item_type))''',
  '''CREATE TABLE kb_names( name_id integer primary key autoincrement, full_name varchar(50), phone_number varchar(11), email varchar(50),
      amount double, address varchar(2000), name_type integer default 1, name_gstin_number varchar(32) default '',
      name_state varchar(32) default '', name_shipping_address VARCHAR(2000) DEFAULT '', pincode varchar(10) default '',
      credit_limit integer default null, credit_limit_enabled integer default 0, name_is_active integer not null default 1,
      UNIQUE(full_name,name_type))''',
  '''CREATE TABLE kb_transactions (txn_id integer primary key autoincrement, txn_name_id integer, txn_cash_amount double,
      txn_balance_amount double, txn_type integer, txn_date date, txn_discount_amount double, txn_tax_amount double,
      txn_due_date date, txn_description varchar(1024), txn_payment_type_id integer default 1, txn_ref_number_char varchar(50) default '',
      txn_status integer default 1, txn_ac1_amount double default 0, txn_ac2_amount double default 0, txn_ac3_amount double default 0,
      txn_firm_id integer default null, txn_invoice_prefix varchar(10) default null, txn_tax_id INTEGER DEFAULT NULL,
      txn_display_name varchar(256) default '', txn_place_of_supply varchar(256) default '', txn_round_off_amount double default 0,
      txn_prefix_id integer default null, txn_billing_address text default '', txn_shipping_address text default '',
      txn_category_id integer default null)''',
  '''CREATE TABLE kb_lineitems(lineitem_id integer primary key autoincrement, lineitem_txn_id integer, item_id integer, quantity double,
      priceperunit double, total_amount double, lineitem_tax_amount double default 0, lineitem_discount_amount double default 0,
      lineitem_unit_id integer, lineitem_tax_id integer default null, lineitem_description varchar(1024) default '',
      lineitem_additional_cess double default null, lineitem_free_quantity double default 0, lineitem_discount_percent double default 0)''',
  '''CREATE TABLE txn_payment_mapping (id integer primary key autoincrement, payment_id integer not null, cheque_id integer default null,
      txn_id integer not null, amount double default 0)''',
  'CREATE TABLE kb_linked_transactions (linked_id integer primary key autoincrement, txn_source_id integer NOT NULL, txn_destination_id integer NOT NULL)',
  '''CREATE TABLE kb_txn_links (txn_links_id integer primary key autoincrement, txn_links_txn_1_id integer,
      txn_links_txn_2_id integer, txn_links_amount double)''',
  '''CREATE TABLE kb_prefix (prefix_id integer primary key autoincrement, prefix_firm_id integer, prefix_txn_type integer default 1,
      prefix_value varchar(50) default '', prefix_is_default integer default 0)''',
  '''CREATE TABLE kb_bank_adjustments(bank_adj_id integer primary key autoincrement, bank_adj_bank_id integer, bank_adj_type integer,
      bank_adj_amount double default 0, bank_adj_date date, bank_adj_description varchar(1024) default '', bank_adj_to_bank_id integer)''',
  '''CREATE TABLE kb_cash_adjustments(cash_adj_id integer primary key autoincrement, cash_adj_type integer, cash_adj_amount double default 0,
      cash_adj_date date, cash_adj_description varchar(1024) default '')''',
  'CREATE TABLE kb_settings( setting_id integer primary key autoincrement, setting_key varchar(256), setting_value varchar(1024), unique(setting_key))',
];

List<String> _data() {
  final longText = List.filled(600, 'Long description. ').join();
  return [
    "INSERT INTO kb_firms VALUES (1, 'Demo Traders', 'hello@demo.test', '9000000001', '12 Market Road', '29ABCDE1234F1Z5', 'Karnataka', 'Demo Bank', '000111222', 'DEMO0001', 'Hardware', '560001', NULL)",
    "INSERT INTO kb_paymentTypes VALUES (1, 'CASH', 'Cash', '', '', 1000, '', ''), (2, 'CHEQUE', 'Cheque', '', '', 0, '', ''), (3, 'BANK', 'Demo Bank', 'Demo Bank', '000111222', 5000, 'DEMO0001', '')",
    "INSERT INTO kb_tax_code VALUES (21, 'IGST@18%', 18, 0, 3), (22, 'SGST@9%', 9, 0, 1), (23, 'CGST@9%', 9, 0, 2), (24, 'GST@18%', 18, 1, NULL)",
    "INSERT INTO kb_item_units VALUES (1, 'PIECES', 'Pcs'), (2, 'NUMBERS', 'Nos')",
    "INSERT INTO kb_items (item_id, item_name, item_sale_unit_price, item_purchase_unit_price, item_stock_quantity, item_type, item_code, base_unit_id, item_hsn_sac_code, item_tax_id, item_tax_type, item_description) VALUES (1, 'Widget', 100, 60, 12, 1, 'W1', 1, '8471', 24, 1, '$longText')",
    "INSERT INTO kb_items (item_id, item_name, item_sale_unit_price, item_purchase_unit_price, item_stock_quantity, item_type, base_unit_id, item_tax_id) VALUES (2, 'Repair visit', 500, 0, 0, 3, 2, 24)",
    // Enough filler items to push kb_items past one page.
    for (var i = 3; i < 260; i++)
      "INSERT INTO kb_items (item_id, item_name, item_sale_unit_price, item_purchase_unit_price, item_stock_quantity, item_type, base_unit_id) VALUES ($i, 'Spare part $i', $i, 1, 0, 1, 1)",
    "INSERT INTO kb_names (name_id, full_name, phone_number, amount, address, name_type, name_gstin_number, name_state) VALUES (1, 'Asha Stores', '9000000002', 426, '4 Lake View', 1, '', 'Karnataka')",
    "INSERT INTO kb_names (name_id, full_name, phone_number, amount, address, name_type, name_gstin_number, name_state) VALUES (2, 'Bharat Supplies', '9000000003', -408, '9 Ring Road', 1, '29AAAAA0000A1Z5', 'Karnataka')",
    "INSERT INTO kb_names (name_id, full_name, phone_number, amount, address, name_type, name_gstin_number, name_state) VALUES (3, 'Capital Traders', '9000000004', 118, 'Delhi', 1, '07BBBBB1111B1Z5', 'Delhi')",
    "INSERT INTO kb_names (name_id, full_name, amount, name_type) VALUES (4, 'Rent', 0, 2)",
    "INSERT INTO kb_prefix VALUES (1, 1, 1, 'DT/', 1)",
    // 1: opening receivable 500 for Asha.
    "INSERT INTO kb_transactions (txn_id, txn_name_id, txn_cash_amount, txn_balance_amount, txn_type, txn_date) VALUES (1, 1, 0, 500, 5, '2026-04-01 00:00:00')",
    // 2: sale to Asha, 2 widgets at 100 + 18% = 236, 100 paid (60 cash, 40 bank).
    "INSERT INTO kb_transactions (txn_id, txn_name_id, txn_cash_amount, txn_balance_amount, txn_type, txn_date, txn_ref_number_char, txn_prefix_id, txn_place_of_supply) VALUES (2, 1, 100, 136, 1, '2026-04-05 00:00:00', '1', 1, 'Karnataka')",
    "INSERT INTO kb_lineitems (lineitem_txn_id, item_id, quantity, priceperunit, total_amount, lineitem_tax_amount, lineitem_unit_id, lineitem_tax_id) VALUES (2, 1, 2, 100, 236, 36, 1, 24)",
    "INSERT INTO txn_payment_mapping (payment_id, txn_id, amount) VALUES (1, 2, 60), (3, 2, 40)",
    // 3: inter-state sale to Capital, 1 widget, IGST.
    "INSERT INTO kb_transactions (txn_id, txn_name_id, txn_cash_amount, txn_balance_amount, txn_type, txn_date, txn_ref_number_char, txn_prefix_id, txn_place_of_supply) VALUES (3, 3, 0, 118, 1, '2026-04-06 00:00:00', '2', 1, 'Delhi')",
    "INSERT INTO kb_lineitems (lineitem_txn_id, item_id, quantity, priceperunit, total_amount, lineitem_tax_amount, lineitem_unit_id, lineitem_tax_id) VALUES (3, 1, 1, 100, 118, 18, 1, 21)",
    // 4: purchase from Bharat, 10 widgets at 60 + 18% = 708, unpaid.
    "INSERT INTO kb_transactions (txn_id, txn_name_id, txn_cash_amount, txn_balance_amount, txn_type, txn_date, txn_ref_number_char) VALUES (4, 2, 0, 708, 2, '2026-04-07 00:00:00', 'BS/77')",
    "INSERT INTO kb_lineitems (lineitem_txn_id, item_id, quantity, priceperunit, total_amount, lineitem_tax_amount, lineitem_unit_id, lineitem_tax_id) VALUES (4, 1, 10, 60, 708, 108, 1, 24)",
    // 5: payment in from Asha, 200 into the bank with 10 discount.
    "INSERT INTO kb_transactions (txn_id, txn_name_id, txn_cash_amount, txn_balance_amount, txn_type, txn_date, txn_ref_number_char, txn_discount_amount) VALUES (5, 1, 200, 0, 3, '2026-04-10 00:00:00', '1', 10)",
    "INSERT INTO txn_payment_mapping (payment_id, txn_id, amount) VALUES (3, 5, 200)",
    // 6: payment out to Bharat, 300 cash.
    "INSERT INTO kb_transactions (txn_id, txn_name_id, txn_cash_amount, txn_balance_amount, txn_type, txn_date, txn_ref_number_char) VALUES (6, 2, 300, 0, 4, '2026-04-11 00:00:00', '1')",
    "INSERT INTO txn_payment_mapping (payment_id, txn_id, amount) VALUES (1, 6, 300)",
    // 7: rent expense 1000 cash.
    "INSERT INTO kb_transactions (txn_id, txn_name_id, txn_cash_amount, txn_balance_amount, txn_type, txn_date, txn_category_id) VALUES (7, 4, 1000, 0, 7, '2026-04-12 00:00:00', 4)",
    "INSERT INTO txn_payment_mapping (payment_id, txn_id, amount) VALUES (1, 7, 1000)",
    // 8: estimate converted into sale 2.
    "INSERT INTO kb_transactions (txn_id, txn_name_id, txn_cash_amount, txn_balance_amount, txn_type, txn_date, txn_ref_number_char, txn_status) VALUES (8, 1, 0, 236, 27, '2026-04-02 00:00:00', '1', 4)",
    "INSERT INTO kb_lineitems (lineitem_txn_id, item_id, quantity, priceperunit, total_amount, lineitem_tax_amount, lineitem_unit_id, lineitem_tax_id) VALUES (8, 1, 2, 100, 236, 36, 1, 24)",
    'INSERT INTO kb_linked_transactions (txn_source_id, txn_destination_id) VALUES (8, 2)',
    // Payment 5 was put on the opening balance and on sale 2; the last link points nowhere.
    'INSERT INTO kb_txn_links (txn_links_txn_1_id, txn_links_txn_2_id, txn_links_amount) VALUES (1, 5, 80), (5, 2, 130), (5, 99, 10)',
    // 9: cancelled invoice (does not count anywhere).
    "INSERT INTO kb_transactions (txn_id, txn_name_id, txn_cash_amount, txn_balance_amount, txn_type, txn_date, txn_ref_number_char) VALUES (9, 1, 0, 50, 65, '2026-04-13 00:00:00', '3')",
    "INSERT INTO kb_lineitems (lineitem_txn_id, item_id, quantity, priceperunit, total_amount, lineitem_unit_id) VALUES (9, 2, 1, 50, 50, 2)",
    // 10: a record type ApexBooks has no document for.
    "INSERT INTO kb_transactions (txn_id, txn_name_id, txn_cash_amount, txn_balance_amount, txn_type, txn_date) VALUES (10, 1, 0, 0, 60, '2026-04-14 00:00:00')",
    // Cash moved to the bank, and a cash top-up.
    "INSERT INTO kb_bank_adjustments VALUES (1, 3, 14, 400, '2026-04-15', 'Deposit', NULL)",
    "INSERT INTO kb_cash_adjustments VALUES (1, 19, 50, '2026-04-16', 'Found in drawer')",
    "INSERT INTO kb_settings VALUES (1, 'VYAPAR.TERMSANDCONDITIONS', 'Thanks for your business.')",
  ];
}

void main() {
  group('SqliteReader', () {
    test('reads rows, rowid aliases, overflow text and defaults from ALTER TABLE', () async {
      final bytes = await buildSqlite([
        "CREATE TABLE t (id integer primary key autoincrement, name text, price double, note text default 'x')",
        "INSERT INTO t (name, price) VALUES ('a', 1.5), ('b', 2)",
        "INSERT INTO t (name, price, note) VALUES ('c', -3, '${List.filled(3000, 'y').join()}')",
        'ALTER TABLE t ADD COLUMN qty integer default 7',
        "INSERT INTO t (name, price, qty) VALUES ('d', 9000000000, 1)",
      ]);
      final r = SqliteReader(bytes);
      final rows = r.rows('t');
      expect(rows.map((x) => x['id']), [1, 2, 3, 4]);
      expect(rows[0]['price'], 1.5);
      expect(rows[1]['note'], 'x');
      expect((rows[2]['note'] as String).length, 3000);
      expect(rows[0]['qty'], 7);
      expect(rows[3]['qty'], 1);
      expect(rows[3]['price'], 9000000000);
      expect(r.rows('missing'), isEmpty);
    });

    test('rejects files that are not SQLite', () {
      expect(() => SqliteReader(Uint8List.fromList(List.filled(200, 1))), throwsFormatException);
    });

    test('parses column names from CREATE TABLE', () {
      final cols = SqliteReader.parseColumns(
        'CREATE TABLE x (a integer primary key, "b c" text, d varchar(10) default \'q\', UNIQUE(a, d), foreign key(a) references y(z))',
      );
      expect(cols.map((c) => c.name), ['a', 'b c', 'd']);
      expect(cols.first.isRowid, isTrue);
      expect(cols.last.defaultValue, 'q');
    });
  });

  group('Vyapar import', () {
    late Uint8List vyp;
    setUpAll(() async => vyp = await buildSqlite([...vyaparSchema, ..._data()]));

    test('reads a .vyb zip and a bare .vyp the same way', () {
      final zip = Uint8List.fromList(ZipEncoder().encode(Archive()..add(ArchiveFile.bytes('Demo Traders.vyp', vyp))));
      expect(readVyaparBackup(zip).txns.length, readVyaparBackup(vyp).txns.length);
      expect(() => readVyaparBackup(Uint8List.fromList('hello'.codeUnits)), throwsFormatException);
    });

    test('maps business, parties, items and documents', () {
      final plan = readVyaparBackup(vyp);
      expect(plan.business.name, 'Demo Traders');
      expect(plan.business.stateCode, '29');
      expect(plan.business.pan, 'ABCDE1234F');
      expect(plan.business.terms, 'Thanks for your business.');
      expect(plan.invoicePrefix, 'DT/');
      expect(plan.parties.length, 3);
      expect(plan.items.length, 259);
      expect(plan.counts['Sale invoices'], 2);
      expect(plan.counts['Cancelled invoices'], 1);
      expect(plan.counts['Split payments'], 1);
      expect(plan.notes.any((n) => n.contains('Vyapar type 60')), isTrue);

      final widget = plan.items.firstWhere((i) => i.name.value == 'Widget');
      expect(widget.openingStock.value, 5); // 12 now = 5 + 10 bought - 3 sold
      expect(widget.taxRate.value, 18);
      expect(widget.unit.value, 'PCS');
      expect(widget.salePriceInclTax.value, isTrue);
      expect(widget.description.value.length, greaterThan(5000));
      expect(plan.items.firstWhere((i) => i.name.value == 'Repair visit').itemType.value, 'service');

      final supplier = plan.parties.firstWhere((p) => p.name.value == 'Bharat Supplies');
      expect(supplier.partyType.value, 'supplier');
      expect(plan.parties.firstWhere((p) => p.name.value == 'Asha Stores').openingBalance.value, 500);
      expect(plan.parties.firstWhere((p) => p.name.value == 'Capital Traders').stateCode.value, '07');

      final igstSale = plan.txns.firstWhere(
        (t) => t.type.value == 'saleInvoice' && t.number.present && t.number.value == 2,
      );
      expect(igstSale.interState.value, isTrue);
      expect(igstSale.igst.value, 18);
      expect(igstSale.prefix.value, 'DT/');
      final bill = plan.txns.firstWhere((t) => t.type.value == 'purchaseBill');
      expect(bill.refNo.value, 'BS/77');
      expect(bill.cgst.value + bill.sgst.value, 108);
      final estimate = plan.txns.firstWhere((t) => t.type.value == 'estimate');
      expect(estimate.status.value, 'converted');
      expect(plan.txns.firstWhere((t) => t.status.present && t.status.value == 'cancelled').type.value, 'saleInvoice');
      expect(plan.txns.firstWhere((t) => t.type.value == 'expense').category.value, 'Rent');
    });

    test('balances and stock after import match what Vyapar stored', () async {
      final plan = readVyaparBackup(vyp);
      final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      addTearDown(db.close);
      await db.into(db.appSettings).insert(AppSettingsCompanion.insert(key: 'app.theme', value: 'dark'));
      await applyVyaparImport(db, plan);
      final report = await checkVyaparImport(db, plan);
      for (final c in report.checks) {
        expect(c.ok, isTrue, reason: '${c.label}: ${c.expected} vs ${c.actual}');
      }
      expect(report.partyMismatches, isEmpty);
      expect(report.stockMismatches, isEmpty);

      // The links between payments and invoices come along too.
      final all = await db.select(db.txns).get();
      final settled = settleBooks(await db.select(db.parties).get(), all, await db.select(db.settlements).get());
      final asha = all.firstWhere((t) => t.type == 'saleInvoice' && t.number == 1);
      expect(settled.docs[asha.id], 6); // 236 less 60 cash, 40 bank and 130 linked
      expect(settled.opening[asha.partyId], 420);
      expect(plan.notes.where((n) => n.startsWith('1 link ')), hasLength(1));

      final accounts = await db.select(db.accounts).get();
      final txns = await db.select(db.txns).get();
      final bal = accountBalances(accounts, txns);
      final cash = accounts.firstWhere((a) => a.kind == 'cash');
      final bank = accounts.firstWhere((a) => a.name == 'Demo Bank');
      // 1000 opening + 50 top-up + 60 sale - 300 paid - 1000 rent - 400 deposited.
      expect(bal[cash.id], -590);
      // 5000 opening + 40 sale + 200 received (10 was discount) + 400 deposited.
      expect(bal[bank.id], 5640);
      expect(accounts.any((a) => a.name.contains('Cheque')), isFalse); // unused
      expect(await db.cashAccountId(), cash.id);

      final settings = {for (final s in await db.select(db.appSettings).get()) s.key: s.value};
      expect(settings['business.name'], 'Demo Traders');
      expect(settings['prefix.saleInvoice'], 'DT/');
      expect(settings['app.theme'], 'dark'); // preferences are kept
    });
  });

  test('a payment with a discount settles more than the money that moved', () {
    final d = DateTime(2026, 4, 1);
    final t = Txn(
      id: 1,
      type: TxnType.paymentIn.name,
      prefix: '',
      number: 1,
      refNo: '',
      date: d,
      partyId: 1,
      partyName: 'A',
      partyGstin: '',
      partyPhone: '',
      billingAddress: '',
      shippingAddress: '',
      placeOfSupply: '',
      interState: false,
      gross: 210,
      discount: 10,
      taxable: 210,
      cgst: 0,
      sgst: 0,
      igst: 0,
      additionalCharges: 0,
      roundOff: 0,
      total: 210,
      paid: 0,
      accountId: 2,
      paymentMode: 'UPI',
      category: '',
      notes: '',
      terms: '',
      status: 'active',
      createdAt: d,
      updatedAt: d,
    );
    expect(partyDelta(t), -210);
    expect(accountDelta(t, 2), 200);
    expect(cashAmount(t), 200);
  });
}
