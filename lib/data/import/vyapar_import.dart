import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import '../../core/format.dart';
import '../../core/gstin.dart';
import '../../core/indian_states.dart';
import '../books.dart';
import '../business.dart';
import '../db.dart';
import '../txn_type.dart';
import 'sqlite_reader.dart';

/// Imports a Vyapar backup (.vyb, a zip holding one .vyp SQLite database, or
/// the .vyp itself) into ApexBooks.
///
/// [readVyaparBackup] turns the file into a [VyaparImportPlan] without
/// touching the books, so the user can see what will come in first.
/// [applyVyaparImport] replaces the books with the plan in one transaction,
/// and [checkVyaparImport] recomputes balances with the app's own maths and
/// compares them with the figures Vyapar stored.

/// Largest database we will unpack from a .vyb, to avoid zip bombs.
const _maxDbBytes = 400 * 1024 * 1024;

/// Vyapar transaction type codes, worked out from real backups.
abstract final class VyaparTxn {
  static const sale = 1;
  static const purchase = 2;
  static const paymentIn = 3;
  static const paymentOut = 4;
  static const openingReceivable = 5;
  static const openingPayable = 6;
  static const expense = 7;
  static const saleReturn = 21;
  static const purchaseReturn = 23;
  static const saleOrder = 24;
  static const estimate = 27;
  static const purchaseOrder = 28;
  static const otherIncome = 29;
  static const deliveryChallan = 30;
  static const cancelledSale = 65;

  static String label(int code) => switch (code) {
    sale => 'Sale invoices',
    purchase => 'Purchase bills',
    paymentIn => 'Payments in',
    paymentOut => 'Payments out',
    openingReceivable || openingPayable => 'Party opening balances',
    expense => 'Expenses',
    saleReturn => 'Credit notes',
    purchaseReturn => 'Debit notes',
    saleOrder => 'Sale orders',
    estimate => 'Estimates',
    purchaseOrder => 'Purchase orders',
    otherIncome => 'Other income',
    deliveryChallan => 'Delivery challans',
    cancelledSale => 'Cancelled invoices',
    _ => 'Vyapar type $code',
  };
}

/// Cash and bank adjustment codes (kb_cash_adjustments, kb_bank_adjustments).
abstract final class VyaparAdj {
  static const cashToBank = 14;
  static const bankToCash = 15;
  static const bankToBank = 16;
  static const bankIncrease = 17;
  static const bankDecrease = 18;
  static const cashIncrease = 19;
  static const cashDecrease = 20;
}

/// One comparison between Vyapar's stored figure and ApexBooks' result.
class ImportCheck {
  ImportCheck(this.label, this.expected, this.actual, {this.detail = ''});
  final String label;
  final double expected;
  final double actual;
  final String detail;
  bool get ok => (expected - actual).abs() < 0.015;
}

/// A difference found for one party or item.
class ImportMismatch {
  ImportMismatch(this.name, this.expected, this.actual);
  final String name;
  final double expected;
  final double actual;
}

class ImportReport {
  ImportReport(this.checks, this.partyMismatches, this.stockMismatches);
  final List<ImportCheck> checks;
  final List<ImportMismatch> partyMismatches;
  final List<ImportMismatch> stockMismatches;
  bool get allOk => checks.every((c) => c.ok);
}

/// Everything that will be written, plus what Vyapar says the result should be.
class VyaparImportPlan {
  VyaparImportPlan._();

  late BusinessProfile business;
  String? invoicePrefix;
  final accounts = <AccountsCompanion>[];
  final parties = <PartiesCompanion>[];
  final items = <ItemsCompanion>[];
  final txns = <TxnsCompanion>[];
  final lines = <TxnLinesCompanion>[];

  /// Counts of imported documents by ApexBooks label.
  final counts = <String, int>{};

  /// Things left out or changed on the way in, in plain words.
  final notes = <String>[];

  /// Vyapar's own current balance per party (receivable positive), by new id.
  final expectedPartyBalance = <int, double>{};

  /// Vyapar's own stock per product, by new id.
  final expectedStock = <int, double>{};

  /// Sum of Vyapar totals per ApexBooks type, for the totals check.
  final expectedTotals = <TxnType, double>{};

  /// Payments made up for invoice money paid into a second account. Vyapar
  /// counts them inside the invoice, so they stay out of the payment totals.
  final splitPaymentIds = <int>{};

  /// Output GST on sale invoices as Vyapar stored it.
  double expectedSalesTax = 0;

  String get businessName => business.name;
  int get documentCount => txns.length;

  void _count(String label) => counts[label] = (counts[label] ?? 0) + 1;
}

// ------------------------------------------------------------------ reading

/// Unwraps a .vyb (zip) if needed and returns the SQLite database bytes.
Uint8List extractVyaparDatabase(Uint8List bytes) {
  if (SqliteReader.isSqlite(bytes)) return bytes;
  if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4b) {
    throw const FormatException('This file is not a Vyapar backup. Choose the .vyb file Vyapar saved.');
  }
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw const FormatException('This backup file is damaged and could not be opened.');
  }
  final candidates = zip.files.where((f) => f.isFile && f.size > 100 && f.size <= _maxDbBytes).sortedBy<num>((f) {
    final n = f.name.toLowerCase();
    return n.endsWith('.vyp') ? 0 : 1;
  });
  for (final f in candidates) {
    final content = f.readBytes();
    if (content != null && SqliteReader.isSqlite(content)) return content;
  }
  throw const FormatException('No Vyapar company file was found inside this backup.');
}

