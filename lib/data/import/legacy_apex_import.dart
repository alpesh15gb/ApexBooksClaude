import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import '../../core/format.dart';
import '../../core/gstin.dart';
import '../business.dart';
import '../db.dart';
import '../txn_type.dart';
import 'import_plan.dart';
import 'vyapar_import.dart' show stateCodeFor;

/// Imports a company exported from the old, server-based ApexBooks (a JSON
/// file with `"scope": "single_company_data_export"`).
///
/// That app kept double-entry books: every document is a record, and its
/// effect on money, receivables and payables is in journals. Documents come
/// in as ApexBooks documents; the journals give the figures to check
/// against (party balances, cash and bank) and carry entries that have no
/// document, such as bank openings and balance adjustments.

const legacyApexScope = 'single_company_data_export';

/// Newest export version this reader was built against.
const legacyApexSchema = 7;

/// True when [json] looks like an old ApexBooks export (cheap check on the
/// start of the file, so a large file isn't parsed twice).
bool isLegacyApexBackup(String json) {
  final head = json.length > 4000 ? json.substring(0, 4000) : json;
  return head.contains('"scope"') && head.contains(legacyApexScope);
}

/// Reads an old ApexBooks export into a plan without touching the books.
/// Throws [FormatException] with a friendly message when the file can't be
/// used.
ImportPlan readLegacyApexBackup(Uint8List bytes) {
  final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
  } on FormatException {
    throw const FormatException('This file is not an ApexBooks export. Choose the .json file the old ApexBooks saved.');
  }
  if (decoded is! Map<String, dynamic> ||
      decoded['scope'] != legacyApexScope ||
      decoded['records'] is! List ||
      decoded['company'] is! Map) {
    throw const FormatException('This file is not an export from the old ApexBooks.');
  }
  return _Builder(decoded).build();
}

double _num(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v.trim()) ?? 0 : 0);
String _str(Object? v) => v == null ? '' : (v is String ? v.trim() : '$v'.trim());
bool _bool(Object? v, {bool orElse = false}) => v is bool ? v : (v is num ? v != 0 : orElse);
Map<String, dynamic> _map(Object? v) => v is Map<String, dynamic> ? v : const {};
List<Map<String, dynamic>> _list(Object? v) =>
    v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

