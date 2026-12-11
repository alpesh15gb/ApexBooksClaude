import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../core/indian_states.dart';
import '../../data/business.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/repos.dart';
import '../../data/txn_type.dart';
import '../../pdf/pdf_actions.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../sales/doc_actions.dart';
import '../sales/doc_list.dart' show isWideScreen;
import '../sales/sales_logic.dart';
import 'doc_draft.dart';
import 'line_editor_sheet.dart';
import 'pickers.dart';
import 'txn_detail_screen.dart';

/// Create or edit any document with item lines: invoices, estimates,
/// challans, credit/debit notes, purchase bills and orders.
///
/// Essentials come first (party, items, totals); everything optional sits
/// under "More details". The total stays pinned at the bottom with Save and
/// Save & share. Ctrl S saves on desktop.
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
  bool get _hasDueDate =>
      type == TxnType.saleInvoice || type == TxnType.purchaseBill || type == TxnType.estimate;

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
      _dueDate = dueDateFor(_date, p.creditDays);
    }
  }

  DocTotals get _totals => totalsFor(_lines,
      interState: _inter, additionalCharges: parseAmount(_charges.text), roundOff: _roundOff);

  double _paidFor(DocTotals totals) =>
      _hasPayment ? (_fullyPaid || _cashSale ? totals.total : parseAmount(_paid.text)) : 0.0;

  // ---------------------------------------------------------------- party

  Future<void> _pickParty() async {
    final pick = await showPartyPicker(context, type: type);
    if (pick == null) return;
    if (pick.cashSale) {
      _setCashSale(true);
      return;
    }
    await _usePartyId(pick.partyId!);
  }

  Future<void> _usePartyId(int id) async {
    final p = await ref.read(partyRepoProvider).byId(id);
    if (!mounted) return;
    setState(() {
      _party = p;
      _cashSale = false;
      _applyPartyDefaults();
    });
  }

  void _setCashSale(bool on) {
    setState(() {
      _cashSale = on;
      if (on) {
        _party = null;
        _placeOfSupply = _business.stateCode;
      }
    });
  }

  // ---------------------------------------------------------------- lines

  void _mergeLines(List<LineDraft> picked) {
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
  }

  Future<void> _addItems() async {
    final picked = await showItemPicker(context, type: type);
    if (picked == null || picked.isEmpty) return;
    _mergeLines(picked);
    // Open the editor straight away for a custom line.
    if (picked.length == 1 && picked.first.itemId == null) {
      await _editLine(_lines.length - 1);
    }
  }

  void _quickAdd(Item item) {
    _mergeLines([LineDraft.fromItem(item, salePrice: type.usesSalePrice)]);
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

  void _removeLine(int index) {
    final removed = _lines[index];
    setState(() => _lines.removeAt(index));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Removed ${removed.name}'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            if (!mounted) return;
            setState(() => _lines.insert(index.clamp(0, _lines.length), removed));
          },
        ),
      ));
  }

  // ---------------------------------------------------------------- meta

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
              child: TextField(
                controller: prefix,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Prefix'),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: TextField(
                controller: number,
                autofocus: true,
                keyboardType: TextInputType.number,
                onSubmitted: (_) => Navigator.pop(ctx, true),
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
    prefix.dispose();
    number.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d == null) return;
    setState(() {
      final old = _date;
      _date = d;
      if (_dueDate != null) _dueDate = _dueDate!.add(_date.difference(old));
    });
  }

  Future<void> _pickDueDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? _date.add(const Duration(days: 15)),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => _dueDate = d);
  }

  Future<void> _pickPlaceOfSupply() async {
    final s = await pickState(context, current: _placeOfSupply);
    if (s != null) setState(() => _placeOfSupply = s.code);
  }

  // ---------------------------------------------------------------- save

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
      if (doc != null) {
        try {
          await shareDocPdf(ref, doc);
        } catch (e) {
          if (mounted) showSnack(context, 'Saved, but could not share: $e');
        }
      }
    }
    if (!mounted) return;
    if (widget.editId != null) {
      Navigator.pop(context);
      showSnack(context, '${type.shortLabel} $_prefix$_number saved');
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => TxnDetailScreen(txnId: id, justSaved: !share)),
      );
      if (share) showSnack(context, '${type.shortLabel} $_prefix$_number saved');
    }
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final verb = widget.editId == null
        ? (widget.convertFromId != null ? 'Convert to' : 'New')
        : 'Edit';
    final title = '$verb ${type.shortLabel.toLowerCase()}';
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const Padding(padding: EdgeInsets.all(Space.lg), child: SkeletonList(count: 4)),
      );
    }
    final snap = ref.watch(snapshotProvider).value;
    final allLines = ref.watch(allLinesProvider).value ?? const <TxnLine>[];
    final totals = _totals;
    final paid = _paidFor(totals);

    final party = _PartySection(
      type: type,
      party: _party,
      cashSale: _cashSale,
      cashName: _cashName,
      balance: _party == null ? null : snap?.partyBalance[_party!.id],
      recent: snap == null || _party != null || _cashSale
          ? const []
          : [
              for (final id in recentPartyIds(snap.txns, type.side))
                ?snap.partyById[id],
            ],
      placeOfSupply: _placeOfSupply,
      interState: _inter,
      onPick: _pickParty,
      onRecent: (p) => _usePartyId(p.id),
      onCashSale: type == TxnType.saleInvoice ? _setCashSale : null,
      onPlaceOfSupply: _pickPlaceOfSupply,
    );

    final recentItems = snap == null
        ? const <Item>[]
        : [
            for (final id in recentItemIds(snap.txns, allLines, type.side))
              if (snap.itemById[id] case final i?)
                if (!_lines.any((l) => l.itemId == i.id)) i,
          ];

    final items = _ItemsSection(
      lines: _lines,
      interState: _inter,
      recent: recentItems,
      onAdd: _addItems,
      onQuickAdd: _quickAdd,
      onEdit: _editLine,
      onRemove: _removeLine,
      onQty: (i, q) => setState(() => _lines[i].qty = q),
    );

    final totalsPanel = _TotalsPanel(totals: totals, interState: _inter, lineCount: _lines.length);
    final payment = _hasPayment ? _paymentPanel(context, snap, totals, paid) : null;
    final more = _moreDetails(context);

    final meta = _MetaStrip(
      type: type,
      number: '$_prefix$_number',
      date: _date,
      dueDate: _hasDueDate ? _dueDate : null,
      showDue: _hasDueDate,
      onNumber: _editNumber,
      onDate: _pickDate,
      onDue: _pickDueDate,
      onClearDue: () => setState(() => _dueDate = null),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => _save(),
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () => _save(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(title),
            actions: [
              if (isWideScreen(context))
                Padding(
                  padding: const EdgeInsets.only(right: Space.md),
                  child: Center(
                    child: Text('Ctrl S to save',
                        style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
                  ),
                ),
            ],
          ),
          bottomNavigationBar: _TotalBar(
            total: totals.total,
            tax: totals.cgst + totals.sgst + totals.igst,
            due: _hasPayment ? totals.total - paid : null,
            saving: _saving,
            onSave: () => _save(),
            onShare: () => _save(share: true),
          ),
          body: LayoutBuilder(builder: (context, c) {
            final wide = c.maxWidth >= 900;
            if (wide) {
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(Space.xl, Space.lg, Space.xl, Space.xxl),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1180),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 7,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              meta,
                              const SizedBox(height: Space.md),
                              party,
                              const SizedBox(height: Space.md),
                              items,
                              const SizedBox(height: Space.md),
                              more,
                            ],
                          ),
                        ),
                        const SizedBox(width: Space.lg),
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              totalsPanel,
                              if (payment != null) ...[const SizedBox(height: Space.md), payment],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(Space.md, Space.md, Space.md, Space.xxl),
              children: [
                meta,
                const SizedBox(height: Space.md),
                party,
                const SizedBox(height: Space.md),
                items,
                if (_lines.isNotEmpty) ...[const SizedBox(height: Space.md), totalsPanel],
                if (payment != null) ...[const SizedBox(height: Space.md), payment],
                const SizedBox(height: Space.md),
                more,
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _paymentPanel(BuildContext context, BooksSnapshot? snap, DocTotals totals, double paid) {
    final accounts = snap?.accounts ?? const <Account>[];
    final account = accounts.where((a) => a.id == _accountId).firstOrNull;
    final received = type.cashSign > 0;
    final due = totals.total - paid;
    final state = _cashSale || _fullyPaid ? 2 : (parseAmount(_paid.text) > 0 || _paid.text.isNotEmpty ? 1 : 0);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(Icons.payments_outlined, color: AppColors.positive, size: 34),
              const SizedBox(width: Space.md),
              Expanded(
                child: Text(received ? 'Payment received' : 'Payment made',
                    style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          if (_cashSale)
            Text('Cash sales are always fully paid.',
                style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant))
          else
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(value: 0, label: Text('Not yet')),
                const ButtonSegment(value: 1, label: Text('Part')),
                ButtonSegment(value: 2, label: Text(received ? 'Full' : 'Full')),
              ],
              selected: {state},
              onSelectionChanged: (s) => setState(() {
                switch (s.first) {
                  case 0:
                    _fullyPaid = false;
                    _paid.text = '';
                  case 1:
                    _fullyPaid = false;
                    if (_paid.text.isEmpty) _paid.text = '0';
                  case 2:
                    _fullyPaid = true;
                    _paid.text = numInput(totals.total);
                }
              }),
            ),
          if (!_cashSale && !_fullyPaid && state == 1) ...[
            const SizedBox(height: Space.md),
            AmountField(
              controller: _paid,
              label: '${type.paidLabel} amount',
              onChanged: (_) => setState(() {}),
            ),
          ],
          if (paid > 0) ...[
            const SizedBox(height: Space.md),
            PickerField(
              label: received ? 'Received in' : 'Paid from',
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
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.xs,
              runSpacing: Space.xs,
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
          const SizedBox(height: Space.md),
          InfoRow('Balance due',
            inr(due),
            emphasis: true,
            color: due > 0.009 ? AppColors.negative : AppColors.positive,
          ),
        ],
      ),
    );
  }

  Widget _moreDetails(BuildContext context) {
    final filled = [
      if (_refNo.text.isNotEmpty) 'reference',
      if (parseAmount(_charges.text) > 0) 'charges',
      if (_notes.text.isNotEmpty) 'notes',
      if (_terms.text.isNotEmpty) 'terms',
    ];
    return Panel(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          leading: IconBadge(Icons.tune, color: AppColors.violet, size: 34),
          title: const Text('More details'),
          subtitle: Text(
            filled.isEmpty
                ? 'Reference, place of supply, charges, notes, terms'
                : 'Has ${filled.join(', ')}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          childrenPadding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
          children: [
            if (type != TxnType.estimate) ...[
              TextField(
                controller: _refNo,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: switch (type) {
                    TxnType.purchaseBill => 'Supplier bill no.',
                    TxnType.saleReturn || TxnType.purchaseReturn => 'Against invoice or bill no.',
                    TxnType.saleInvoice => 'PO or reference no.',
                    _ => 'Reference no.',
                  },
                ),
              ),
              const SizedBox(height: Space.md),
            ],
            PickerField(
              label: 'Place of supply',
              valueText: stateName(_placeOfSupply).isEmpty ? null : stateName(_placeOfSupply),
              icon: Icons.place_outlined,
              onTap: _pickPlaceOfSupply,
            ),
            const SizedBox(height: Space.md),
            AmountField(
              controller: _charges,
              label: 'Additional charges (shipping, packing; no GST)',
              onChanged: (_) => setState(() {}),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Round off the total'),
              value: _roundOff,
              onChanged: (v) => setState(() => _roundOff = v),
            ),
            TextField(
              controller: _notes,
              minLines: 1,
              maxLines: 3,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Notes (printed on the document)'),
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _terms,
              minLines: 2,
              maxLines: 5,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Terms and conditions'),
            ),
          ],
        ),
      ),
    );
  }
}