/// Reads a Vyapar backup into a plan. Throws [FormatException] with a
/// friendly message when the file can't be used.
VyaparImportPlan readVyaparBackup(Uint8List bytes) {
  final db = SqliteReader(extractVyaparDatabase(bytes));
  for (final t in ['kb_firms', 'kb_names', 'kb_items', 'kb_transactions', 'kb_lineitems']) {
    if (!db.hasTable(t)) {
      throw const FormatException('This database is not a Vyapar company file.');
    }
  }
  return _Builder(db).build();
}

double _num(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) ?? 0 : 0);
int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : (v is String ? int.tryParse(v) : null));
String _str(Object? v) => v == null ? '' : (v is String ? v.trim() : '$v'.trim());

DateTime? _date(Object? v) {
  final s = _str(v);
  if (s.isEmpty) return null;
  final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s);
  if (m != null) return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  final d = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})').firstMatch(s);
  if (d != null) return DateTime(int.parse(d[3]!), int.parse(d[2]!), int.parse(d[1]!));
  return null;
}

String _norm(String s) => s.toLowerCase().replaceAll('&', 'and').replaceAll(RegExp(r'[^a-z]'), '');

final Map<String, String> _stateCodes = {
  for (final s in indianStates) _norm(s.name): s.code,
  'orissa': '21',
  'pondicherry': '34',
  'dadraandnagarhaveli': '26',
  'damananddiu': '26',
  'andamanandnicobar': '35',
  'chattisgarh': '22',
  'uttaranchal': '05',
  'newdelhi': '07',
  'nctofdelhi': '07',
  'jammuandkashmir': '01',
  'telengana': '36',
  'othercountry': '96',
};

/// GST state code for a Vyapar state name ("Telangana" -> "36").
String stateCodeFor(String name) {
  final n = _norm(name);
  if (n.isEmpty) return '';
  final direct = _stateCodes[n];
  if (direct != null) return direct;
  final code = RegExp(r'^\s*(\d{2})\b').firstMatch(name)?.group(1);
  if (code != null && stateByCode(code) != null) return code;
  return '';
}

String _stateFrom(String stateName, String gstin) {
  final c = stateCodeFor(stateName);
  if (c.isNotEmpty) return c;
  return Gstin.stateCodeOf(gstin) ?? '';
}

String _joinAddress(String address, String pincode) {
  if (pincode.isEmpty || address.contains(pincode)) return address;
  return address.isEmpty ? pincode : '$address - $pincode';
}

class _Tax {
  const _Tax(this.rate, this.igst);
  final double rate;
  final bool igst;
}

class _Builder {
  _Builder(this.db);
  final SqliteReader db;
  final plan = VyaparImportPlan._();

  final _taxes = <int, _Tax>{};
  final _units = <int, String>{};
  final _names = <int, Map<String, Object?>>{};
  final _partyId = <int, int>{}; // vyapar name_id -> party id
  final _itemId = <int, int>{}; // vyapar item_id -> item id
  final _itemRow = <int, Map<String, Object?>>{};
  final _accountId = <int, int>{}; // vyapar paymentType_id -> account id
  final _accountKind = <int, String>{}; // account id -> kind
  final _accountOpening = <int, double>{};
  final _txnId = <int, int>{}; // vyapar txn_id -> txn id
  int _cashId = 0;
  int _nextTxn = 1;
  int _nextLine = 1;
  final _partyOpening = <int, double>{};
  final _partyOpeningDate = <int, DateTime>{};
  final _sides = <int, Set<TxnSide>>{};
  final _movement = <int, double>{};

  VyaparImportPlan build() {
    _loadLookups();
    _business();
    _accounts();
    _partiesFirstPass();
    _items();
    _transactions();
    _adjustments();
    _finishParties();
    _finishItems();
    _finishAccounts();
    return plan;
  }

  void _loadLookups() {
    for (final r in db.rows('kb_tax_code')) {
      final id = _int(r['tax_code_id']);
      if (id == null) continue;
      final rate = _num(r['tax_rate']);
      final group = _int(r['tax_code_type']) == 1;
      final rateType = _int(r['tax_rate_type']);
      final name = _str(r['tax_code_name']).toUpperCase();
      final igst = !group && (rateType == 3 || name.startsWith('IGST'));
      // A lone CGST or SGST code carries half the GST rate.
      final half = !group && (rateType == 1 || rateType == 2) && !name.startsWith('IGST');
      _taxes[id] = _Tax(half ? rate * 2 : rate, igst);
    }
    for (final r in db.rows('kb_item_units')) {
      final id = _int(r['unit_id']);
      final short = _str(r['unit_short_name']);
      if (id != null) _units[id] = (short.isEmpty ? _str(r['unit_name']) : short).toUpperCase();
    }
    for (final r in db.rows('kb_names')) {
      final id = _int(r['name_id']);
      if (id != null) _names[id] = r;
    }
  }

  Map<String, Object?> _setting(String key) =>
      db.rows('kb_settings').firstWhere((r) => r['setting_key'] == key, orElse: () => const {});