DateTime? _date(Object? v) {
  final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(_str(v));
  return m == null ? null : DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

/// Ledger accounts that hold what a party owes or is owed.
const _partyCodes = {'SYS-AR', 'SYS-AP', 'SYS-CUST-ADV', 'SYS-SUPP-ADV', 'UNALLOC-RCPT'};

/// Record kinds and the ApexBooks document each becomes.
const _docKinds = <String, TxnType>{
  'sales_invoice': TxnType.saleInvoice,
  'cancelled_sales_invoice': TxnType.saleInvoice,
  'credit_note': TxnType.saleReturn,
  'sales_return': TxnType.saleReturn,
  'debit_note': TxnType.purchaseReturn,
  'purchase_return': TxnType.purchaseReturn,
  'estimate': TxnType.estimate,
  'quotation': TxnType.estimate,
  'sales_order': TxnType.estimate,
  'delivery_challan': TxnType.deliveryChallan,
  'purchase_bill': TxnType.purchaseBill,
  'purchase_order': TxnType.purchaseOrder,
  'payment_in': TxnType.paymentIn,
  'payment_out': TxnType.paymentOut,
  'expense': TxnType.expense,
  'other_income': TxnType.otherIncome,
  'income': TxnType.otherIncome,
  'bank_transfer': TxnType.transfer,
};

/// Records that only change a cash or bank balance; they become part of the
/// account's opening balance.
const _openingKinds = {'balance_adjustment', 'bank_opening', 'cash_opening', 'loan_opening'};

/// Records that carry no books of their own.
const _quietKinds = {'party', 'item', 'document_branding', 'vyapar_backup_archive', 'advance_application'};

class _Builder {
  _Builder(this.d);
  final Map<String, dynamic> d;
  final plan = ImportPlan(source: 'the old ApexBooks', settingKey: 'import.apexbooks.at');

  late final List<Map<String, dynamic>> _records = _list(d['records']);
  late final Map<String, Map<String, dynamic>> _byId = {for (final r in _records) _str(r['id']): r};
  final _code = <String, String>{}; // ledger account id -> code
  final _ledgerName = <String, String>{};
  final _ledgerCategory = <String, String>{};
  final _lines = <String, List<Map<String, dynamic>>>{}; // journal id -> lines
  final _postings = <String, List<String>>{}; // record id -> journal ids
  final _journalMemo = <String, Map<String, dynamic>>{};

  final _ledgerToAccount = <String, int>{}; // ledger account id -> account id
  final _bankToAccount = <String, int>{}; // bank_accounts id -> account id
  final _accountKind = <int, String>{};
  final _opening = <int, double>{};
  final _openingDate = <int, DateTime>{};
  int _cashId = 0;
  int? _defaultBank;
  int _nextAccount = 1;

  final _partyId = <String, int>{};
  final _partyByName = <String, int>{};
  final _partyRecord = <int, Map<String, dynamic>>{};
  final _sides = <int, Set<TxnSide>>{};
  final _expectedParty = <int, double>{};

  final _itemId = <String, int>{};
  final _itemRecord = <int, Map<String, dynamic>>{};
  final _movement = <int, double>{};

  final _txnId = <String, int>{};
  int _nextTxn = 1;
  int _nextLine = 1;

  ImportPlan build() {
    _ledger();
    _business();
    _accounts();
    _parties();
    _items();
    _documents();
    _manualJournals();
    _finishParties();
    _finishItems();
    _finishAccounts();
    return plan;
  }

  // ------------------------------------------------------------ lookups

  void _ledger() {
    for (final a in _list(d['accounts'])) {
      final id = _str(a['id']);
      _code[id] = _str(a['code']);
      _ledgerName[id] = _str(a['name']);
      _ledgerCategory[id] = _str(a['category']);
    }
    for (final l in _list(d['journal_lines'])) {
      (_lines[_str(l['journal_id'])] ??= []).add(l);
    }
    for (final p in _list(d['record_postings'])) {
      (_postings[_str(p['record_id'])] ??= []).add(_str(p['journal_id']));
    }
    for (final j in _list(d['journals'])) {
      _journalMemo[_str(j['id'])] = j;
    }
    final version = d['schema_version'];
    if (version is num && version > legacyApexSchema) {
      plan.notes.add(
        'This export was made by a newer version of the old ApexBooks than this importer knows. '
        'Check the figures after importing.',
      );
    }
  }

  /// Journal lines posted for [recordId].
  Iterable<Map<String, dynamic>> _recordLines(String recordId) =>
      (_postings[recordId] ?? const []).expand((j) => _lines[j] ?? const []);

  double _signed(Map<String, dynamic> line) => _num(line['debit']) - _num(line['credit']);

  // ------------------------------------------------------------ business

  Map<String, dynamic>? _ofKind(String kind) => _records.firstWhereOrNull((r) => r['kind'] == kind);

  void _business() {
    final c = _map(d['company']);
    final branding = _map(_ofKind('document_branding')?['data']);
    final firms = _list(_map(_map(_ofKind('vyapar_backup_archive')?['data'])['tables'])['kb_firms']);
    final firm = firms.isEmpty ? const <String, dynamic>{} : firms.first;
    String pick(String a, String b) => a.isNotEmpty ? a : b;
    final gstin = Gstin.normalize(_str(c['gstin']));
    var state = _str(c['state_code']);
    if (state.isEmpty) state = Gstin.stateCodeOf(gstin) ?? stateCodeFor(_str(firm['firm_state']));
    final terms = _str(branding['terms']);
    plan.business = BusinessProfile(
      name: _str(c['name']).isEmpty ? 'My business' : _str(c['name']),
      gstin: gstin,
      stateCode: state,
      phone: pick(_str(branding['phone']), _str(firm['firm_phone'])),
      email: pick(_str(branding['email']), _str(firm['firm_email'])),
      address: pick(_str(c['address']), _str(firm['firm_address'])),
      pan: gstin.length == 15 ? gstin.substring(2, 12) : '',
      businessType: _str(firm['firm_business_category']),
      upiId: _str(branding['upi_id']),
      bankName: pick(_str(branding['bank_name']), _str(firm['firm_bank_name'])),
      accountNo: pick(_str(branding['account_number']), _str(firm['firm_bank_account_number'])),
      ifsc: pick(_str(branding['ifsc']), _str(firm['firm_bank_ifsc_code'])),
      terms: terms.isNotEmpty ? terms : const BusinessProfile().terms,
    );
    if (state.isEmpty) {
      plan.notes.add('The export had no state for the business. Pick it in Settings so GST is split correctly.');
    }
    if (_str(branding['logo']).isNotEmpty) {
      plan.notes.add('The logo from the old ApexBooks is not imported. Add it again in Settings if you need it.');
    }
  }

  // ------------------------------------------------------------ accounts

  int _addAccount(String name, String kind, {String bankName = '', String accountNo = ''}) {
    final id = _nextAccount++;
    plan.accounts.add(
      AccountsCompanion.insert(
        id: Value(id),
        name: name,
        kind: Value(kind),
        bankName: Value(bankName),
        accountNumber: Value(accountNo),
      ),
    );
    _accountKind[id] = kind;
    return id;
  }

  void _accounts() {
    _cashId = _addAccount('Cash in Hand', 'cash');
    for (final e in _code.entries) {
      if (e.value == 'SYS-CASH') _ledgerToAccount[e.key] = _cashId;
    }
    final branding = _map(_ofKind('document_branding')?['data']);
    for (final b in _list(d['bank_accounts'])) {
      final name = _str(b['name']).isEmpty ? 'Bank' : _str(b['name']);
      final same = _str(branding['bank_name']).toLowerCase() == name.toLowerCase();
      final id = _addAccount(
        name,
        'bank',
        bankName: name,
        accountNo: same ? _str(branding['account_number']) : '',
      );
      _bankToAccount[_str(b['id'])] = id;
      final ledger = _str(b['ledger_account_id']);
      if (ledger.isNotEmpty) _ledgerToAccount[ledger] = id;
      _defaultBank ??= id;
    }
    // "Bank clearing" is where the old app put bank money without a named
    // bank. It goes to the first bank.
    for (final e in _code.entries) {
      if (e.value == 'SYS-BANK' && _lines.values.any((ls) => ls.any((l) => _str(l['account_id']) == e.key))) {
        _ledgerToAccount[e.key] = _bank;
      }
    }
  }

  /// First bank account, made when the export has none.
  int get _bank => _defaultBank ??= _addAccount('Bank', 'bank');

  int _accountFor(Map<String, dynamic> data) {
    if (_str(data['payment_account']) == 'cash') return _cashId;
    return _bankToAccount[_str(data['bank_account_id'])] ?? _bank;
  }

  /// The cash or bank account a record's journal moved money in or out of,
  /// with the amount (positive in).
  List<(int, double)> _moneyLines(String recordId) {
    final out = <int, double>{};
    for (final l in _recordLines(recordId)) {
      final acc = _ledgerToAccount[_str(l['account_id'])];
      if (acc != null) out[acc] = (out[acc] ?? 0) + _signed(l);
    }
    return [
      for (final e in out.entries)
        if (round2(e.value) != 0) (e.key, round2(e.value)),
    ];
  }

  String _modeFor(int account) => _accountKind[account] == 'cash' ? 'Cash' : 'Bank Transfer';

  void _fold(int account, double amount, DateTime? date) {
    _opening[account] = round2((_opening[account] ?? 0) + amount);
    if (date != null) {
      final was = _openingDate[account];
      if (was == null || date.isBefore(was)) _openingDate[account] = date;
    }
  }

  void _finishAccounts() {
    final expected = <int, double>{};
    for (final ls in _lines.values) {
      for (final l in ls) {
        final acc = _ledgerToAccount[_str(l['account_id'])];
        if (acc != null) expected[acc] = round2((expected[acc] ?? 0) + _signed(l));
      }
    }
    for (var i = 0; i < plan.accounts.length; i++) {
      final a = plan.accounts[i];
      plan.accounts[i] = a.copyWith(openingBalance: Value(round2(_opening[a.id.value] ?? 0)));
      plan.expectedAccountBalance[a.id.value] = expected[a.id.value] ?? 0;
    }
  }

  // ------------------------------------------------------------ parties

  void _parties() {
    var next = 1;
    for (final r in _records.where((r) => r['kind'] == 'party')) {
      final id = next++;
      _partyId[_str(r['id'])] = id;
      _partyByName[_str(r['name']).toLowerCase()] ??= id;
      _partyRecord[id] = r;
    }
  }

  /// Party for a document. One that the export lost is made from the name
  /// on the document, so its balance still shows.
  int? _partyFor(Map<String, dynamic> r, Map<String, dynamic> data) {
    final known = _partyId[_str(data['party_id'])];
    if (known != null) return known;
    final name = _str(r['name']);
    if (name.isEmpty || r['kind'] == 'bank_transfer') return null;
    final byName = _partyByName[name.toLowerCase()];
    if (byName != null) return byName;
    final id = _partyRecord.length + 1;
    _partyRecord[id] = {
      'name': name,
      'data': {'gstin': data['party_gstin'], 'phone': data['party_phone'], 'address': data['party_address']},
    };
    _partyByName[name.toLowerCase()] = id;
    plan.count('Parties made from document names');
    return id;
  }

  void _finishParties() {
    for (final MapEntry(key: id, value: r) in _partyRecord.entries) {
      final data = _map(r['data']);
      final vs = _map(data['vyapar_source']);
      final gstin = Gstin.normalize(_str(data['gstin']));
      final sides = _sides[id] ?? const {};
      final declared = _str(data['party_type']);
      final type = sides.contains(TxnSide.sale) && sides.contains(TxnSide.purchase)
          ? 'both'
          : sides.contains(TxnSide.purchase)
          ? 'supplier'
          : sides.contains(TxnSide.sale)
          ? 'customer'
          : (declared == 'supplier' ? 'supplier' : 'customer');
      final created = _date(vs['date_created']) ?? _date(r['date']) ?? DateTime(2000);
      final opening = round2(_num(data['opening_balance']));
      var state = Gstin.stateCodeOf(gstin) ?? '';
      if (state.isEmpty) state = stateCodeFor(_str(vs['name_state']));
      plan.parties.add(
        PartiesCompanion.insert(
          id: Value(id),
          name: _str(r['name']).isEmpty ? 'Party $id' : _str(r['name']),
          partyType: Value(type),
          phone: Value(_str(data['phone'])),
          email: Value(_str(data['email'])),
          gstin: Value(gstin),
          stateCode: Value(state),
          billingAddress: Value(_str(data['address'])),
          shippingAddress: Value(_str(data['shipping_address'])),
          openingBalance: Value(opening),
          openingDate: Value(created),
          creditLimit: Value(_num(data['credit_limit'])),
          creditDays: Value(_num(data['payment_terms_days']).toInt()),
          isActive: Value(_bool(data['is_active'], orElse: true)),
          createdAt: Value(created),
        ),
      );
      plan.expectedPartyBalance[id] = round2(opening + (_expectedParty[id] ?? 0));
    }
  }

  void _expectParty(int? party, Iterable<Map<String, dynamic>> lines) {
    if (party == null) return;
    for (final l in lines) {
      if (_partyCodes.contains(_code[_str(l['account_id'])])) {
        _expectedParty[party] = (_expectedParty[party] ?? 0) + _signed(l);
      }
    }
  }

  // ------------------------------------------------------------ items

  void _items() {
    var next = 1;
    for (final r in _records.where((r) => r['kind'] == 'item')) {
      final id = next++;
      _itemId[_str(r['id'])] = id;
      _itemRecord[id] = r;
    }
  }

  bool _isService(Map<String, dynamic> data) =>
      _str(data['item_type']).startsWith('service') || !_bool(data['track_stock'], orElse: true);

  void _finishItems() {
    final moved = <String, double>{};
    for (final m in _list(d['stock_movements'])) {
      final item = _str(m['item_id']);
      moved[item] = (moved[item] ?? 0) + _num(m['quantity']);
    }
    var untracked = 0, pictures = 0;
    for (final MapEntry(key: id, value: r) in _itemRecord.entries) {
      final data = _map(r['data']);
      final vs = _map(data['vyapar_source']);
      final service = _isService(data);
      if (service && !_str(data['item_type']).startsWith('service')) untracked++;
      if (_str(data['image_data_url']).isNotEmpty) pictures++;
      final expected = round2(moved[_str(r['id'])] ?? 0);
      final opening = service ? 0.0 : round2(expected - (_movement[id] ?? 0));
      final unit = _str(data['unit']).toUpperCase();
      plan.items.add(
        ItemsCompanion.insert(
          id: Value(id),
          name: _str(r['name']).isEmpty ? 'Item $id' : _str(r['name']),
          itemType: Value(service ? 'service' : 'product'),
          code: Value(_str(data['barcode'])),
          hsn: Value(_str(data['hsn'])),
          unit: Value(unit.isNotEmpty ? unit : (service ? 'NOS' : 'PCS')),
          salePrice: Value(_num(data['sale_rate'])),
          salePriceInclTax: Value(vs['item_tax_type'] == 1),
          purchasePrice: Value(_num(data['purchase_rate'])),
          purchasePriceInclTax: Value(vs['item_tax_type_purchase'] == 1),
          taxRate: Value(_num(data['gst_rate'])),
          openingStock: Value(opening),
          lowStockAlert: Value(_num(data['low_stock_threshold'])),
          description: Value(_str(vs['item_description'])),
          isActive: Value(_bool(data['is_active'], orElse: true)),
          createdAt: Value(_date(vs['item_date_created']) ?? _date(r['date']) ?? DateTime(2000)),
        ),
      );
      if (!service) plan.expectedStock[id] = expected;
    }
    if (untracked > 0) {
      plan.notes.add(
        '$untracked item${untracked == 1 ? '' : 's'} had stock tracking off in the old ApexBooks and '
        '${untracked == 1 ? 'is' : 'are'} brought in as services, so no stock is counted for them.',
      );
    }
    if (pictures > 0) plan.notes.add('Item pictures ($pictures) are not imported.');
  }

  // ------------------------------------------------------------ documents

  void _documents() {
    final converted = <String, String>{};
    for (final c in _list(d['document_conversions'])) {
      converted[_str(c['source_record_id'])] = _str(c['target_record_id']);
    }
    final skipped = <String, int>{};
    final pendingLinks = <int, String>{}; // plan.txns index -> target record id
    final links = <(int, String, double)>[]; // payment, record it settles, amount
    var advances = 0, taxedAdvances = 0, adjustments = 0;
    final rows = _records.sortedBy<String>((r) => '${_str(r['date'])} ${_str(_map(r['data'])['created_at'])}');

    for (final r in rows) {
      final kind = _str(r['kind']);
      final data = _map(r['data']);
      final rid = _str(r['id']);
      final date = _date(r['date']) ?? DateTime(2000);
      final amount = round2(_num(r['amount']));

      if (_quietKinds.contains(kind)) {
        if (kind == 'advance_application') {
          advances++;
          final source = _byId[_str(data['advance_id'])];
          _expectParty(_partyId[_str(_map(source?['data'])['party_id'])], _recordLines(rid));
        }
        continue;
      }
      if (_openingKinds.contains(kind)) {
        final money = _moneyLines(rid);
        if (money.isNotEmpty) {
          for (final (acc, v) in money) {
            _fold(acc, v, date);
          }
        } else if (kind == 'balance_adjustment') {
          final sign = _str(data['direction']) == 'decrease' ? -1 : 1;
          _fold(_accountFor(data), sign * amount, date);
        } else if (kind == 'bank_opening' || kind == 'cash_opening') {
          _fold(kind == 'cash_opening' ? _cashId : _accountFor(data), amount, date);
        }
        plan.count('Opening balances and adjustments');
        if (kind == 'balance_adjustment') adjustments++;
        continue;
      }
      final type = _docKinds[kind];
      if (type == null) {
        skipped[kind] = (skipped[kind] ?? 0) + 1;
        continue;
      }

      final txnId = _nextTxn++;
      final cancelled = kind == 'cancelled_sales_invoice' ||
          _bool(data['source_cancelled']) ||
          _str(data['status']) == 'cancelled';
      var status = cancelled ? 'cancelled' : 'active';
      if (type.isDraftLike && (converted.containsKey(rid) || _bool(data['vyapar_converted']))) status = 'converted';
      final party = type == TxnType.transfer ? null : _partyFor(r, data);
      final partyLines = _recordLines(rid);
      _expectParty(party, partyLines);

      // Numbering: plain numbers continue the app's own numbering; anything
      // else (INV/26-27/0001, a supplier's bill number) is kept as written.
      final rawNo = _str(r['number']);
      var number = 0;
      var refNo = rawNo;
      if (type != TxnType.purchaseBill && RegExp(r'^\d{1,9}$').hasMatch(rawNo)) {
        number = int.parse(rawNo);
        refNo = '';
      }

      final notes = <String>[_str(data['notes'])];
      final created = DateTime.tryParse(_str(data['created_at']))?.toLocal() ?? date;
      final updated = DateTime.tryParse(_str(data['updated_at']))?.toLocal() ?? created;
      final partyRow = party == null ? null : _map(_partyRecord[party]?['data']);

      TxnsCompanion txn;
      final newLines = <TxnLinesCompanion>[];
      if (type == TxnType.transfer) {
        var from = _cashId, to = _bank;
        final money = _moneyLines(rid);
        final out = money.firstWhereOrNull((m) => m.$2 < 0), into = money.firstWhereOrNull((m) => m.$2 > 0);
        if (out != null && into != null) {
          from = out.$1;
          to = into.$1;
        } else {
          final bank = _accountFor({...data, 'payment_account': 'bank'});
          final other = _bankToAccount[_str(data['to_bank_account_id'])] ?? _bank;
          switch (_str(data['direction'])) {
            case 'bank_to_cash':
              (from, to) = (bank, _cashId);
            case 'bank_to_bank':
              (from, to) = (bank, other);
            default:
              (from, to) = (_cashId, bank);
          }
        }
        notes.add(_str(_map(data['vyapar_source'])['bank_adj_description']));
        txn = TxnsCompanion.insert(
          id: Value(txnId),
          type: type.name,
          refNo: Value(refNo),
          number: Value(number),
          date: date,
          gross: Value(amount),
          taxable: Value(amount),
          total: Value(amount),
          accountId: Value(from),
          toAccountId: Value(to),
          paymentMode: const Value('Bank Transfer'),
          notes: Value(notes.where((s) => s.isNotEmpty).toSet().join('\n')),
          createdAt: Value(created),
          updatedAt: Value(updated),
        );
        plan.count('Cash and bank transfers');
      } else if (type.isPayment || (!type.hasItems && _list(data['lines']).isEmpty)) {
        // Payments, and expenses or income without lines.
        final money = _moneyLines(rid);
        final account = money.isNotEmpty ? money.sortedBy<num>((m) => -m.$2.abs()).first.$1 : _accountFor(data);
        for (final a in _list(data['allocations'])) {
          links.add((txnId, _str(a['document_id']), _num(a['amount'])));
        }
        if (_bool(data['is_advance'])) notes.add('Advance');
        if (_bool(data['advance_tax_event'])) taxedAdvances++;
        var category = '';
        if (type == TxnType.expense || type == TxnType.otherIncome) {
          category = _str(data['category']);
          if (category.isEmpty) category = type == TxnType.expense ? 'General' : 'Other';
        }
        final discount = type.isPayment ? round2(_num(data['discount'])) : 0.0;
        txn = TxnsCompanion.insert(
          id: Value(txnId),
          type: type.name,
          number: Value(number),
          refNo: Value(refNo),
          date: date,
          partyId: Value(party),
          partyName: Value(_str(r['name'])),
          partyGstin: Value(partyRow == null ? '' : Gstin.normalize(_str(partyRow['gstin']))),
          partyPhone: Value(partyRow == null ? '' : _str(partyRow['phone'])),
          gross: Value(amount),
          discount: Value(discount),
          taxable: Value(amount),
          total: Value(amount),
          accountId: Value(account),
          paymentMode: Value(_str(data['payment_mode']).isNotEmpty ? _str(data['payment_mode']) : _modeFor(account)),
          category: Value(category),
          notes: Value(notes.where((s) => s.isNotEmpty).join('\n')),
          status: Value(status),
          createdAt: Value(created),
          updatedAt: Value(updated),
        );
      } else {
        final docLines = _list(data['lines']);
        final docIgst = round2(_num(data['igst']));
        final interState = docIgst != 0 || docLines.any((l) => _str(l['tax_split']) == 'igst');
        var gross = 0.0, disc = 0.0, taxable = 0.0, lineTax = 0.0;
        var sort = 0;
        for (final l in docLines) {
          final itemId = _itemId[_str(l['item_id'])];
          final item = itemId == null ? null : _map(_itemRecord[itemId]?['data']);
          final qty = _num(l['quantity']);
          final rate = _num(l['rate']);
          final lTaxable = round2(_num(l['taxable']));
          final lTax = round2(_num(l['tax']));
          final lDisc = round2(_num(l['discount']) + _num(l['document_discount']));
          final lGross = l.containsKey('gross') ? round2(_num(l['gross'])) : round2(lTaxable + lDisc);
          final lIgst = interState ? lTax : 0.0;
          final lCgst = interState ? 0.0 : round2(lTax / 2);
          final lSgst = interState ? 0.0 : round2(lTax - lCgst);
          gross += lGross;
          disc += lDisc;
          taxable += lTaxable;
          lineTax += lTax;
          var discPct = _num(l['discount_percent']);
          if (discPct == 0 && lDisc != 0 && lGross != 0) discPct = round2(lDisc / lGross * 100);
          final description = _str(l['description']);
          final itemName = itemId == null ? '' : _str(_itemRecord[itemId]?['name']);
          final name = description.isNotEmpty ? description : (itemName.isNotEmpty ? itemName : 'Item');
          final unit = _str(l['unit']).toUpperCase();
          newLines.add(
            TxnLinesCompanion.insert(
              id: Value(_nextLine++),
              txnId: txnId,
              itemId: Value(itemId),
              sortOrder: Value(sort++),
              name: name,
              description: Value(_str(l['details'])),
              hsn: Value(_str(l['hsn']).isNotEmpty ? _str(l['hsn']) : _str(item?['hsn'])),
              unit: Value(unit.isNotEmpty ? unit : _str(item?['unit']).toUpperCase()),
              qty: Value(qty),
              rate: Value(rate),
              discountPercent: Value(discPct),
              discount: Value(lDisc),
              taxRate: Value(_num(l['gst_rate'])),
              priceIncludesTax: Value(_bool(l['price_includes_tax'])),
              taxable: Value(lTaxable),
              cgst: Value(lCgst),
              sgst: Value(lSgst),
              igst: Value(lIgst),
              total: Value(round2(lTaxable + lTax)),
            ),
          );
          final service = item == null || _isService(item);
          if (itemId != null && !service && status == 'active' && type.stockSign != 0) {
            _movement[itemId] = (_movement[itemId] ?? 0) + type.stockSign * qty;
          }
        }
        taxable = round2(taxable);
        var cgst = round2(_num(data['cgst'])), sgst = round2(_num(data['sgst'])), igst = docIgst;
        if (round2(cgst + sgst + igst) == 0 && lineTax != 0) {
          // Older records kept the tax on the lines only.
          igst = interState ? round2(lineTax) : 0;
          cgst = interState ? 0 : round2(lineTax / 2);
          sgst = interState ? 0 : round2(lineTax - cgst);
        }
        final roundOff = round2(_num(data['round_off']));
        // Whatever the old app added on top of the lines (additional
        // charges, tax differences) stays in additional charges, so the
        // total matches to the paisa.
        if (docLines.isEmpty) {
          // A document with no lines (such as a settlement discount booked
          // as a credit note) is all taxable value.
          taxable = round2(amount - cgst - sgst - igst - roundOff);
          gross = taxable;
          if (_bool(data['vyapar_settlement_discount'])) notes.add('Discount allowed when the payment was settled');
        }
        final charges = round2(amount - taxable - cgst - sgst - igst - roundOff);
        final due = _date(data['due_date']);
        var pos = _str(data['place_of_supply']);
        if (pos.length != 2) pos = stateCodeFor(pos);
        if (pos.isEmpty) pos = plan.business.stateCode;
        final money = type.isDraftLike || cancelled ? const <(int, double)>[] : _moneyLines(rid);
        final paid = round2(money.fold(0.0, (x, m) => x + m.$2.abs()));
        if (type == TxnType.expense || type == TxnType.otherIncome) {
          notes.insert(0, _str(data['category']));
        }
        txn = TxnsCompanion.insert(
          id: Value(txnId),
          type: type.name,
          number: Value(number),
          refNo: Value(refNo),
          date: date,
          dueDate: Value(due != null && due != date ? due : null),
          partyId: Value(party),
          partyName: Value(_str(r['name'])),
          partyGstin: Value(Gstin.normalize(_str(data['party_gstin']))),
          partyPhone: Value(_str(data['party_phone'])),
          billingAddress: Value(_str(data['party_address'])),
          shippingAddress: Value(_str(data['shipping_address']) == 'NONE' ? '' : _str(data['shipping_address'])),
          placeOfSupply: Value(pos),
          interState: Value(interState),
          gross: Value(round2(gross)),
          discount: Value(round2(disc)),
          taxable: Value(taxable),
          cgst: Value(cgst),
          sgst: Value(sgst),
          igst: Value(igst),
          additionalCharges: Value(charges),
          roundOff: Value(roundOff),
          total: Value(amount),
          paid: Value(type.hasItems ? paid : 0),
          accountId: Value(money.isEmpty ? (type.hasItems ? null : _accountFor(data)) : money.first.$1),
          paymentMode: Value(money.isEmpty ? 'Cash' : _modeFor(money.first.$1)),
          category: Value(type == TxnType.expense || type == TxnType.otherIncome
              ? (_str(data['category']).isEmpty ? 'General' : _str(data['category']))
              : ''),
          notes: Value(notes.where((s) => s.isNotEmpty).toSet().join('\n')),
          terms: Value(_str(data['terms'])),
          status: Value(status),
          createdAt: Value(created),
          updatedAt: Value(updated),
        );
      }

      plan.txns.add(txn);
      plan.lines.addAll(newLines);
      _txnId[rid] = txnId;
      if (status == 'converted' && converted[rid] != null) pendingLinks[plan.txns.length - 1] = converted[rid]!;
      plan.count(_label(kind, type));
      if (party != null) (_sides[party] ??= {}).add(type.side);
      if (status != 'cancelled' && type != TxnType.transfer) {
        plan.expectedTotals[type] = round2((plan.expectedTotals[type] ?? 0) + amount);
      }
      if (type == TxnType.saleInvoice && status == 'active') {
        plan.expectedSalesTax = round2(
          plan.expectedSalesTax + _num(data['cgst']) + _num(data['sgst']) + _num(data['igst']),
        );
      }
    }

    for (final e in pendingLinks.entries) {
      final dest = _txnId[e.value];
      if (dest != null) plan.txns[e.key] = plan.txns[e.key].copyWith(linkedTxnId: Value(dest));
    }
    for (final e in skipped.entries) {
      plan.notes.add(
        '${e.value} "${e.key.replaceAll('_', ' ')}" record${e.value == 1 ? ' was' : 's were'} not imported '
        '(ApexBooks has no matching document).',
      );
    }
    var unlinked = 0;
    for (final (payment, record, amount) in links) {
      final doc = _txnId[record];
      if (doc == null || !plan.settle(payment, doc, amount)) unlinked++;
    }
    if (unlinked > 0) {
      plan.notes.add(
        '$unlinked link${unlinked == 1 ? '' : 's'} between payments and invoices could not be brought in. '
        'Those payments settle the oldest unpaid invoices instead. Party balances are not affected.',
      );
    }
    if (advances > 0) {
      plan.notes.add(
        '$advances advance adjustment${advances == 1 ? '' : 's'} are not separate entries here: the advance '
        'payment already counts against the customer\'s balance.',
      );
    }
    if (taxedAdvances > 0) {
      plan.notes.add(
        'GST that the old ApexBooks charged on $taxedAdvances advance receipt${taxedAdvances == 1 ? '' : 's'} '
        'is not tracked separately; the GST is on the invoices the advances were applied to.',
      );
    }
    if (adjustments > 0) {
      plan.notes.add(
        '$adjustments cash or bank balance adjustment${adjustments == 1 ? '' : 's'} became part of the '
        'account\'s opening balance instead of a document, so your profit and loss stays clean.',
      );
    }
    if (_records.any((r) => r['kind'] == 'loan_opening')) {
      plan.notes.add(
        'Loan money received went into the opening balance of the account it reached. ApexBooks has no '
        'loan register yet, so the loan itself is not imported.',
      );
    }
  }

  String _label(String kind, TxnType type) => switch (kind) {
    'cancelled_sales_invoice' => 'Cancelled invoices',
    'sales_order' => 'Sale orders',
    'bank_transfer' => 'Cash and bank transfers',
    _ => switch (type) {
      TxnType.saleInvoice => 'Sale invoices',
      TxnType.purchaseBill => 'Purchase bills',
      TxnType.paymentIn => 'Payments in',
      TxnType.paymentOut => 'Payments out',
      TxnType.saleReturn => 'Credit notes',
      TxnType.purchaseReturn => 'Debit notes',
      TxnType.estimate => 'Estimates',
      TxnType.purchaseOrder => 'Purchase orders',
      TxnType.deliveryChallan => 'Delivery challans',
      TxnType.expense => 'Expenses',
      TxnType.otherIncome => 'Other income',
      TxnType.transfer => 'Cash and bank transfers',
    },
  };

  // ------------------------------------------------------------ journals

  /// Journals entered by hand in the old app, with no document behind them.
  void _manualJournals() {
    final posted = _postings.values.expand((j) => j).toSet();
    final manual = _list(d['journals']).where((j) => !posted.contains(_str(j['id']))).toList()
      ..sortBy<String>((j) => _str(j['date']));
    if (manual.isEmpty) return;

    // Asset accounts the user made themselves (such as TDS receivable) that
    // only ever trade with cash or bank become accounts here too, so the
    // money in them stays visible.
    for (final j in manual) {
      final ls = _lines[_str(j['id'])] ?? const [];
      if (ls.length != 2) continue;
      final ids = ls.map((l) => _str(l['account_id'])).toList();
      final known = ids.where(_ledgerToAccount.containsKey).length;
      final other = ids.firstWhereOrNull((a) => !_ledgerToAccount.containsKey(a));
      if (known == 1 &&
          other != null &&
          _ledgerCategory[other] == 'asset' &&
          !(_code[other] ?? '').startsWith('SYS-')) {
        final name = _ledgerName[other] ?? 'Other account';
        _ledgerToAccount[other] = _addAccount(name, 'bank');
        plan.notes.add(
          '"$name" from the old ApexBooks is an account under Cash and Bank here, so the money in it stays visible.',
        );
      }
    }

    // Each journal's effect on cash and bank accounts and on what parties
    // owe ('P').
    Map<String, double> effect(Map<String, dynamic> j) {
      final out = <String, double>{};
      for (final l in _lines[_str(j['id'])] ?? const <Map<String, dynamic>>[]) {
        final ledger = _str(l['account_id']);
        final acc = _ledgerToAccount[ledger];
        final key = acc != null ? 'A$acc' : (_partyCodes.contains(_code[ledger]) ? 'P' : null);
        if (key != null) out[key] = (out[key] ?? 0) + _signed(l);
      }
      out.removeWhere((_, v) => round2(v) == 0);
      return out;
    }

    final effects = [for (final j in manual) effect(j)];
    final done = List<bool>.filled(manual.length, false);
    // Entries that undo each other (a reversal, or money parked and then
    // released) leave nothing behind.
    for (var i = 0; i < manual.length; i++) {
      if (done[i] || effects[i].isEmpty) continue;
      for (var k = i + 1; k < manual.length; k++) {
        if (done[k]) continue;
        final keys = {...effects[i].keys, ...effects[k].keys};
        if (keys.every((x) => round2((effects[i][x] ?? 0) + (effects[k][x] ?? 0)) == 0)) {
          done[i] = done[k] = true;
          break;
        }
      }
    }

    var folded = 0;
    for (var i = 0; i < manual.length; i++) {
      if (done[i]) continue;
      final j = manual[i];
      final e = effects[i];
      if (e.isEmpty) continue;
      final date = _date(j['date']) ?? DateTime(2000);
      final memo = _str(j['memo']);
      final ref = _str(j['reference']);
      final money = {
        for (final x in e.entries)
          if (x.key.startsWith('A')) int.parse(x.key.substring(1)): round2(x.value),
      };
      final p = round2(e['P'] ?? 0);
      if (p != 0 && money.length == 1 && round2(money.values.first + p) == 0) {
        final party = _partyInMemo(memo);
        if (party != null) {
          final acc = money.keys.first;
          final into = money.values.first > 0;
          final type = into ? TxnType.paymentIn : TxnType.paymentOut;
          final amount = money.values.first.abs();
          plan.txns.add(
            TxnsCompanion.insert(
              id: Value(_nextTxn++),
              type: type.name,
              refNo: Value(ref),
              date: date,
              partyId: Value(party),
              partyName: Value(_str(_partyRecord[party]?['name'])),
              gross: Value(amount),
              taxable: Value(amount),
              total: Value(amount),
              accountId: Value(acc),
              paymentMode: Value(_modeFor(acc)),
              notes: Value(memo),
            ),
          );
          _expectedParty[party] = (_expectedParty[party] ?? 0) + p;
          (_sides[party] ??= {}).add(type.side);
          plan.expectedTotals[type] = round2((plan.expectedTotals[type] ?? 0) + amount);
          plan.count('Receipts and payments entered as journals');
          continue;
        }
      }
      if (p == 0 && money.length == 2 && round2(money.values.first + money.values.last) == 0) {
        final from = money.entries.firstWhere((m) => m.value < 0).key;
        final to = money.entries.firstWhere((m) => m.value > 0).key;
        final amount = money[to]!;
        plan.txns.add(
          TxnsCompanion.insert(
            id: Value(_nextTxn++),
            type: TxnType.transfer.name,
            refNo: Value(ref),
            date: date,
            gross: Value(amount),
            taxable: Value(amount),
            total: Value(amount),
            accountId: Value(from),
            toAccountId: Value(to),
            paymentMode: const Value('Bank Transfer'),
            notes: Value(memo),
          ),
        );
        plan.count('Cash and bank transfers');
        continue;
      }
      for (final m in money.entries) {
        _fold(m.key, m.value, date);
      }
      if (money.isNotEmpty) folded++;
    }
    if (folded > 0) {
      plan.notes.add(
        '$folded journal entr${folded == 1 ? 'y' : 'ies'} with no document changed a cash or bank balance. '
        'They became part of that account\'s opening balance, so the balance matches.',
      );
    }
  }

  /// The one party whose name, without words like Pvt and Ltd, appears in
  /// a journal's memo.
  int? _partyInMemo(String memo) {
    final text = ' ${_words(memo)} ';
    final hits = <int>{};
    for (final MapEntry(key: id, value: r) in _partyRecord.entries) {
      final core = _words(_str(r['name']))
          .split(' ')
          .where((w) => w.isNotEmpty && !const {'m', 's', 'ms', 'pvt', 'private', 'ltd', 'limited', 'llp', 'the', 'co'}.contains(w))
          .join(' ');
      if (core.length >= 4 && text.contains(' $core ')) hits.add(id);
    }
    return hits.length == 1 ? hits.first : null;
  }

  String _words(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
}
