import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../purchases/bill_attachments.dart';
import '../purchases/purchase_logic.dart';
import '../sales/sales_logic.dart';
import 'doc_draft.dart';
import 'doc_form/doc_frame.dart';
import 'doc_form/line_grid.dart';
import 'doc_form/line_item_card.dart';
import 'doc_form/party_field.dart';
import 'line_editor_sheet.dart';
import 'pickers.dart' show showPartyPicker;
import 'txn_form_screen.dart' show formTitle;

part 'expense_form_phone.dart';

/// Expense or Other Income entry, laid out like the other documents:
/// category and party on the top left, number and date on the top right,
/// a grid of what was paid for (particulars, quantity, price, GST, amount),
/// payment type and description bottom left, totals bottom right.
/// Ctrl S saves.
class ExpenseFormScreen extends ConsumerStatefulWidget {
  const ExpenseFormScreen({super.key, required this.type, this.editId});
  final TxnType type;
  final int? editId;

  @override
  ConsumerState<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends ConsumerState<ExpenseFormScreen> {
  bool _loading = true;
  bool _saving = false;
  String _ownState = '';
  String _prefix = '';
  int _number = 1;
  DateTime _date = dateOnly(DateTime.now());
  final _category = TextEditingController();
  final _categoryFocus = FocusNode();
  final _party = TextEditingController();
  final _notes = TextEditingController();
  bool _showNotes = false;
  int? _accountId;
  String _mode = 'Cash';
  int? _partyId;
  bool _interState = false;
  bool _priceIncl = false;
  final List<LineDraft> _lines = [];
  int _formKey = 0;

  // Phone layout (expense_form_phone.dart): one amount unless split into
  // lines, the GST rate of that amount, attached bills and a dirty flag
  // for the discard check.
  final _amount = TextEditingController();
  double _phoneGst = 0;
  bool _phoneItemized = false;
  bool _dirty = false;
  final List<PendingFile> _newFiles = [];
  List<File> _oldFiles = [];
  final Set<File> _dropFiles = {};

  void _touch(VoidCallback fn) => setState(() {
        fn();
        _dirty = true;
      });

  TxnType get type => widget.type;
  bool get isExpense => type == TxnType.expense;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    for (final c in [_category, _party, _notes, _amount]) {
      c.dispose();
    }
    _categoryFocus.dispose();
    super.dispose();
  }

  LineDraft _blank() => LineDraft(name: '', qty: 0, priceIncludesTax: _priceIncl);

  Future<void> _init() async {
    final prefs = await ref.read(prefsProvider.future);
    final repo = ref.read(txnRepoProvider);
    _ownState = (await ref.read(businessProvider.future)).stateCode;
    _accountId = await ref.read(databaseProvider).cashAccountId();
    if (widget.editId != null) {
      final doc = (await repo.load(widget.editId!))!;
      final t = doc.txn;
      _prefix = t.prefix;
      _number = t.number;
      _date = t.date;
      _category.text = t.category;
      _party.text = t.partyName;
      _partyId = t.partyId;
      _notes.text = t.notes;
      _accountId = t.accountId ?? _accountId;
      _mode = t.paymentMode;
      _interState = t.igst > 0 || t.interState;
      if (doc.lines.isNotEmpty) {
        _lines.addAll(doc.lines.map(LineDraft.fromLine));
        _priceIncl = _lines.every((l) => l.priceIncludesTax);
      } else {
        // Older entries keep one amount with an optional GST split: show it
        // as one line so it can be edited the same way.
        final tax = t.cgst + t.sgst + t.igst;
        var rate = 0.0;
        if (tax > 0 && t.taxable > 0) {
          final r = tax / t.taxable * 100;
          rate = gstRates.reduce((a, b) => (a - r).abs() <= (b - r).abs() ? a : b);
        }
        _lines.add(LineDraft(
          name: t.category.isEmpty ? type.shortLabel : t.category,
          qty: 1,
          rate: t.total,
          taxRate: rate,
          priceIncludesTax: true,
        ));
      }
    } else {
      _prefix = prefs.prefixFor(type);
      _number = await repo.nextNumber(type);
      final last = (await repo.byType(type)).firstOrNull;
      if (last != null) {
        _accountId = last.accountId ?? _accountId;
        _mode = last.paymentMode;
      }
    }
    final real = [for (final l in _lines) if (!l.isBlank) l];
    if (real.length > 1) {
      _phoneItemized = true;
    } else if (real.length == 1) {
      final l = real.single;
      _amount.text = numInput(l.calc(_interState).total);
      _phoneGst = l.taxRate;
    }
    if (widget.editId != null && BillAttachments.supported) {
      try {
        _oldFiles = await BillAttachments.list(widget.editId!);
      } catch (_) {}
    }
    if (_lines.isEmpty) _lines.addAll([_blank(), _blank()]);
    _showNotes = _notes.text.isNotEmpty;
    if (mounted) setState(() => _loading = false);
  }