  void _business() {
    final firms = db.rows('kb_firms');
    if (firms.isEmpty) throw const FormatException('This Vyapar file has no company details.');
    Map<String, Object?> firm = firms.first;
    if (firms.length > 1) {
      final byFirm = groupBy(db.rows('kb_transactions'), (r) => _int(r['txn_firm_id']));
      firm = firms.sortedBy<num>((f) => -(byFirm[_int(f['firm_id'])]?.length ?? 0)).first;
      plan.notes.add(
        'This Vyapar file has ${firms.length} businesses. ApexBooks keeps one, so '
        '${_str(firm['firm_name'])} became the business and the documents of every business were imported into it.',
      );
    }
    final gstin = Gstin.normalize(_str(firm['firm_gstin_number']));
    final state = _stateFrom(_str(firm['firm_state']), gstin);
    var signature = '';
    final sigId = _int(firm['firm_signature']);
    if (sigId != null) {
      final img = db.rows('kb_images').firstWhereOrNull((r) => _int(r['image_id']) == sigId);
      final blob = img?['image_bitmap'];
      if (blob is Uint8List && blob.isNotEmpty) signature = base64Encode(blob);
    }
    final terms = _str(_setting('VYAPAR.TERMSANDCONDITIONS')['setting_value']);
    plan.business = BusinessProfile(
      name: _str(firm['firm_name']),
      gstin: gstin,
      stateCode: state,
      phone: _str(firm['firm_phone']),
      email: _str(firm['firm_email']),
      address: _joinAddress(_str(firm['firm_address']), _str(firm['firm_pincode'])),
      pan: gstin.length == 15 ? gstin.substring(2, 12) : '',
      businessType: _str(firm['firm_business_category']),
      bankName: _str(firm['firm_bank_name']),
      accountNo: _str(firm['firm_bank_account_number']),
      ifsc: _str(firm['firm_bank_ifsc_code']),
      terms: terms.isNotEmpty ? terms : const BusinessProfile().terms,
      signatureImage: signature,
    );
    final prefixes = db
        .rows('kb_prefix')
        .where((p) => _int(p['prefix_txn_type']) == VyaparTxn.sale && _int(p['prefix_is_default']) == 1)
        .toList();
    if (prefixes.isNotEmpty) plan.invoicePrefix = _str(prefixes.first['prefix_value']);
    if (state.isEmpty) {
      plan.notes.add('Vyapar had no state for the business. Pick it in Settings so GST is split correctly.');
    }
  }

  void _accounts() {
    final types = db.rows('kb_paymentTypes');
    final usedIds = {
      for (final m in db.rows('txn_payment_mapping')) _int(m['payment_id']),
      for (final t in db.rows('kb_transactions')) _int(t['txn_payment_type_id']),
    };
    var next = 1;
    // Cash first, so it stays the default cash account.
    final cash = types.firstWhereOrNull((t) => _str(t['paymentType_type']).toUpperCase() == 'CASH');
    _cashId = next++;
    plan.accounts.add(
      AccountsCompanion.insert(
        id: Value(_cashId),
        name: cash == null
            ? 'Cash in Hand'
            : (_str(cash['paymentType_name']).isEmpty ? 'Cash' : _str(cash['paymentType_name'])),
        kind: const Value('cash'),
      ),
    );
    _accountKind[_cashId] = 'cash';
    _accountOpening[_cashId] = cash == null ? 0 : _num(cash['paymentType_opening_balance']);
    if (cash != null) _accountId[_int(cash['paymentType_id'])!] = _cashId;
    for (final t in types) {
      final vid = _int(t['paymentType_id']);
      if (vid == null || identical(t, cash)) continue;
      final kind = _str(t['paymentType_type']).toUpperCase();
      if (kind == 'CASH') {
        _accountId[vid] = _cashId;
        _accountOpening[_cashId] = _accountOpening[_cashId]! + _num(t['paymentType_opening_balance']);
        continue;
      }
      if (kind == 'CHEQUE' && !usedIds.contains(vid)) continue;
      final id = next++;
      _accountId[vid] = id;
      _accountKind[id] = kind == 'CHEQUE' ? 'cheque' : 'bank';
      _accountOpening[id] = _num(t['paymentType_opening_balance']);
      plan.accounts.add(
        AccountsCompanion.insert(
          id: Value(id),
          name: kind == 'CHEQUE' ? 'Cheques (from Vyapar)' : _str(t['paymentType_name']),
          kind: const Value('bank'),
          bankName: Value(_str(t['paymentType_bankName'])),
          accountNumber: Value(_str(t['paymentType_accountNumber'])),
          ifsc: Value(_str(t['pt_bank_ifsc_code'])),
          upiId: Value(_str(t['pt_bank_upi_id'])),
        ),
      );
      if (kind == 'CHEQUE') {
        plan.notes.add(
          'Payments Vyapar recorded as cheques are in a "Cheques (from Vyapar)" account. '
          'Move them to your bank with a transfer once they clear.',
        );
      }
    }
  }

  int _account(int? vyaparPaymentType) => _accountId[vyaparPaymentType] ?? _cashId;

  String _modeFor(int accountId) => switch (_accountKind[accountId]) {
    'cash' => 'Cash',
    'cheque' => 'Cheque',
    _ => 'Bank Transfer',
  };

  bool _isParty(Map<String, Object?>? n) => n != null && (_int(n['name_type']) ?? 1) == 1;

  void _partiesFirstPass() {
    var next = 1;
    for (final n in _names.values.where(_isParty)) {
      _partyId[_int(n['name_id'])!] = next++;
    }
  }

  String _shipping(int nameId, Map<String, Object?> n) {
    final own = _str(n['name_shipping_address']);
    if (own.isNotEmpty) return _joinAddress(own, _str(n['name_shipping_pincode']));
    final extra = db
        .rows('kb_address')
        .firstWhereOrNull((a) => _int(a['name_id']) == nameId && _int(a['address_type']) == 2);
    return extra == null ? '' : _joinAddress(_str(extra['address']), _str(extra['pincode']));
  }