// =================================================================== pieces

class _MetaStrip extends StatelessWidget {
  const _MetaStrip({
    required this.type,
    required this.number,
    required this.date,
    required this.dueDate,
    required this.showDue,
    required this.onNumber,
    required this.onDate,
    required this.onDue,
    required this.onClearDue,
  });

  final TxnType type;
  final String number;
  final DateTime date;
  final DateTime? dueDate;
  final bool showDue;
  final VoidCallback onNumber;
  final VoidCallback onDate;
  final VoidCallback onDue;
  final VoidCallback onClearDue;

  @override
  Widget build(BuildContext context) {
    final color = colorFor(type);
    return Wrap(
      spacing: Space.sm,
      runSpacing: Space.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _MetaChip(icon: iconFor(type), label: number, color: color, onTap: onNumber, tooltip: 'Change number'),
        _MetaChip(icon: Icons.event_outlined, label: dateFmt(date), onTap: onDate, tooltip: 'Change date'),
        if (showDue)
          _MetaChip(
            icon: Icons.schedule,
            label: dueDate == null
                ? (type == TxnType.estimate ? 'Add valid till' : 'Add due date')
                : '${type == TxnType.estimate ? 'Valid till' : 'Due'} ${dateFmt(dueDate!)}',
            onTap: onDue,
            onClear: dueDate == null ? null : onClearDue,
            tooltip: type == TxnType.estimate ? 'Valid till' : 'Due date',
          ),
      ],
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.onClear,
    this.tooltip,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final VoidCallback? onClear;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.cs.onSurfaceVariant;
    return Tooltip(
      message: tooltip ?? '',
      child: Material(
        color: context.panel,
        shape: StadiumBorder(side: BorderSide(color: context.line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(Space.md, Space.sm, onClear == null ? Space.md : Space.xs, Space.sm),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: c),
                const SizedBox(width: Space.xs),
                Text(label, style: context.tt.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
                if (onClear != null)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onClear,
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(Icons.close, size: 14, color: context.cs.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PartySection extends StatelessWidget {
  const _PartySection({
    required this.type,
    required this.party,
    required this.cashSale,
    required this.cashName,
    required this.balance,
    required this.recent,
    required this.placeOfSupply,
    required this.interState,
    required this.onPick,
    required this.onRecent,
    required this.onCashSale,
    required this.onPlaceOfSupply,
  });

  final TxnType type;
  final Party? party;
  final bool cashSale;
  final TextEditingController cashName;
  final double? balance;
  final List<Party> recent;
  final String placeOfSupply;
  final bool interState;
  final VoidCallback onPick;
  final ValueChanged<Party> onRecent;
  final ValueChanged<bool>? onCashSale;
  final VoidCallback onPlaceOfSupply;

  @override
  Widget build(BuildContext context) {
    final role = type.partyRole;
    final empty = party == null && !cashSale;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(role.toUpperCase(),
                  style: context.tt.labelSmall
                      ?.copyWith(letterSpacing: 0.8, color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w700)),
              const Spacer(),
              if (onCashSale != null) ...[
                Text('Cash sale', style: context.tt.labelMedium),
                const SizedBox(width: Space.xs),
                Switch(value: cashSale, onChanged: onCashSale),
              ] else if (!empty)
                TextButton(onPressed: onPick, child: const Text('Change')),
            ],
          ),
          const SizedBox(height: Space.sm),
          if (cashSale)
            TextField(
              controller: cashName,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Customer name (optional)',
                hintText: 'Cash sale',
                prefixIcon: Icon(Icons.storefront_outlined),
              ),
            )
          else if (empty) ...[
            Pressable(
              onTap: onPick,
              child: Container(
                padding: const EdgeInsets.all(Space.md),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(color: AppColors.brand.withValues(alpha: 0.35)),
                  color: AppColors.brand.withValues(alpha: 0.06),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.search, color: AppColors.brand),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Text('Search or add a ${role.toLowerCase()}',
                          style: context.tt.bodyLarge
                              ?.copyWith(color: AppColors.brand, fontWeight: FontWeight.w600)),
                    ),
                    const Icon(Icons.person_add_alt_1_outlined, color: AppColors.brand, size: 20),
                  ],
                ),
              ),
            ),
            if (recent.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              Text('Recent', style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
              const SizedBox(height: Space.xs),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final p in recent)
                    ActionChip(
                      avatar: InitialsAvatar(p.name, radius: 11),
                      label: Text(p.name),
                      onPressed: () => onRecent(p),
                    ),
                ],
              ),
            ],
          ] else
            InkWell(
              borderRadius: BorderRadius.circular(Radii.md),
              onTap: onPick,
              child: Row(
                children: [
                  InitialsAvatar(party!.name, radius: 22),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(party!.name,
                            style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        Text(
                          [
                            party!.gstin.isNotEmpty ? 'GSTIN ${party!.gstin}' : 'Unregistered',
                            if (party!.phone.isNotEmpty) party!.phone,
                          ].join(' · '),
                          style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  if (balance != null && balance!.abs() > 0.009) BalanceText(balance!, showLabel: true),
                ],
              ),
            ),
          if (!empty) ...[
            const SizedBox(height: Space.sm),
            const Divider(height: Space.lg),
            InkWell(
              onTap: onPlaceOfSupply,
              child: Row(
                children: [
                  Icon(Icons.place_outlined, size: 18, color: context.cs.onSurfaceVariant),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Text(
                      'Place of supply: ${stateName(placeOfSupply).isEmpty ? 'Not set' : stateName(placeOfSupply)}',
                      style: context.tt.bodySmall,
                    ),
                  ),
                  Badge2(interState ? 'IGST' : 'CGST + SGST',
                      color: interState ? AppColors.accent : AppColors.brand),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ItemsSection extends StatelessWidget {
  const _ItemsSection({
    required this.lines,
    required this.interState,
    required this.recent,
    required this.onAdd,
    required this.onQuickAdd,
    required this.onEdit,
    required this.onRemove,
    required this.onQty,
  });

  final List<LineDraft> lines;
  final bool interState;
  final List<Item> recent;
  final VoidCallback onAdd;
  final ValueChanged<Item> onQuickAdd;
  final ValueChanged<int> onEdit;
  final ValueChanged<int> onRemove;
  final void Function(int index, double qty) onQty;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('ITEMS', style: context.tt.labelSmall
                  ?.copyWith(letterSpacing: 0.8, color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w700)),
              if (lines.isNotEmpty) ...[
                const SizedBox(width: Space.sm),
                Badge2('${lines.length}', color: AppColors.brand),
              ],
              const Spacer(),
              if (lines.isNotEmpty)
                TextButton.icon(onPressed: onAdd, icon: const Icon(Icons.add), label: const Text('Add items')),
            ],
          ),
          const SizedBox(height: Space.sm),
          for (var i = 0; i < lines.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: Dismissible(
                key: ObjectKey(lines[i]),
                direction: DismissDirection.endToStart,
                onDismissed: (_) => onRemove(i),
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: Space.lg),
                  decoration: BoxDecoration(
                    color: AppColors.negative.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(Radii.md),
                  ),
                  child: const Icon(Icons.delete_outline, color: AppColors.negative),
                ),
                child: _LineCard(
                  index: i + 1,
                  line: lines[i],
                  interState: interState,
                  onTap: () => onEdit(i),
                  onQty: (q) => onQty(i, q),
                ),
              ),
            ),
          if (lines.isEmpty)
            Pressable(
              onTap: onAdd,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: Space.xl, horizontal: Space.lg),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(color: context.line),
                ),
                child: Column(
                  children: [
                    IconBadge(Icons.add_shopping_cart, color: AppColors.brand, size: 44),
                    const SizedBox(height: Space.sm),
                    Text('Add items', style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    Text('Search your items, or type a one-off line',
                        style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
          if (recent.isNotEmpty) ...[
            const SizedBox(height: Space.md),
            Text('Quick add', style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
            const SizedBox(height: Space.xs),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final it in recent)
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: Text(it.name),
                    onPressed: () => onQuickAdd(it),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LineCard extends StatelessWidget {
  const _LineCard({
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
    final muted = context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant);
    final disc = line.discountPercent;
    return Material(
      color: context.cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(Radii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.md, Space.md, Space.sm, Space.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text('$index. ${line.name}',
                        style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: Space.sm),
                  Padding(
                    padding: const EdgeInsets.only(right: Space.xs),
                    child: Text(inr(c.total),
                        style: context.tt.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w800, fontFeatures: tabular)),
                  ),
                ],
              ),
              const SizedBox(height: Space.xs),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: Space.xs,
                      runSpacing: Space.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('${inr(line.rate)}${line.priceIncludesTax ? ' incl. tax' : ''} / ${line.unit}',
                            style: muted),
                        Badge2('GST ${rateLabel(line.taxRate)}', color: AppColors.violet),
                        if (disc > 0)
                          Badge2(
                              '${disc.toStringAsFixed(disc == disc.roundToDouble() ? 0 : 2)}% off',
                              color: AppColors.positive),
                      ],
                    ),
                  ),
                  _Stepper(qty: line.qty, onChanged: onQty),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.qty, required this.onChanged});
  final double qty;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.panel,
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: context.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Less',
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            icon: const Icon(Icons.remove),
            onPressed: qty > 1 ? () => onChanged(qty - 1) : null,
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 28),
            child: Text(qtyFmt(qty),
                textAlign: TextAlign.center,
                style: context.tt.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular)),
          ),
          IconButton(
            tooltip: 'More',
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            icon: const Icon(Icons.add),
            onPressed: () => onChanged(qty + 1),
          ),
        ],
      ),
    );
  }
}

