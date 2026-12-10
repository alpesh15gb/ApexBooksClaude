import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../core/indian_states.dart';
import '../../core/theme.dart';
import '../../data/business.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/repos.dart';
import '../../data/txn_type.dart';
import '../../pdf/pdf_actions.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import 'doc_draft.dart';
import 'line_editor_sheet.dart';
import 'pickers.dart';
import 'txn_detail_screen.dart';

/// Create or edit any document with item lines: invoices, estimates,
/// challans, credit/debit notes, purchase bills and orders.
class TxnFormScreen extends ConsumerStatefulWidget {
  const TxnFormScreen({
    super.key,
    required this.type,
    this.editId,
    this.partyId,
    this.convertFromId,
    this.returnOfId,
    this.convertFromIdForCopy,
  });

  final TxnType type;
  final int? editId;
  final int? partyId;

  /// Estimate / challan / purchase order being converted.
  final int? convertFromId;

  /// Invoice or bill this credit/debit note returns goods from.
  final int? returnOfId;

  /// Document to copy as a new one of the same type (Duplicate).
  final int? convertFromIdForCopy;

  @override
  ConsumerState<TxnFormScreen> createState() => _TxnFormScreenState();
}

class _TxnFormScreenState extends ConsumerState<TxnFormScreen> {
  bool _loading = true;
  bool _saving = false;
  late BusinessProfile _business;
  late AppPrefs _prefs;

  String _prefix = '';
  int _number = 1;
  final _refNo = TextEditingController();
  DateTime _date = DateTime.now();
  DateTime? _dueDate;
  Party? _party;
  bool _cashSale = false;
  final _cashName = TextEditingController();
  String _placeOfSupply = '';
  final List<LineDraft> _lines = [];
  final _charges = TextEditingController();
  bool _roundOff = true;
  final _paid = TextEditingController();
  bool _fullyPaid = false;
  int? _accountId;
  String _mode = 'Cash';
  final _notes = TextEditingController();
  final _terms = TextEditingController();
  int? _originalId;
  Txn? _original;