  void _finishParties() {
    for (final MapEntry(key: vid, value: id) in _partyId.entries) {
      final n = _names[vid]!;
      final gstin = Gstin.normalize(_str(n['name_gstin_number']));
      final sides = _sides[id] ?? const {};
      final type = sides.contains(TxnSide.sale) && sides.contains(TxnSide.purchase)
          ? 'both'
          : sides.contains(TxnSide.purchase)
          ? 'supplier'
          : 'customer';
      var billing = _str(n['address']);
      if (billing.isEmpty) {
        final a = db
            .rows('kb_address')
            .firstWhereOrNull((a) => _int(a['name_id']) == vid && _int(a['address_type']) == 1);
        billing = a == null ? '' : _str(a['address']);
      }
      final created = _date(n['date_created']) ?? DateTime(2000);
      plan.parties.add(
        PartiesCompanion.insert(
          id: Value(id),
          name: _str(n['full_name']).isEmpty ? 'Party $vid' : _str(n['full_name']),
          partyType: Value(type),
          phone: Value(_str(n['phone_number'])),
          email: Value(_str(n['email'])),
          gstin: Value(gstin),
          stateCode: Value(_stateFrom(_str(n['name_state']), gstin)),
          billingAddress: Value(_joinAddress(billing, _str(n['pincode']))),
          shippingAddress: Value(_shipping(vid, n)),
          openingBalance: Value(round2(_partyOpening[id] ?? 0)),
          openingDate: Value(_partyOpeningDate[id] ?? created),
          creditLimit: Value(_int(n['credit_limit_enabled']) == 1 ? _num(n['credit_limit']) : 0),
          isActive: Value((_int(n['name_is_active']) ?? 1) == 1),
          createdAt: Value(created),
        ),
      );
      plan.expectedPartyBalance[id] = round2(_num(n['amount']));
    }
  }

  void _items() {
    final catNames = {
      for (final c in db.rows('kb_item_categories')) _int(c['item_category_id']): _str(c['item_category_name']),
    };
    final catOf = <int, String>{};
    for (final m in db.rows('kb_item_categories_mapping')) {
      final item = _int(m['item_id']);
      final name = catNames[_int(m['category_id'])];
      if (item != null && name != null && !catOf.containsKey(item)) catOf[item] = name;
    }
    var next = 1;
    for (final r in db.rows('kb_items')) {
      final vid = _int(r['item_id']);
      if (vid == null) continue;
      _itemId[vid] = next++;
      _itemRow[vid] = r;
      catOf.putIfAbsent(vid, () => catNames[_int(r['category_id'])] ?? '');
    }
    _itemCategory = catOf;
  }

  Map<int, String> _itemCategory = {};

  void _finishItems() {
    var withUnits = 0;
    for (final MapEntry(key: vid, value: id) in _itemId.entries) {
      final r = _itemRow[vid]!;
      final service = _int(r['item_type']) == 3;
      final tax = _taxes[_int(r['item_tax_id'])];
      final current = _num(r['item_stock_quantity']);
      final opening = service ? 0.0 : round2(current - (_movement[id] ?? 0));
      if (_int(r['secondary_unit_id']) != null) withUnits++;
      final mrp = _num(r['item_mrp']);
      plan.items.add(
        ItemsCompanion.insert(
          id: Value(id),
          name: _str(r['item_name']).isEmpty ? 'Item $vid' : _str(r['item_name']),
          itemType: Value(service ? 'service' : 'product'),
          code: Value(_str(r['item_code'])),
          hsn: Value(_str(r['item_hsn_sac_code'])),
          unit: Value(_units[_int(r['base_unit_id'])] ?? (service ? 'NOS' : 'PCS')),
          category: Value(_itemCategory[vid] ?? ''),
          salePrice: Value(_num(r['item_sale_unit_price'])),
          salePriceInclTax: Value(_int(r['item_tax_type']) == 1),
          purchasePrice: Value(_num(r['item_purchase_unit_price'])),
          purchasePriceInclTax: Value(_int(r['item_tax_type_purchase']) == 1),
          mrp: Value(mrp),
          taxRate: Value(tax?.rate ?? 0),
          openingStock: Value(opening),
          lowStockAlert: Value(_num(r['item_min_stock_quantity'])),
          description: Value(_str(r['item_description'])),
          isActive: Value((_int(r['item_is_active']) ?? 1) == 1),
          createdAt: Value(_date(r['item_date_created']) ?? DateTime(2000)),
        ),
      );
      if (!service) plan.expectedStock[id] = round2(current);
    }
    if (withUnits > 0) {
      plan.notes.add(
        '$withUnits items had a second unit in Vyapar. ApexBooks keeps the main unit only; '
        'quantities are in the main unit.',
      );
    }
  }

  void _finishAccounts() {
    for (var i = 0; i < plan.accounts.length; i++) {
      final a = plan.accounts[i];
      plan.accounts[i] = a.copyWith(openingBalance: Value(round2(_accountOpening[a.id.value] ?? 0)));
    }
  }

  // ------------------------------------------------------------ documents

  /// Account split of a document's cash part, largest first.
  Map<int, List<(int, double)>> _paymentSplits() {
    final out = <int, List<(int, double)>>{};
    for (final m in db.rows('txn_payment_mapping')) {
      final t = _int(m['txn_id']);
      if (t == null) continue;
      (out[t] ??= []).add((_account(_int(m['payment_id'])), _num(m['amount'])));
    }
    for (final e in out.entries) {
      // Merge rows that land in the same ApexBooks account.
      final merged = <int, double>{};
      for (final (a, v) in e.value) {
        merged[a] = (merged[a] ?? 0) + v;
      }
      out[e.key] = merged.entries.map((x) => (x.key, round2(x.value))).sortedBy<num>((x) => -x.$2).toList();
    }
    return out;
  }