class _TotalsPanel extends StatelessWidget {
  const _TotalsPanel({required this.totals, required this.interState, required this.lineCount});
  final DocTotals totals;
  final bool interState;
  final int lineCount;

  @override
  Widget build(BuildContext context) {
    final rates = totals.byRate.entries.where((e) => e.key > 0).toList()..sort((a, b) => a.key.compareTo(b.key));
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('TAX AND TOTAL', style: context.tt.labelSmall
                  ?.copyWith(letterSpacing: 0.8, color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w700)),
              const Spacer(),
              Badge2(interState ? 'IGST' : 'CGST + SGST',
                  color: interState ? AppColors.accent : AppColors.brand),
            ],
          ),
          const SizedBox(height: Space.md),
          InfoRow('Item total', inr(totals.gross)),
          if (totals.discount > 0)
            InfoRow('Discount', '- ${inr(totals.discount)}', color: AppColors.positive),
          InfoRow('Taxable value', inr(totals.taxable)),
          for (final e in rates)
            if (interState)
              InfoRow('IGST @ ${rateLabel(e.key)}', inr(e.value.igst))
            else ...[
              InfoRow('CGST @ ${rateLabel(e.key / 2)}', inr(e.value.cgst)),
              InfoRow('SGST @ ${rateLabel(e.key / 2)}', inr(e.value.sgst)),
            ],
          if (totals.additionalCharges != 0)
            InfoRow('Additional charges', inr(totals.additionalCharges)),
          if (totals.roundOff != 0) InfoRow('Round off', inr(totals.roundOff)),
          const Divider(height: Space.xl),
          Row(
            children: [
              Text('Total', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const Spacer(),
              AnimatedNumber(
                value: totals.total,
                format: inr,
                duration: Motion.medium,
                builder: (context, s) => MoneyText(s, size: 22, weight: FontWeight.w800),
              ),
            ],
          ),
          if (totals.total > 0)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text(
                '$lineCount ${lineCount == 1 ? 'line' : 'lines'} · tax ${inr(totals.cgst + totals.sgst + totals.igst)}',
                textAlign: TextAlign.end,
                style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}

class _TotalBar extends StatelessWidget {
  const _TotalBar({
    required this.total,
    required this.tax,
    required this.due,
    required this.saving,
    required this.onSave,
    required this.onShare,
  });

  final double total;
  final double tax;
  final double? due;
  final bool saving;
  final VoidCallback onSave;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final sub = [
      if (tax > 0) 'incl. tax ${inr(tax)}',
      if (due != null && due! > 0.009 && (total - due!).abs() > 0.009) '${inr(due!)} due',
    ].join(' · ');
    return StickyActionBar(
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Total', style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: AnimatedNumber(
                    value: total,
                    format: inr,
                    duration: Motion.medium,
                    builder: (context, s) => MoneyText(s, size: 22, weight: FontWeight.w800),
                  ),
                ),
                if (sub.isNotEmpty)
                  Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          OutlinedButton.icon(
            onPressed: saving ? null : onShare,
            icon: const Icon(Icons.ios_share, size: 18),
            label: Text(shareVerb == 'Save' ? 'Save & get PDF' : 'Save & share'),
          ),
          const SizedBox(width: Space.sm),
          FilledButton(
            onPressed: saving ? null : onSave,
            child: saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Save'),
          ),
        ],
      ),
    );
  }
}
