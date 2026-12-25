import 'dart:convert';

import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/import/import_plan.dart';
import 'package:apexbooks/data/import/legacy_apex_import.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Made-up company shaped like an export from the old, server-based
/// ApexBooks. No real business data.
Map<String, dynamic> _fixture() {
  var lineNo = 0;
  final journals = <Map<String, dynamic>>[];
  final lines = <Map<String, dynamic>>[];
  final postings = <Map<String, dynamic>>[];

  /// Adds a journal; [entries] are (ledger id, debit, credit).
  String journal(String id, String date, List<(String, num, num)> entries, {String? record, String memo = ''}) {
    journals.add({'id': id, 'date': date, 'memo': memo, 'reference': ''});
    for (final (acc, dr, cr) in entries) {
      lines.add({'id': 'jl${lineNo++}', 'journal_id': id, 'account_id': acc, 'debit': dr, 'credit': cr});
    }
    if (record != null) postings.add({'record_id': record, 'journal_id': id});
    return id;
  }

  Map<String, dynamic> rec(String id, String kind, String date, Map<String, dynamic> data,
          {String name = '', String number = '', num amount = 0}) =>
      {'id': id, 'kind': kind, 'name': name, 'number': number, 'date': date, 'amount': amount, 'data': data};

  Map<String, dynamic> line(String item, num qty, num rate, num taxable, num tax) => {
        'item_id': item,
        'quantity': qty,
        'rate': rate,
        'taxable': taxable,
        'tax': tax,
        'gst_rate': 18,
        'unit': 'pcs',
      };

  final records = [
    rec('p1', 'party', '2026-04-01', {'party_type': 'customer', 'phone': '9000000001', 'opening_balance': 0},
        name: 'Sunrise Stores'),
    rec('p2', 'party', '2026-04-01', {'party_type': 'supplier'}, name: 'Bluefin Supplies'),
    rec('i1', 'item', '2026-04-01', {'item_type': 'goods', 'unit': 'pcs', 'gst_rate': 18, 'sale_rate': 1000},
        name: 'Widget'),
    rec('i2', 'item', '2026-04-01', {'item_type': 'services', 'gst_rate': 18, 'sale_rate': 500},
        name: 'Installation'),
    rec('r1', 'bank_opening', '2026-04-01', {'bank_account_id': 'b1'}, amount: 10000),
    rec('r2', 'sales_invoice', '2026-04-02', {
      'party_id': 'p1',
      'cgst': 180,
      'sgst': 180,
      'lines': [line('i1', 2, 1000, 2000, 360)],
    }, name: 'Sunrise Stores', number: '1', amount: 2360),
    rec('r3', 'payment_in', '2026-04-03', {
      'party_id': 'p1',
      'payment_account': 'bank',
      'bank_account_id': 'b1',
      'allocations': [
        {'document_id': 'r5', 'amount': '590'},
      ],
    },
        name: 'Sunrise Stores', number: '1', amount: 1000),
    rec('r4', 'estimate', '2026-04-04', {
      'party_id': 'p1',
      'cgst': 45,
      'sgst': 45,
      'lines': [line('i2', 1, 500, 500, 90)],
    }, name: 'Sunrise Stores', number: '1', amount: 590),
    rec('r5', 'sales_invoice', '2026-04-05', {
      'party_id': 'p1',
      'cgst': 45,
      'sgst': 45,
      'lines': [line('i2', 1, 500, 500, 90)],
    }, name: 'Sunrise Stores', number: 'INV/26-27/0002', amount: 590),
    rec('r6', 'cancelled_sales_invoice', '2026-04-06', {
      'party_id': 'p1',
      'cgst': 90,
      'sgst': 90,
      'lines': [line('i1', 1, 1000, 1000, 180)],
    }, name: 'Sunrise Stores', number: '3', amount: 1180),
    rec('r7', 'purchase_bill', '2026-04-07', {
      'party_id': 'p2',
      'cgst': 360,
      'sgst': 360,
      'lines': [line('i1', 10, 400, 4000, 720)],
    }, name: 'Bluefin Supplies', number: 'SUP-77', amount: 4720),
    rec('r8', 'payment_out', '2026-04-08', {'party_id': 'p2', 'payment_account': 'cash'},
        name: 'Bluefin Supplies', number: '1', amount: 4000),
    rec('r9', 'balance_adjustment', '2026-04-09', {'payment_account': 'cash', 'direction': 'increase'},
        amount: 6000),
    rec('r10', 'bank_transfer', '2026-04-10', {'direction': 'cash_to_bank', 'bank_account_id': 'b1'},
        amount: 500),
    rec('r11', 'document_branding', '2026-04-01', {'phone': '9000000000', 'terms': 'Pay within 15 days.'}),
  ];

  journal('j1', '2026-04-01', [('L5', 10000, 0), ('L9', 0, 10000)], record: 'r1');
  journal('j2', '2026-04-02', [('L2', 2360, 0), ('L4', 0, 2000), ('L7', 0, 360)], record: 'r2');
  journal('j3', '2026-04-03', [('L5', 1000, 0), ('L2', 0, 1000)], record: 'r3');
  journal('j5', '2026-04-05', [('L2', 590, 0), ('L4', 0, 500), ('L7', 0, 90)], record: 'r5');
  journal('j7', '2026-04-07', [('L8', 4000, 0), ('L7', 720, 0), ('L3', 0, 4720)], record: 'r7');
  journal('j8', '2026-04-08', [('L3', 4000, 0), ('L1', 0, 4000)], record: 'r8');
  journal('j9', '2026-04-09', [('L1', 6000, 0), ('L9', 0, 6000)], record: 'r9');
  journal('j10', '2026-04-10', [('L5', 500, 0), ('L1', 0, 500)], record: 'r10');
  // Entered by hand, with no document.
  journal('m1', '2026-04-11', [('L1', 300, 0), ('L2', 0, 300)], memo: 'Cash received from Sunrise Stores');
  journal('m2', '2026-04-12', [('L5', 200, 0), ('L2', 0, 200)], memo: 'Wrong entry');
  journal('m3', '2026-04-12', [('L2', 200, 0), ('L5', 0, 200)], memo: 'Reversal of wrong entry');
  journal('m4', '2026-04-13', [('L6', 100, 0), ('L5', 0, 100)], memo: 'TDS deducted');
  journal('m5', '2026-04-14', [('L1', 50, 0), ('L9', 0, 50)], memo: 'Cash found');

  return {
    'schema_version': 7,
    'scope': 'single_company_data_export',
    'company': {'name': 'Test Traders', 'state_code': '36', 'address': '1 Test Road'},
    'preferences': <String, dynamic>{},
    'records': records,
    'accounts': [
      {'id': 'L1', 'code': 'SYS-CASH', 'name': 'Cash', 'category': 'asset'},
      {'id': 'L2', 'code': 'SYS-AR', 'name': 'Receivables', 'category': 'asset'},
      {'id': 'L3', 'code': 'SYS-AP', 'name': 'Payables', 'category': 'liability'},
      {'id': 'L4', 'code': 'SYS-SALES', 'name': 'Sales', 'category': 'income'},
      {'id': 'L5', 'code': 'BANK-1', 'name': 'Fake Bank', 'category': 'asset'},
      {'id': 'L6', 'code': 'TDS-IN', 'name': 'TDS Receivable', 'category': 'asset'},
      {'id': 'L7', 'code': 'SYS-GST', 'name': 'GST', 'category': 'liability'},
      {'id': 'L8', 'code': 'SYS-PURCHASE', 'name': 'Purchases', 'category': 'expense'},
      {'id': 'L9', 'code': 'SYS-EQUITY', 'name': 'Capital', 'category': 'equity'},
    ],
    'journals': journals,
    'journal_lines': lines,
    'record_postings': postings,
    'document_conversions': [
      {'source_record_id': 'r4', 'target_record_id': 'r5'},
    ],
    'bank_accounts': [
      {'id': 'b1', 'name': 'Fake Bank', 'ledger_account_id': 'L5'},
    ],
    'stock_movements': [
      {'item_id': 'i1', 'quantity': 5}, // opening stock
      {'item_id': 'i1', 'quantity': -2, 'record_id': 'r2'},
      {'item_id': 'i1', 'quantity': 10, 'record_id': 'r7'},
    ],
  };
}