  void _transactions() {
    final rows = db.rows('kb_transactions').sortedBy<num>((r) => _int(r['txn_id']) ?? 0);
    final linesByTxn = groupBy(db.rows('kb_lineitems'), (r) => _int(r['lineitem_txn_id']));
    final splits = _paymentSplits();
    final prefixes = {for (final p in db.rows('kb_prefix')) _int(p['prefix_id']): _str(p['prefix_value'])};
    final converted = <int, int>{}; // source vyapar id -> destination vyapar id
    for (final l in db.rows('kb_linked_transactions')) {
      final s = _int(l['txn_source_id']), d = _int(l['txn_destination_id']);
      if (s != null && d != null) converted[s] = d;
    }
    final skipped = <int, int>{};
    var splitDocs = 0, cessDocs = 0, docTax = 0, unpaidOther = 0, orderAdvances = 0;
    final pendingLinks = <int, int>{}; // new txn index -> vyapar destination id

    for (final r in rows) {
      final vid = _int(r['txn_id'])!;
      final code = _int(r['txn_type']) ?? 0;
      final date = _date(r['txn_date']) ?? _date(r['txn_date_created']) ?? DateTime(2000);
      final nameId = _int(r['txn_name_id']);
      final party = _isParty(_names[nameId]) ? _partyId[nameId] : null;
      final cash = round2(_num(r['txn_cash_amount']));
      final balance = round2(_num(r['txn_balance_amount']));
      final vTotal = round2(cash + balance);

      if (code == VyaparTxn.openingReceivable || code == VyaparTxn.openingPayable) {
        if (party != null) {
          final sign = code == VyaparTxn.openingReceivable ? 1 : -1;
          _partyOpening[party] = (_partyOpening[party] ?? 0) + sign * vTotal;
          _partyOpeningDate[party] = date;
        }
        plan._count(VyaparTxn.label(code));
        continue;
      }

      final type = switch (code) {
        VyaparTxn.sale || VyaparTxn.cancelledSale => TxnType.saleInvoice,
        VyaparTxn.purchase => TxnType.purchaseBill,
        VyaparTxn.paymentIn => TxnType.paymentIn,
        VyaparTxn.paymentOut => TxnType.paymentOut,
        VyaparTxn.expense => TxnType.expense,
        VyaparTxn.saleReturn => TxnType.saleReturn,
        VyaparTxn.purchaseReturn => TxnType.purchaseReturn,
        VyaparTxn.saleOrder || VyaparTxn.estimate => TxnType.estimate,
        VyaparTxn.purchaseOrder => TxnType.purchaseOrder,
        VyaparTxn.otherIncome => TxnType.otherIncome,
        VyaparTxn.deliveryChallan => TxnType.deliveryChallan,
        _ => null,
      };
      if (type == null) {
        skipped[code] = (skipped[code] ?? 0) + 1;
        continue;
      }

      final cancelled = code == VyaparTxn.cancelledSale;
      var status = cancelled ? 'cancelled' : 'active';
      if (type.isDraftLike && (_int(r['txn_status']) == 4 || converted.containsKey(vid))) status = 'converted';

      // Numbering.
      final rawRef = _str(r['txn_ref_number_char']);
      final prefix = prefixes[_int(r['txn_prefix_id'])] ?? _str(r['txn_invoice_prefix']);
      var number = 0;
      var refNo = '';
      if (type != TxnType.purchaseBill && RegExp(r'^\d{1,9}$').hasMatch(rawRef)) {
        number = int.parse(rawRef);
      } else {
        refNo = '$prefix$rawRef';
      }

      // Lines.
      final vLines = (linesByTxn[vid] ?? const []).sortedBy<num>((l) => _int(l['lineitem_id']) ?? 0);
      final newLines = <TxnLinesCompanion>[];
      var interState = false;
      var taxable = 0.0, cgst = 0.0, sgst = 0.0, igst = 0.0, gross = 0.0, disc = 0.0, cess = 0.0;
      for (final l in vLines) {
        final tax = _taxes[_int(l['lineitem_tax_id'])];
        if (tax?.igst ?? false) interState = true;
      }
      final txTax = _taxes[_int(r['txn_tax_id'])];
      if (txTax?.igst ?? false) interState = true;
      final txnId = _nextTxn++;
      var sort = 0;
      for (final l in vLines) {
        final vItem = _int(l['item_id']);
        final item = _itemRow[vItem];
        final itemId = _itemId[vItem];
        final tax = _taxes[_int(l['lineitem_tax_id'])];
        final qty = _num(l['quantity']);
        final rate = _num(l['priceperunit']);
        final lGross = round2(qty * rate);
        final lDisc = round2(_num(l['lineitem_discount_amount']));
        final lTax = round2(_num(l['lineitem_tax_amount']));
        final lCess = round2(_num(l['lineitem_additional_cess']));
        final lTaxable = round2(lGross - lDisc);
        final lIgst = interState ? lTax : 0.0;
        final lCgst = interState ? 0.0 : round2(lTax / 2);
        final lSgst = interState ? 0.0 : round2(lTax - lCgst);
        gross += lGross;
        disc += lDisc;
        taxable += lTaxable;
        cgst += lCgst;
        sgst += lSgst;
        igst += lIgst;
        cess += lCess;
        final unit = _units[_int(l['lineitem_unit_id'])] ?? _units[_int(item?['base_unit_id'])] ?? '';
        var discPct = _num(l['lineitem_discount_percent']);
        if (discPct == 0 && lDisc != 0 && lGross != 0) discPct = round2(lDisc / lGross * 100);
        final name = item == null ? 'Item' : _str(item['item_name']);
        newLines.add(
          TxnLinesCompanion.insert(
            id: Value(_nextLine++),
            txnId: txnId,
            itemId: Value(itemId),
            sortOrder: Value(sort++),
            name: name.isEmpty ? 'Item' : name,
            description: Value(_str(l['lineitem_description'])),
            hsn: Value(item == null ? '' : _str(item['item_hsn_sac_code'])),
            unit: Value(unit),
            qty: Value(qty),
            rate: Value(rate),
            discountPercent: Value(discPct),
            discount: Value(lDisc),
            taxRate: Value(tax?.rate ?? 0),
            taxable: Value(lTaxable),
            cgst: Value(lCgst),
            sgst: Value(lSgst),
            igst: Value(lIgst),
            total: Value(round2(lTaxable + lTax)),
          ),
        );
        final free = _num(l['lineitem_free_quantity']);
        if (free > 0) {
          newLines.add(
            TxnLinesCompanion.insert(
              id: Value(_nextLine++),
              txnId: txnId,
              itemId: Value(itemId),
              sortOrder: Value(sort++),
              name: name.isEmpty ? 'Item' : name,
              description: const Value('Free'),
              unit: Value(unit),
              qty: Value(free),
            ),
          );
        }
        if (itemId != null && status == 'active' && type.stockSign != 0) {
          _movement[itemId] = (_movement[itemId] ?? 0) + type.stockSign * (qty + free);
        }
      }
      if (cess != 0) cessDocs++;
      if (_num(r['txn_tax_amount']) != 0) docTax++;

      // Document totals. Anything Vyapar added on top of the lines (extra
      // charges, bill discount, bill-level tax, cess, TCS) goes into
      // additional charges, so the total matches Vyapar to the paisa.
      final roundOff = round2(_num(r['txn_round_off_amount']));
      final lineSum = round2(taxable + cgst + sgst + igst);
      final isDoc = type.hasItems;
      var total = vTotal;
      var docDiscount = 0.0;
      if (type.isPayment) {
        docDiscount = round2(_num(r['txn_discount_amount']));
        total = round2(cash + docDiscount);
      }
      final charges = isDoc ? round2(total - lineSum - roundOff) : 0.0;

      final noteParts = <String>[_str(r['txn_description'])];
      if (isDoc) {
        final d = round2(_num(r['txn_discount_amount']));
        if (d != 0) noteParts.add('Bill discount ${inr(d)} (from Vyapar)');
        for (final n in [1, 2, 3]) {
          final a = round2(_num(r['txn_ac${n}_amount']));
          if (a != 0) {
            noteParts.add('${_str(r['ac${n}_name']).isEmpty ? 'Charge $n' : _str(r['ac${n}_name'])} ${inr(a)}');
          }
        }
      }
      if (code == VyaparTxn.saleOrder) noteParts.add('Sale order in Vyapar');
      if (!isDoc && !type.isPayment && balance != 0) unpaidOther++;
      if (type.isDraftLike && cash > 0) orderAdvances++;

      // Accounts.
      final split = splits[vid] ?? const <(int, double)>[];
      final primary = split.isNotEmpty ? split.first.$1 : _account(_int(r['txn_payment_type_id']));
      var paid = isDoc && !type.isDraftLike && !cancelled ? cash : 0.0;
      final extras = <(int, double)>[];
      if (split.length > 1 && cash > 0) {
        if (isDoc && party != null && !type.isDraftLike && !cancelled) {
          extras.addAll(split.skip(1).where((s) => s.$2 > 0));
          paid = round2(paid - extras.fold(0.0, (x, s) => x + s.$2));
        } else if (type.isPayment) {
          extras.addAll(split.skip(1).where((s) => s.$2 > 0));
          total = round2(total - extras.fold(0.0, (x, s) => x + s.$2));
        } else if (!type.isDraftLike) {
          splitDocs++;
        }
      }

      // Category for expenses and other income.
      var category = '';
      if (type == TxnType.expense || type == TxnType.otherIncome) {
        final c = _names[_int(r['txn_category_id'])] ?? (party == null ? _names[nameId] : null);
        category = c == null ? '' : _str(c['full_name']);
        if (category.isEmpty) category = type == TxnType.expense ? 'General' : 'Other';
      }

      final nRow = party == null ? null : _names[nameId];
      final display = _str(r['txn_display_name']);
      final partyName = display.isNotEmpty ? display : (nRow == null ? '' : _str(nRow['full_name']));
      final gstin = nRow == null ? '' : Gstin.normalize(_str(nRow['name_gstin_number']));
      var pos = stateCodeFor(_str(r['txn_place_of_supply']));
      if (pos.isEmpty && isDoc) {
        final partyState = nRow == null ? '' : _stateFrom(_str(nRow['name_state']), gstin);
        pos = interState ? partyState : plan.business.stateCode;
      }
      final billing = _str(r['txn_billing_address']);
      final shipping = _str(r['txn_shipping_address']);
      final due = _date(r['txn_due_date']);
      final created = _date(r['txn_date_created']) ?? date;

      plan.txns.add(
        TxnsCompanion.insert(
          id: Value(txnId),
          type: type.name,
          prefix: Value(number == 0 ? '' : prefix),
          number: Value(number),
          refNo: Value(refNo),
          date: date,
          dueDate: Value(isDoc && due != null && due != date ? due : null),
          partyId: Value(type.partySign != 0 || type.hasItems ? party : null),
          partyName: Value(partyName),
          partyGstin: Value(gstin),
          partyPhone: Value(nRow == null ? '' : _str(nRow['phone_number'])),
          billingAddress: Value(billing.isNotEmpty ? billing : (nRow == null ? '' : _str(nRow['address']))),
          shippingAddress: Value(shipping),
          placeOfSupply: Value(pos),
          interState: Value(interState),
          gross: Value(isDoc ? round2(gross) : total),
          discount: Value(isDoc ? round2(disc) : docDiscount),
          taxable: Value(isDoc || vLines.isNotEmpty ? round2(taxable) : total),
          cgst: Value(round2(cgst)),
          sgst: Value(round2(sgst)),
          igst: Value(round2(igst)),
          additionalCharges: Value(charges),
          roundOff: Value(isDoc ? roundOff : 0),
          total: Value(total),
          paid: Value(round2(paid)),
          accountId: Value(type.isDraftLike || (isDoc && paid == 0) ? null : primary),
          paymentMode: Value(_modeFor(primary)),
          category: Value(category),
          notes: Value(noteParts.where((s) => s.isNotEmpty).join('\n')),
          status: Value(status),
          createdAt: Value(created),
          updatedAt: Value(_date(r['txn_date_modified']) ?? created),
        ),
      );
      plan.lines.addAll(newLines);
      _txnId[vid] = txnId;
      if (status == 'converted' && converted[vid] != null) pendingLinks[plan.txns.length - 1] = converted[vid]!;
      plan._count(VyaparTxn.label(code));
      if (party != null) (_sides[party] ??= {}).add(type.side);
      if (!cancelled) {
        plan.expectedTotals[type] = round2(
          (plan.expectedTotals[type] ?? 0) + (type.isPayment ? cash + docDiscount : vTotal),
        );
      }
      if (type == TxnType.saleInvoice && !cancelled) {
        plan.expectedSalesTax = round2(
          plan.expectedSalesTax + vLines.fold(0.0, (x, l) => x + _num(l['lineitem_tax_amount'])),
        );
      }

      // Extra payments for money that went into a second account.
      for (final (acc, amount) in extras) {
        final payType = type.isPayment ? type : (type.cashSign > 0 ? TxnType.paymentIn : TxnType.paymentOut);
        final id = _nextTxn++;
        if (!type.isPayment) plan.splitPaymentIds.add(id);
        plan.txns.add(
          TxnsCompanion.insert(
            id: Value(id),
            type: payType.name,
            date: date,
            partyId: Value(party),
            partyName: Value(partyName),
            gross: Value(amount),
            taxable: Value(amount),
            total: Value(amount),
            accountId: Value(acc),
            paymentMode: Value(_modeFor(acc)),
            notes: Value(
              'Part of ${type.shortLabel} ${number == 0 ? refNo : '$prefix$number'} paid into a second account in Vyapar',
            ),
            createdAt: Value(created),
            updatedAt: Value(created),
          ),
        );
        plan._count('Split payments');
      }
    }

    for (final e in pendingLinks.entries) {
      final dest = _txnId[e.value];
      if (dest != null) plan.txns[e.key] = plan.txns[e.key].copyWith(linkedTxnId: Value(dest));
    }
    for (final e in skipped.entries) {
      plan.notes.add(
        '${e.value} ${VyaparTxn.label(e.key)} record${e.value == 1 ? ' was' : 's were'} not imported '
        '(ApexBooks has no matching document).',
      );
    }
    if (splitDocs > 0) {
      plan.notes.add(
        '$splitDocs expense or income entries were paid from more than one account in Vyapar; '
        'each was booked to its main account.',
      );
    }
    if (orderAdvances > 0) {
      plan.notes.add(
        '$orderAdvances orders or estimates showed an advance in Vyapar. They came in without it, and '
        'Vyapar did not count it in party balances either. If money changed hands, record a payment.',
      );
    }
    if (unpaidOther > 0) {
      plan.notes.add(
        '$unpaidOther expense or income entries were not fully paid in Vyapar. ApexBooks records them '
        'as paid in full from their account.',
      );
    }
    if (cessDocs > 0) plan.notes.add('Cess on $cessDocs documents is kept in the total as an additional charge.');
    if (docTax > 0) plan.notes.add('Bill-level tax on $docTax documents is kept in the total as an additional charge.');
    if (db.rows('kb_txn_links').isNotEmpty) {
      plan.notes.add(
        'Vyapar linked some payments to particular invoices. ApexBooks settles payments against the '
        'oldest unpaid invoices instead, so party balances match but an invoice may show a different due.',
      );
    }
  }