  TxnType get type => widget.type;
  bool get _hasPayment => !type.isDraftLike;
  bool get _inter => isInterState(_business.stateCode, _placeOfSupply);

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    for (final c in [_refNo, _cashName, _charges, _paid, _notes, _terms]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _init() async {
    _business = await ref.read(businessProvider.future);
    _prefs = await ref.read(prefsProvider.future);
    final repo = ref.read(txnRepoProvider);
    final db = ref.read(databaseProvider);
    _roundOff = _prefs.roundOff;
    _placeOfSupply = _business.stateCode;
    _accountId = await db.cashAccountId();
    _terms.text = type.side == TxnSide.sale ? _business.terms : '';

    TxnWithLines? source;
    if (widget.editId != null) {
      source = await repo.load(widget.editId!);
      final t = source!.txn;
      _original = t;
      _originalId = t.id;
      _prefix = t.prefix;
      _number = t.number;
      _date = t.date;
      _dueDate = t.dueDate;
      _refNo.text = t.refNo;
      _placeOfSupply = t.placeOfSupply;
      _charges.text = numInput(t.additionalCharges);
      _roundOff = t.roundOff != 0 || _prefs.roundOff;
      _paid.text = numInput(t.paid);
      _fullyPaid = t.paid > 0 && (t.paid - t.total).abs() < 0.01;
      _accountId = t.accountId ?? _accountId;
      _mode = t.paymentMode;
      _notes.text = t.notes;
      _terms.text = t.terms;
      if (t.partyId != null) {
        _party = await ref.read(partyRepoProvider).byId(t.partyId!);
      } else {
        _cashSale = true;
        _cashName.text = t.partyName;
      }
    } else {
      _prefix = _prefs.prefixFor(type);
      _number = await repo.nextNumber(type);
      final fromId = widget.convertFromId ?? widget.returnOfId ?? widget.convertFromIdForCopy;
      if (fromId != null) {
        source = await repo.load(fromId);
        final t = source!.txn;
        if (t.partyId != null) _party = await ref.read(partyRepoProvider).byId(t.partyId!);
        if (t.partyId == null) {
          _cashSale = true;
          _cashName.text = t.partyName;
        }
        _placeOfSupply = t.placeOfSupply;
        _charges.text = widget.returnOfId == null ? numInput(t.additionalCharges) : '';
        _notes.text = t.notes;
        if (widget.returnOfId != null) _refNo.text = '${t.prefix}${t.number}';
        if (widget.convertFromId != null) _refNo.text = t.refNo;
      } else if (widget.partyId != null) {
        _party = await ref.read(partyRepoProvider).byId(widget.partyId!);
        _applyPartyDefaults();
      }
    }
    if (source != null) {
      _lines.addAll(source.lines.map(LineDraft.fromLine));
    }
    if (mounted) setState(() => _loading = false);
  }

  void _applyPartyDefaults() {
    final p = _party;
    if (p == null) return;
    _placeOfSupply = p.stateCode.isNotEmpty ? p.stateCode : _business.stateCode;
    if (p.creditDays > 0 && (type == TxnType.saleInvoice || type == TxnType.purchaseBill)) {
      _dueDate = _date.add(Duration(days: p.creditDays));
    }
  }

  DocTotals get _totals => totalsFor(_lines,
      interState: _inter, additionalCharges: parseAmount(_charges.text), roundOff: _roundOff);

  Future<void> _pickParty() async {
    final pick = await showPartyPicker(context, type: type);
    if (pick == null) return;
    if (pick.cashSale) {
      setState(() {
        _party = null;
        _cashSale = true;
        _placeOfSupply = _business.stateCode;
      });
      return;
    }
    final p = await ref.read(partyRepoProvider).byId(pick.partyId!);
    setState(() {
      _party = p;
      _cashSale = false;
      _applyPartyDefaults();
    });
  }

  Future<void> _addItems() async {
    final picked = await showItemPicker(context, type: type);
    if (picked == null || picked.isEmpty) return;
    setState(() {
      for (final l in picked) {
        final existing = l.itemId == null
            ? null
            : _lines.where((x) => x.itemId == l.itemId && x.rate == l.rate).firstOrNull;
        if (existing != null) {
          existing.qty += l.qty;
        } else {
          _lines.add(l);
        }
      }
    });
    // Open the editor straight away for a custom line.
    if (picked.length == 1 && picked.first.itemId == null) {
      await _editLine(_lines.length - 1);
    }
  }

  Future<void> _editLine(int index) async {
    final res = await showLineEditor(context, _lines[index], interState: _inter);
    if (res == null) return;
    setState(() {
      if (res.deleted) {
        _lines.removeAt(index);
      } else if (res.line != null) {
        _lines[index] = res.line!;
      }
    });
  }

  Future<void> _editNumber() async {
    final prefix = TextEditingController(text: _prefix);
    final number = TextEditingController(text: '$_number');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${type.shortLabel} number'),
        content: Row(
          children: [
            SizedBox(
              width: 90,
              child: TextField(controller: prefix, decoration: const InputDecoration(labelText: 'Prefix')),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: number,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Number'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        _prefix = prefix.text.trim();
        _number = int.tryParse(number.text.trim()) ?? _number;
      });
    }
  }

  Future<void> _save({bool share = false}) async {
    if (_saving) return;
    if (type.needsParty && _party == null && !(type == TxnType.saleInvoice && _cashSale)) {
      showSnack(context, 'Select a ${type.partyRole.toLowerCase()} first');
      return;
    }
    if (_lines.isEmpty) {
      showSnack(context, 'Add at least one item');
      return;
    }
    final repo = ref.read(txnRepoProvider);
    final totals = _totals;
    var paid = _hasPayment ? (_fullyPaid ? totals.total : parseAmount(_paid.text)) : 0.0;
    if (_cashSale) paid = totals.total;
    if (paid > totals.total + 0.009) {
      showSnack(context, '${type.paidLabel} amount is more than the total');
      return;
    }
    if (await repo.numberTaken(type, _prefix, _number, exceptId: _originalId)) {
      if (!mounted) return;
      final go = await confirmDialog(context,
          title: 'Number already used',
          message: '$_prefix$_number is already used by another ${type.shortLabel.toLowerCase()}. Save anyway?',
          confirm: 'Save anyway',
          destructive: false);
      if (!go) return;
    }
    // Stock warning for documents that take stock out.
    if (type.stockSign < 0 && _prefs.lowStockWarning && mounted) {
      final snap = await ref.read(snapshotProvider.future);
      final previous = <int, double>{};
      if (_originalId != null && _original?.status == 'active') {
        final old = await repo.load(_originalId!);
        for (final l in old?.lines ?? const <TxnLine>[]) {
          if (l.itemId != null) previous[l.itemId!] = (previous[l.itemId!] ?? 0) + l.qty;
        }
      }
      final short = <String>[];
      final need = <int, double>{};
      for (final l in _lines) {
        if (l.itemId != null) need[l.itemId!] = (need[l.itemId!] ?? 0) + l.qty;
      }
      for (final e in need.entries) {
        final item = snap.itemById[e.key];
        if (item == null || item.itemType == 'service') continue;
        final available = (snap.stock[e.key] ?? 0) + (previous[e.key] ?? 0);
        if (e.value > available + 1e-9) short.add('${item.name} (in stock ${qtyFmt(available)})');
      }
      if (short.isNotEmpty && mounted) {
        final go = await confirmDialog(context,
            title: 'Not enough stock',
            message: '${short.join('\n')}\n\nStock will go negative. Save anyway?',
            confirm: 'Save anyway',
            destructive: false);
        if (!go) return;
      }
    }
    setState(() => _saving = true);
    final companion = docCompanion(
      id: _originalId,
      type: type,
      prefix: _prefix,
      number: _number,
      refNo: _refNo.text.trim(),
      date: _date,
      dueDate: _dueDate,
      party: _party,
      partyName: _cashSale ? (_cashName.text.trim().isEmpty ? 'Cash sale' : _cashName.text.trim()) : '',
      placeOfSupply: _placeOfSupply,
      interState: _inter,
      totals: totals,
      paid: paid,
      accountId: _accountId,
      paymentMode: _mode,
      notes: _notes.text.trim(),
      terms: _terms.text.trim(),
    );
    final id = await repo.save(
      companion,
      [for (final l in _lines) l.toCompanion(_inter)],
      convertedFromId: widget.convertFromId,
    );
    if (!mounted) return;
    if (share) {
      final doc = await repo.load(id);
      if (doc != null) await shareDocumentPdf(_business, doc);
    }
    if (!mounted) return;
    if (widget.editId != null) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (_) => TxnDetailScreen(txnId: id)));
    }
    showSnack(context, '${type.shortLabel} $_prefix$_number saved');
  }

  @override
  Widget build(BuildContext context) {
    final title = '${widget.editId == null ? (widget.convertFromId != null ? 'Convert to' : 'New') : 'Edit'} ${type.shortLabel}';
    if (_loading) {
      return Scaffold(appBar: AppBar(title: Text(title)), body: const Center(child: CircularProgressIndicator()));
    }
    final snap = ref.watch(snapshotProvider).value;
    final totals = _totals;
    final paid = _hasPayment ? (_fullyPaid || _cashSale ? totals.total : parseAmount(_paid.text)) : 0.0;
    final cs = Theme.of(context).colorScheme;
    final accounts = snap?.accounts ?? const <Account>[];
    final account = accounts.where((a) => a.id == _accountId).firstOrNull;

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      bottomNavigationBar: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            color: cs.surface,
            border: Border(top: BorderSide(color: cs.outlineVariant)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Total', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                    FittedBox(
                      child: Text(inr(totals.total),
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: _saving ? null : () => _save(share: true),
                child: const Text('Save & Share'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        children: [
          // Number and dates
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: _editNumber,
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: '${type.shortLabel} no.',
                              suffixIcon: const Icon(Icons.edit, size: 16),
                            ),
                            child: Text('$_prefix$_number', style: const TextStyle(fontWeight: FontWeight.w600)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DateField(
                          label: 'Date',
                          value: _date,
                          onChanged: (d) => setState(() {
                            final old = _date;
                            _date = d ?? _date;
                            if (_dueDate != null) _dueDate = _dueDate!.add(_date.difference(old));
                          }),
                        ),
                      ),
                    ],
                  ),
                  if (type == TxnType.saleInvoice || type == TxnType.purchaseBill || type == TxnType.estimate) ...[
                    const SizedBox(height: 12),
                    DateField(
                      label: type == TxnType.estimate ? 'Valid till' : 'Due date',
                      value: _dueDate,
                      allowClear: true,
                      onChanged: (d) => setState(() => _dueDate = d),
                    ),
                  ],
                  if (type != TxnType.estimate) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _refNo,
                      decoration: InputDecoration(
                        labelText: switch (type) {
                          TxnType.purchaseBill => 'Supplier bill no.',
                          TxnType.saleReturn || TxnType.purchaseReturn => 'Against invoice / bill no.',
                          TxnType.saleInvoice => 'PO / reference no. (optional)',
                          _ => 'Reference no. (optional)',
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Party
          Card(
            clipBehavior: Clip.antiAlias,
            child: _party == null && !_cashSale
                ? ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    leading: CircleAvatar(
                        backgroundColor: cs.primaryContainer, child: Icon(Icons.person_add_alt, color: cs.primary)),
                    title: Text('Select ${type.partyRole}',
                        style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
                    subtitle: Text(type == TxnType.saleInvoice
                        ? 'Pick a party, add a new one or bill as cash sale'
                        : 'Pick a party or add a new one'),
                    onTap: _pickParty,
                  )
                : Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(type.partyRole.toUpperCase(),
                                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant, letterSpacing: 0.6)),
                            const Spacer(),
                            TextButton(onPressed: _pickParty, child: const Text('Change')),
                          ],
                        ),
                        if (_cashSale)
                          TextField(
                            controller: _cashName,
                            decoration: const InputDecoration(
                                labelText: 'Customer name (optional)', hintText: 'Cash sale'),
                          )
                        else ...[
                          Row(
                            children: [
                              InitialsAvatar(_party!.name),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_party!.name,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                                    if (_party!.gstin.isNotEmpty)
                                      Text('GSTIN ${_party!.gstin}', style: const TextStyle(fontSize: 12))
                                    else
                                      Text('Unregistered', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                                  ],
                                ),
                              ),
                              if (snap != null) BalanceText(snap.partyBalance[_party!.id] ?? 0, showLabel: true),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        InkWell(
                          onTap: () async {
                            final s = await pickState(context, current: _placeOfSupply);
                            if (s != null) setState(() => _placeOfSupply = s.code);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                Icon(Icons.place_outlined, size: 18, color: cs.onSurfaceVariant),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Place of supply: ${stateName(_placeOfSupply).isEmpty ? 'Not set' : stateName(_placeOfSupply)}',
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ),
                                StatusPill(
                                  label: _inter ? 'IGST' : 'CGST + SGST',
                                  color: _inter ? AppColors.accent : AppColors.brand,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 12),
          // Items
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                  child: Row(
                    children: [
                      Text('Items (${_lines.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      if (_lines.isNotEmpty)
                        TextButton.icon(onPressed: _addItems, icon: const Icon(Icons.add), label: const Text('Add')),
                    ],
                  ),
                ),
                for (var i = 0; i < _lines.length; i++) ...[
                  const Divider(height: 1),
                  _LineTile(
                    index: i + 1,
                    line: _lines[i],
                    interState: _inter,
                    onTap: () => _editLine(i),
                    onQty: (q) => setState(() => _lines[i].qty = q),
                  ),
                ],
                if (_lines.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: OutlinedButton.icon(
                      onPressed: _addItems,
                      icon: const Icon(Icons.add_shopping_cart),
                      label: const Text('Add items'),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Totals
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  KeyValueRow('Item total', inr(totals.gross)),
                  if (totals.discount > 0) KeyValueRow('Discount', '- ${inr(totals.discount)}'),
                  KeyValueRow('Taxable value', inr(totals.taxable)),
                  for (final e in (totals.byRate.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
                    if (e.key > 0) ...[
                      if (_inter)
                        KeyValueRow('IGST @ ${rateLabel(e.key)}', inr(e.value.igst))
                      else ...[
                        KeyValueRow('CGST @ ${rateLabel(e.key / 2)}', inr(e.value.cgst)),
                        KeyValueRow('SGST @ ${rateLabel(e.key / 2)}', inr(e.value.sgst)),
                      ],
                    ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Expanded(child: Text('Additional charges\n(shipping, packing; no GST)')),
                      SizedBox(
                        width: 140,
                        child: AmountField(
                          controller: _charges,
                          label: 'Amount',
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Round off'),
                    subtitle: totals.roundOff == 0 ? null : Text(inr(totals.roundOff)),
                    value: _roundOff,
                    onChanged: (v) => setState(() => _roundOff = v),
                  ),
                  const Divider(),
                  KeyValueRow('Total amount', inr(totals.total), bold: true),
                ],
              ),
            ),
          ),
          if (_hasPayment) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                              type.cashSign > 0 ? 'Payment received' : 'Payment made',
                              style: const TextStyle(fontWeight: FontWeight.w700)),
                        ),
                        if (!_cashSale)
                          Row(
                            children: [
                              Checkbox(
                                value: _fullyPaid,
                                onChanged: (v) => setState(() {
                                  _fullyPaid = v ?? false;
                                  _paid.text = _fullyPaid ? numInput(totals.total) : '';
                                }),
                              ),
                              Text(type.cashSign > 0 ? 'Fully received' : 'Fully paid'),
                            ],
                          ),
                      ],
                    ),
                    if (_cashSale)
                      Text('Cash sales are always fully paid.',
                          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                    if (!_cashSale && !_fullyPaid)
                      AmountField(
                        controller: _paid,
                        label: '${type.paidLabel} amount',
                        onChanged: (_) => setState(() {}),
                      ),
                    if (paid > 0) ...[
                      const SizedBox(height: 12),
                      PickerField(
                        label: type.cashSign > 0 ? 'Received in' : 'Paid from',
                        valueText: account?.name,
                        icon: account?.kind == 'bank' ? Icons.account_balance_outlined : Icons.payments_outlined,
                        onTap: () async {
                          final a = await showAccountPicker(context, accounts, selectedId: _accountId);
                          if (a != null) {
                            setState(() {
                              _accountId = a.id;
                              if (a.kind == 'cash') {
                                _mode = 'Cash';
                              } else if (_mode == 'Cash') {
                                _mode = 'UPI';
                              }
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final m in paymentModes)
                            ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(m),
                              selected: _mode == m,
                              onSelected: (_) => setState(() => _mode = m),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 8),
                    KeyValueRow('Balance due', inr(totals.total - paid),
                        bold: true,
                        color: totals.total - paid > 0.009 ? AppColors.negative : AppColors.positive),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Card(
            child: ExpansionTile(
              shape: const Border(),
              title: const Text('Notes and terms'),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                TextField(
                  controller: _notes,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Notes (printed on the document)'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _terms,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Terms and conditions'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LineTile extends StatelessWidget {
  const _LineTile({
    required this.index,
    required this.line,
    required this.interState,
    required this.onTap,
    required this.onQty,
  });

  final int index;
  final LineDraft line;
  final bool interState;
  final VoidCallback onTap;
  final ValueChanged<double> onQty;

  @override
  Widget build(BuildContext context) {
    final c = line.calc(interState);
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$index. ${line.name}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    '${qtyFmt(line.qty)} ${line.unit} × ${inr(line.rate)}'
                    '${line.priceIncludesTax ? ' (incl. tax)' : ''}'
                    '${line.discountPercent > 0 ? ' · ${line.discountPercent.toStringAsFixed(line.discountPercent == line.discountPercent.roundToDouble() ? 0 : 2)}% off' : ''}',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  Text('GST ${rateLabel(line.taxRate)} · ${inr(c.tax)}',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(inr(c.total), style: const TextStyle(fontWeight: FontWeight.w700)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.remove_circle_outline, size: 20),
                      onPressed: line.qty > 1 ? () => onQty(line.qty - 1) : null,
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add_circle_outline, size: 20),
                      onPressed: () => onQty(line.qty + 1),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