Uint8List _bytes(Object json) => Uint8List.fromList(utf8.encode(jsonEncode(json)));

void main() {
  test('recognises an old ApexBooks export and nothing else', () {
    expect(isLegacyApexBackup(jsonEncode(_fixture())), isTrue);
    expect(isLegacyApexBackup('{"format":"apexbooks-backup","version":1}'), isFalse);
    expect(() => readLegacyApexBackup(_bytes({'format': 'apexbooks-backup'})), throwsFormatException);
    expect(() => readLegacyApexBackup(Uint8List.fromList(utf8.encode('not json'))), throwsFormatException);
  });

  test('reads documents, numbering, conversions and hand-made journals', () {
    final plan = readLegacyApexBackup(_bytes(_fixture()));
    expect(plan.business.name, 'Test Traders');
    expect(plan.business.terms, 'Pay within 15 days.');
    expect(plan.parties.map((p) => p.name.value), ['Sunrise Stores', 'Bluefin Supplies']);
    expect(plan.parties.last.partyType.value, 'supplier');
    expect(plan.items.firstWhere((i) => i.name.value == 'Installation').itemType.value, 'service');

    TxnsCompanion doc(String type, {String? ref, int? number}) => plan.txns.firstWhere((t) =>
        t.type.value == type && (ref == null || t.refNo.value == ref) && (number == null || t.number.value == number));
    // Plain numbers continue ApexBooks numbering; series numbers stay as written.
    expect(doc('saleInvoice', number: 1).refNo.value, '');
    final second = doc('saleInvoice', ref: 'INV/26-27/0002');
    expect(second.number.value, 0);
    expect(doc('purchaseBill', ref: 'SUP-77').total.value, 4720);
    final estimate = doc('estimate');
    expect(estimate.status.value, 'converted');
    expect(estimate.linkedTxnId.value, second.id.value);
    expect(doc('saleInvoice', number: 3).status.value, 'cancelled');

    // The receipt typed as a journal becomes a payment in; the reversal pair
    // leaves nothing; the TDS entry becomes a transfer to its own account.
    expect(plan.txns.where((t) => t.type.value == 'paymentIn').map((t) => t.total.value), unorderedEquals([1000, 300]));
    expect(plan.accounts.map((a) => a.name.value), ['Cash in Hand', 'Fake Bank', 'TDS Receivable']);
    expect(plan.txns.where((t) => t.type.value == 'transfer').map((t) => t.total.value), unorderedEquals([500, 100]));
    expect(plan.accounts.first.openingBalance.value, 6050); // adjustment plus the hand-made entry
    expect(plan.accounts[1].openingBalance.value, 10000);
    expect(plan.items.firstWhere((i) => i.name.value == 'Widget').openingStock.value, 5);
    expect(plan.notes.any((n) => n.contains('balance adjustment')), isTrue);
  });

  test('balances, stock and totals after import match the export', () async {
    final plan = readLegacyApexBackup(_bytes(_fixture()));
    final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    addTearDown(db.close);
    await applyImport(db, plan);
    final report = await checkImport(db, plan);
    for (final c in report.checks) {
      expect(c.ok, isTrue, reason: '${c.label}: ${c.expected} vs ${c.actual}');
    }
    expect(report.partyMismatches, isEmpty);
    expect(report.stockMismatches, isEmpty);
    expect(report.accountMismatches, isEmpty);

    final parties = await db.select(db.parties).get();
    final txns = await db.select(db.txns).get();
    final balances = partyBalances(parties, txns);
    // 2360 + 590 invoiced, 1000 + 300 received.
    expect(balances[parties.firstWhere((p) => p.name == 'Sunrise Stores').id], 1650);
    expect(balances[parties.firstWhere((p) => p.name == 'Bluefin Supplies').id], -720);

    // Only the linked receipt counts on an invoice; the rest is an advance.
    final dues = documentDues(parties, txns, await db.select(db.settlements).get());
    expect(dues[txns.firstWhere((t) => t.refNo == 'INV/26-27/0002').id], 0);
    expect(dues[txns.firstWhere((t) => t.type == 'saleInvoice' && t.number == 1).id], 2360);

    final accounts = await db.select(db.accounts).get();
    final money = accountBalances(accounts, txns);
    expect(money[accounts.firstWhere((a) => a.kind == 'cash').id], 1850);
    expect(money[accounts.firstWhere((a) => a.name == 'Fake Bank').id], 11400);
    expect(money[accounts.firstWhere((a) => a.name == 'TDS Receivable').id], 100);
    expect(plan.expectedTotals[TxnType.saleInvoice], 2950);

    final settings = {for (final s in await db.select(db.appSettings).get()) s.key: s.value};
    expect(settings['business.name'], 'Test Traders');
    expect(settings.containsKey('import.apexbooks.at'), isTrue);
  });
}