  void _adjustments() {
    var folded = 0;
    var foldedNet = 0.0;
    void fold(int account, double amount) {
      _accountOpening[account] = (_accountOpening[account] ?? 0) + amount;
      folded++;
      foldedNet += amount;
    }

    void transfer(int from, int to, double amount, DateTime date, String note) {
      if (from == to || amount == 0) return;
      plan.txns.add(
        TxnsCompanion.insert(
          id: Value(_nextTxn++),
          type: TxnType.transfer.name,
          date: date,
          gross: Value(amount),
          taxable: Value(amount),
          total: Value(amount),
          accountId: Value(from),
          toAccountId: Value(to),
          paymentMode: const Value('Bank Transfer'),
          notes: Value(note),
        ),
      );
      plan._count('Cash and bank transfers');
    }

    for (final r in db.rows('kb_cash_adjustments')) {
      final amount = round2(_num(r['cash_adj_amount']));
      switch (_int(r['cash_adj_type'])) {
        case VyaparAdj.cashIncrease:
          fold(_cashId, amount);
        case VyaparAdj.cashDecrease:
          fold(_cashId, -amount);
      }
    }
    for (final r in db.rows('kb_bank_adjustments')) {
      final amount = round2(_num(r['bank_adj_amount']));
      final bank = _account(_int(r['bank_adj_bank_id']));
      final date = _date(r['bank_adj_date']) ?? DateTime(2000);
      final note = _str(r['bank_adj_description']);
      switch (_int(r['bank_adj_type'])) {
        case VyaparAdj.cashToBank:
          transfer(_cashId, bank, amount, date, note);
        case VyaparAdj.bankToCash:
          transfer(bank, _cashId, amount, date, note);
        case VyaparAdj.bankToBank:
          transfer(bank, _account(_int(r['bank_adj_to_bank_id'])), amount, date, note);
        case VyaparAdj.bankIncrease:
          fold(bank, amount);
        case VyaparAdj.bankDecrease:
          fold(bank, -amount);
      }
    }
    var loans = 0;
    for (final r in db.rows('loan_transactions')) {
      final principal = round2(_num(r['principal_amount']));
      // 40 is the loan amount received into a cash or bank account.
      if (_int(r['loan_txn_type']) == 40) {
        fold(_account(_int(r['payment_acc_id'])), principal);
      } else {
        loans++;
      }
    }
    if (folded > 0) {
      plan.notes.add(
        '$folded cash or bank balance adjustment${folded == 1 ? '' : 's'} (including loan money received) '
        'changed the opening balance of the account instead of becoming a document, so your P&L stays clean '
        '(net ${inr(round2(foldedNet))}).',
      );
    }
    if (db.rows('loan_accounts').isNotEmpty) {
      plan.notes.add(
        'Loan accounts are not imported. ApexBooks has no loan register yet.'
        '${loans > 0 ? ' $loans loan repayment entries were left out.' : ''}',
      );
    }
  }
}