  List<LineDraft> get _realLines => [for (final l in _lines) if (!l.isBlank) l];

  DocTotals get _totals => totalsFor(_realLines, interState: _interState, roundOff: false);

  void _setPriceMode(bool incl) {
    setState(() {
      _priceIncl = incl;
      for (final l in _lines) {
        l.priceIncludesTax = incl;
      }
    });
  }

  Future<void> _usePartyId(int id) async {
    final p = await ref.read(partyRepoProvider).byId(id);
    if (p == null || !mounted) return;
    setState(() {
      _partyId = p.id;
      _party.text = p.name;
      if (p.stateCode.isNotEmpty && _ownState.isNotEmpty) _interState = p.stateCode != _ownState;
    });
  }

  Future<void> _save({bool andNew = false}) async {
    if (_saving) return;
    final category = _category.text.trim();
    if (category.isEmpty) {
      showSnack(context, 'Pick a category');
      _categoryFocus.requestFocus();
      return;
    }
    final lines = _realLines;
    for (final l in lines) {
      if (l.name.trim().isEmpty) l.name = category;
    }
    final totals = _totals;
    if (lines.isEmpty || totals.total <= 0) {
      showSnack(context, 'Enter an amount');
      return;
    }
    setState(() => _saving = true);
    final repo = ref.read(txnRepoProvider);
    final snap = ref.read(snapshotProvider).value;
    final party = _partyId == null ? null : snap?.partyById[_partyId];
    final name = _party.text.trim();
    final c = TxnsCompanion(
      id: widget.editId == null ? const Value.absent() : Value(widget.editId!),
      type: Value(type.name),
      prefix: Value(_prefix),
      number: Value(_number),
      date: Value(_date),
      category: Value(category),
      partyId: Value(party != null && name.isNotEmpty ? party.id : null),
      partyName: Value(name),
      partyGstin: Value(party != null && name.isNotEmpty ? party.gstin : ''),
      interState: Value(_interState && (totals.cgst + totals.sgst + totals.igst) > 0),
      gross: Value(totals.gross),
      discount: Value(totals.discount),
      taxable: Value(totals.taxable),
      cgst: Value(totals.cgst),
      sgst: Value(totals.sgst),
      igst: Value(totals.igst),
      total: Value(totals.total),
      paid: Value(totals.total),
      accountId: Value(_accountId),
      paymentMode: Value(_mode),
      notes: Value(_notes.text.trim()),
    );
    final id = await repo.save(c, [for (final l in lines) l.toCompanion(_interState)]);
    if (BillAttachments.supported && (_newFiles.isNotEmpty || _dropFiles.isNotEmpty)) {
      try {
        for (final f in _dropFiles) {
          await BillAttachments.remove(f);
        }
        for (final f in _newFiles) {
          await BillAttachments.add(id, f.name, f.bytes);
        }
      } catch (_) {
        if (mounted) showSnack(context, 'Saved, but the attached bill could not be stored');
      }
    }
    if (!mounted) return;
    HapticFeedback.lightImpact();
    if (andNew) {
      final next = await repo.nextNumber(type);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _number = next;
        _lines
          ..clear()
          ..addAll([_blank(), _blank()]);
        _formKey++;
        _notes.clear();
        _showNotes = false;
        _party.clear();
        _partyId = null;
        _amount.clear();
        _phoneGst = 0;
        _phoneItemized = false;
        _newFiles.clear();
        _dropFiles.clear();
        _oldFiles = [];
        _dirty = false;
      });
      showSnack(context, '${type.shortLabel} of ${inr(totals.total)} saved. Add the next one.');
      return;
    }
    Navigator.pop(context);
    showSnack(context, '${type.shortLabel} of ${inr(totals.total)} saved');
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    ref.watch(prefsProvider);
    if (_loading || !snap.hasValue) {
      return Scaffold(
          appBar: AppBar(title: Text(formTitle(type))), body: const SkeletonList(count: 5, header: false));
    }
    final s = snap.requireValue;
    final defaults = isExpense ? defaultExpenseCategories : defaultIncomeCategories;
    final all = {
      ...recentCategories(s.txns, type, defaults, limit: 40),
      ...defaults,
    }.toList();
    final names = <String>{
      for (final t in s.txns)
        if (t.type == type.name && t.category.isNotEmpty) t.category,
    }.toList();
    if (isPhone(context)) return _phoneForm(context, s, all);
    final totals = _totals;
    final count = _realLines.length;

    return DocFrame(
      title: formTitle(type),
      type: type,
      onSave: _save,
      trailing: [
        if (widget.editId != null) ...[
          Badge2('Editing $_prefix$_number', color: colorFor(type)),
          const SizedBox(width: Space.md),
        ],
      ],
      bottomBar: DocActionBar(
        total: totals.total,
        caption: _category.text.trim().isEmpty ? 'Pick a category' : _category.text.trim(),
        saving: _saving,
        onSave: _save,
        onSaveNew: widget.editId == null ? () => _save(andNew: true) : null,
      ),
      children: [
        DocTopSection(
          left: _topLeft(context, s, all),
          right: [
            MetaRow(
              label: isExpense ? 'Expense No.' : 'Income No.',
              child: DocNumberField(
                prefix: _prefix,
                number: _number,
                onChanged: (p, n) {
                  _prefix = p;
                  _number = n;
                },
              ),
            ),
            MetaRow(
              label: 'Date',
              child: MetaDate(value: _date, onChanged: (d) => setState(() => _date = dateOnly(d))),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        LinesEditor(
          key: ValueKey('lines-$_formKey'),
          type: type,
          lines: _lines,
          interState: _interState,
          priceIncludesTax: _priceIncl,
          onPriceMode: _setPriceMode,
          onChanged: () => setState(() {}),
          useItems: false,
          nameSuggestions: names,
        ),
        const SizedBox(height: Space.lg),
        DocBottomSection(
          addOns: [
            _paymentBlock(context, s),
            AddOnSection(
              label: 'Add description',
              icon: Icons.notes_rounded,
              open: _showNotes,
              onOpen: () => setState(() => _showNotes = true),
              child: TextField(
                key: const Key('expense-notes'),
                controller: _notes,
                minLines: 2,
                maxLines: 4,
                decoration: boxDecoration(context, 'Description'),
              ),
            ),
          ],
          totals: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TotalLine('Before GST', inr(totals.taxable)),
              if (totals.discount > 0) TotalLine('Discount', '− ${inr(totals.discount)}'),
              if (totals.cgst + totals.sgst + totals.igst > 0) ...[
                if (_interState)
                  TotalLine('IGST', inr(totals.igst))
                else ...[
                  TotalLine('CGST', inr(totals.cgst)),
                  TotalLine('SGST', inr(totals.sgst)),
                ],
              ],
              const SizedBox(height: Space.xs),
              Row(children: [
                Expanded(
                    child: Text('Tax type',
                        style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant))),
                SizedBox(
                  width: 160,
                  child: SmallDropdown<bool>(
                    key: const Key('tax-type'),
                    value: _interState,
                    items: const [false, true],
                    labelOf: (v) => v ? 'IGST' : 'CGST + SGST',
                    onChanged: (v) => setState(() => _interState = v),
                  ),
                ),
              ]),
              const Divider(height: Space.lg),
              TotalLine('Total', inr(totals.total), strong: true),
              TotalLine(isExpense ? 'Paid' : 'Received', inr(totals.total)),
              if (count > 0)
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: Text('$count ${count == 1 ? 'line' : 'lines'}',
                      textAlign: TextAlign.right, style: context.tt.bodySmall),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _topLeft(BuildContext context, BooksSnapshot s, List<String> categories) {
    final recentParties = recentPartyIds(s.txns, TxnSide.purchase, limit: 6);
    final parties = [
      for (final id in recentParties) ?s.partyById[id],
      ...s.parties.where((p) => !recentParties.contains(p.id)),
    ];
    final category = RawAutocomplete<String>(
      textEditingController: _category,
      focusNode: _categoryFocus,
      optionsBuilder: (v) {
        final q = v.text.trim().toLowerCase();
        final hits = q.isEmpty ? categories : categories.where((c) => c.toLowerCase().contains(q)).toList();
        return hits.take(12);
      },
      onSelected: (_) => setState(() {}),
      fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextField(
        key: const Key('expense-category'),
        controller: controller,
        focusNode: focusNode,
        autofocus: widget.editId == null,
        textCapitalization: TextCapitalization.words,
        style: context.tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
        decoration: boxDecoration(
          context,
          isExpense ? 'Expense Category *' : 'Income Category *',
          hint: 'Pick or type a new one',
          suffix: const Icon(Icons.expand_more_rounded),
        ),
        onTap: () => reopenSuggestions(focusNode),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => onSubmit(),
      ),
      optionsViewBuilder: (context, onSelect, options) {
        final list = options.toList();
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 6,
            color: context.panel,
            borderRadius: BorderRadius.circular(Radii.md),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300, maxWidth: 360),
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: Space.xs),
                shrinkWrap: true,
                itemCount: list.length,
                itemBuilder: (context, i) => InkWell(
                  onTap: () => onSelect(list[i]),
                  child: Container(
                    color: AutocompleteHighlightedOption.of(context) == i
                        ? context.cs.primary.withValues(alpha: 0.08)
                        : null,
                    padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm + 2),
                    child: Text(list[i], style: context.tt.bodyMedium),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    final party = PartyField(
      label: isExpense ? 'Paid to (optional)' : 'Received from (optional)',
      controller: _party,
      parties: parties,
      balances: s.partyBalance,
      side: isExpense ? TxnSide.purchase : TxnSide.sale,
      selected: _partyId == null ? null : s.partyById[_partyId],
      onTyped: (v) {
        if (_partyId != null) setState(() => _partyId = null);
      },
      onPicked: (p) => _usePartyId(p.id),
      onAdded: _usePartyId,
    );
    final quick = recentCategories(s.txns, type, isExpense ? defaultExpenseCategories : defaultIncomeCategories,
        limit: 6);
    final gstin = _partyId == null ? '' : (s.partyById[_partyId]?.gstin ?? '');
    return LayoutBuilder(builder: (context, c) {
      final row = c.maxWidth >= 560;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (row)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: (c.maxWidth * 0.48).clamp(240.0, 320.0), child: category),
            const SizedBox(width: Space.md),
            SizedBox(width: (c.maxWidth * 0.48).clamp(240.0, 320.0), child: party),
          ])
        else ...[
          category,
          const SizedBox(height: Space.md),
          party,
        ],
        const SizedBox(height: Space.sm),
        Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
          for (final q in quick)
            ChoiceChip(
              label: Text(q),
              visualDensity: VisualDensity.compact,
              selected: _category.text.trim() == q,
              onSelected: (_) => setState(() => _category.text = q),
            ),
        ]),
        if (gstin.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text('GSTIN $gstin', style: context.tt.bodySmall),
          ),
      ]);
    });
  }

  Widget _paymentBlock(BuildContext context, BooksSnapshot s) {
    final accounts = s.accounts;
    final account = s.accountById[_accountId];
    final muted = context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant);
    Widget row(String label, Widget child) => Padding(
          padding: const EdgeInsets.only(bottom: Space.sm),
          child: Row(children: [
            SizedBox(width: 120, child: Text(label, style: muted)),
            Flexible(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 260), child: child)),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (accounts.isNotEmpty)
        row(
          'Payment type',
          SmallDropdown<int>(
            key: const Key('payment-account'),
            value: account?.id ?? accounts.first.id,
            items: [for (final a in accounts) a.id],
            labelOf: (id) => s.accountById[id]?.name ?? '',
            onChanged: (id) => setState(() {
              _accountId = id;
              final a = s.accountById[id];
              _mode = a?.kind == 'cash' ? 'Cash' : (_mode == 'Cash' ? 'UPI' : _mode);
            }),
          ),
        ),
      row(
        'Mode',
        SmallDropdown<String>(
          key: const Key('payment-mode'),
          value: _mode,
          items: paymentModes,
          labelOf: (m) => m,
          onChanged: (m) => setState(() => _mode = m),
        ),
      ),
    ]);
  }
}