// ------------------------------------------------------------------ writing

/// Replaces everything in the books with [plan], in one transaction. App
/// preferences such as the theme are kept; the business profile, numbering
/// and data are replaced.
Future<void> applyVyaparImport(AppDatabase db, VyaparImportPlan plan) async {
  await db.transaction(() async {
    await db.delete(db.txnLines).go();
    await db.delete(db.stockAdjustments).go();
    await db.delete(db.txns).go();
    await db.delete(db.items).go();
    await db.delete(db.parties).go();
    await db.delete(db.accounts).go();
    await (db.delete(db.appSettings)..where((s) => s.key.like('prefix.%'))).go();
    await db.batch((b) {
      b.insertAll(db.accounts, plan.accounts);
      b.insertAll(db.parties, plan.parties);
      b.insertAll(db.items, plan.items);
      b.insertAll(db.txns, plan.txns);
      b.insertAll(db.txnLines, plan.lines);
      final settings = {
        ...plan.business.toMap(),
        if (plan.business.signatureImage.isNotEmpty) 'invoice.signature': plan.business.signatureImage,
        if ((plan.invoicePrefix ?? '').isNotEmpty) 'prefix.${TxnType.saleInvoice.name}': plan.invoicePrefix!,
        'import.vyapar.at': DateTime.now().toIso8601String(),
      };
      for (final e in settings.entries) {
        b.insert(
          db.appSettings,
          AppSettingsCompanion.insert(key: e.key, value: e.value),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
  });
}

/// Recomputes balances, stock and totals from what is now in the books and
/// compares them with the figures stored in the Vyapar file.
Future<ImportReport> checkVyaparImport(AppDatabase db, VyaparImportPlan plan) async {
  final parties = await db.select(db.parties).get();
  final items = await db.select(db.items).get();
  final txns = await db.select(db.txns).get();
  final lines = await db.select(db.txnLines).get();

  final balances = partyBalances(parties, txns);
  final partyMismatches = <ImportMismatch>[];
  var expectedRecv = 0.0, actualRecv = 0.0, expectedPay = 0.0, actualPay = 0.0;
  for (final p in parties) {
    final exp = plan.expectedPartyBalance[p.id] ?? 0;
    final act = balances[p.id] ?? 0;
    if (exp > 0) {
      expectedRecv += exp;
    } else {
      expectedPay -= exp;
    }
    if (act > 0) {
      actualRecv += act;
    } else {
      actualPay -= act;
    }
    if ((exp - act).abs() >= 0.015) partyMismatches.add(ImportMismatch(p.name, exp, act));
  }

  final movements = <int, double>{};
  final byId = {for (final t in txns) t.id: t};
  for (final l in lines) {
    final t = byId[l.txnId];
    if (t == null || l.itemId == null || !isActive(t)) continue;
    final sign = typeOf(t).stockSign;
    if (sign != 0) movements[l.itemId!] = (movements[l.itemId!] ?? 0) + sign * l.qty;
  }
  final stock = stockLevels(items, movements, const {});
  final stockMismatches = <ImportMismatch>[];
  for (final i in items) {
    final exp = plan.expectedStock[i.id];
    if (exp == null) continue;
    final act = round2(stock[i.id] ?? 0);
    if ((exp - act).abs() >= 0.005) stockMismatches.add(ImportMismatch(i.name, exp, act));
  }

  double totalOf(TxnType type) =>
      round2(txns.where((t) => t.type == type.name && t.status != 'cancelled').fold(0.0, (x, t) => x + t.total));
  final salesTax = round2(
    txns
        .where((t) => t.type == TxnType.saleInvoice.name && t.status != 'cancelled')
        .fold(0.0, (x, t) => x + t.cgst + t.sgst + t.igst),
  );

  final checks = <ImportCheck>[
    ImportCheck('Documents brought in', plan.txns.length.toDouble(), txns.length.toDouble()),
    ImportCheck('Total receivable from customers', round2(expectedRecv), round2(actualRecv)),
    ImportCheck('Total payable to suppliers', round2(expectedPay), round2(actualPay)),
    ImportCheck(
      'Parties whose balance matches Vyapar',
      parties.length.toDouble(),
      (parties.length - partyMismatches.length).toDouble(),
    ),
    ImportCheck(
      'Items whose stock matches Vyapar',
      plan.expectedStock.length.toDouble(),
      (plan.expectedStock.length - stockMismatches.length).toDouble(),
    ),
    for (final type in [
      TxnType.saleInvoice,
      TxnType.purchaseBill,
      TxnType.saleReturn,
      TxnType.purchaseReturn,
      TxnType.paymentIn,
      TxnType.paymentOut,
      TxnType.expense,
      TxnType.otherIncome,
    ])
      if (plan.expectedTotals.containsKey(type))
        ImportCheck(
          '${type.label} total',
          plan.expectedTotals[type]!,
          type.isPayment
              ? round2(
                  txns
                      .where((t) => t.type == type.name && !plan.splitPaymentIds.contains(t.id))
                      .fold(0.0, (x, t) => x + t.total),
                )
              : totalOf(type),
        ),
    if (plan.expectedSalesTax != 0) ImportCheck('GST on sale invoices', plan.expectedSalesTax, salesTax),
  ];
  return ImportReport(checks, partyMismatches, stockMismatches);
}
