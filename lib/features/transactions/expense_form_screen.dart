import 'dart:convert';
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
import 'doc_guards.dart';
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

  // One amount unless split into lines, the GST rate of that amount, and
  // attached bills.
  final _amount = TextEditingController();
  double _simpleGst = 0;
  bool _itemized = false;
  final List<PendingFile> _newFiles = [];
  List<File> _oldFiles = [];
  final Set<File> _dropFiles = {};

  /// The form as it was opened, to tell whether anything would be lost.
  String _baseline = '';
  bool get _dirty => !_saving && _signature() != _baseline;

  String _signature() => jsonEncode([
        _category.text.trim(), _party.text.trim(), _partyId, _notes.text.trim(),
        _prefix, _number, _date.toIso8601String(), _accountId, _mode, _interState,
        if (_itemized) ...[for (final l in _realLines) l.toJson()] else ...[_amount.text.trim(), _simpleGst],
        _newFiles.length, _dropFiles.length,
      ]);

  /// Whether GST shows: the business is registered, or this entry already
  /// has tax in it.
  bool _gst = true;

  /// Date and tax of the entry being edited, as it was saved.
  DateTime? _savedDate;
  bool _hadTax = false;

  void _touch(VoidCallback fn) => setState(fn);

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
    final business = await ref.read(businessProvider.future);
    _ownState = business.stateCode;
    _gst = business.isGstRegistered;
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
      _hadTax = t.cgst + t.sgst + t.igst > 0;
      if (_hadTax) {
        _gst = true;
        _savedDate = t.date;
      }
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
      _number = await repo.nextNumber(type, prefix: _prefix);
      final last = (await repo.byType(type)).firstOrNull;
      if (last != null) {
        _accountId = last.accountId ?? _accountId;
        _mode = last.paymentMode;
      }
    }
    final real = [for (final l in _lines) if (!l.isBlank) l];
    // One amount can't show a line with its own name, quantity or discount.
    bool plain(LineDraft l) =>
        l.qty == 1 &&
        l.discountPercent == 0 &&
        l.description.isEmpty &&
        l.hsn.isEmpty &&
        [_category.text, type.shortLabel, ''].contains(l.name);
    if (real.length > 1 || (real.length == 1 && !plain(real.single))) {
      _itemized = true;
    } else if (real.length == 1) {
      final l = real.single;
      _amount.text = numInput(l.calc(_interState).total);
      _simpleGst = l.taxRate;
    }
    if (widget.editId != null && BillAttachments.supported) {
      try {
        _oldFiles = await ref.read(billFilesProvider).list(widget.editId!);
      } catch (_) {}
    }
    _showNotes = _notes.text.isNotEmpty;
    _baseline = _signature();
    if (mounted) setState(() => _loading = false);
  }

  List<LineDraft> get _realLines => [for (final l in _lines) if (!l.isBlank) l];

  /// The single line behind the plain amount field.
  LineDraft _simpleLine() {
    final amount = parseAmount(_amount.text);
    return LineDraft(
      name: _category.text.trim(),
      qty: amount > 0 ? 1 : 0,
      rate: amount,
      taxRate: _simpleGst,
      priceIncludesTax: true,
    );
  }

  /// Turns the one amount into lines that can be added to.
  void _splitIntoLines() => setState(() {
        final line = _simpleLine();
        _lines.clear();
        if (line.rate > 0) {
          if (line.name.isEmpty) line.name = isExpense ? 'Expense' : 'Income';
          _lines.add(line);
        }
        _priceIncl = true;
        _itemized = true;
      });

  DocTotals get _totals => totalsFor(_itemized ? _realLines : [_simpleLine()], interState: _interState, roundOff: false);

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
    if (!_itemized) {
      _lines
        ..clear()
        ..add(_simpleLine());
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
    if (totals.cgst + totals.sgst + totals.igst > 0 || _hadTax) {
      final ok = await confirmFiled(context, ref, type, {_date, ?_savedDate},
          doing: 'Saving this', confirm: 'Save anyway');
      if (!ok || !mounted) return;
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
          await ref.read(billFilesProvider).add(id, f.name, f.bytes);
        }
      } catch (_) {
        if (mounted) showSnack(context, 'Saved, but the attached bill could not be stored');
      }
    }
    if (!mounted) return;
    HapticFeedback.lightImpact();
    if (andNew) {
      final next = await repo.nextNumber(type, prefix: _prefix);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _number = next;
        _lines.clear();
        _formKey++;
        _notes.clear();
        _showNotes = false;
        _party.clear();
        _partyId = null;
        _amount.clear();
        _simpleGst = 0;
        _itemized = false;
        _newFiles.clear();
        _dropFiles.clear();
        _oldFiles = [];
        _baseline = _signature();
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
      confirmClose: () => _dirty,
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
        if (!_itemized) _amountPanel(context) else LinesEditor(
          key: ValueKey('lines-$_formKey'),
          type: type,
          lines: _lines,
          interState: _interState,
          priceIncludesTax: _priceIncl,
          onPriceMode: _setPriceMode,
          onChanged: () => setState(() {}),
          useItems: false,
          gst: _gst,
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
              if (_gst) TotalLine('Before GST', inr(totals.taxable)),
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
              if (_gst) Row(children: [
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
              if (_gst || totals.discount > 0) const Divider(height: Space.lg),
              TotalLine('Total', inr(totals.total), strong: true),
              TotalLine(isExpense ? 'Paid' : 'Received', inr(totals.total)),
              if (_itemized && count > 0)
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

  /// Most expenses are one amount; lines are for bills with several things.
  Widget _amountPanel(BuildContext context) => Panel(
        elevated: false,
        child: Wrap(
          spacing: Space.md,
          runSpacing: Space.md,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 240,
              child: TextField(
                key: const Key('expense-amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: amountFormatters,
                style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                decoration: boxDecoration(context, isExpense ? 'Amount paid *' : 'Amount received *')
                    .copyWith(prefixText: '₹ '),
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (_gst)
              SizedBox(
                width: 200,
                child: SmallDropdown<double>(
                  key: const Key('expense-gst'),
                  value: _simpleGst,
                  items: {...gstRates, _simpleGst}.toList(),
                  labelOf: (r) => r == 0 ? 'No GST in this' : 'Includes GST ${numInput(r)}%',
                  onChanged: (r) => setState(() => _simpleGst = r),
                ),
              ),
            TextButton.icon(
              key: const Key('split-lines'),
              onPressed: () {
                _splitIntoLines();
                setState(() => _lines.add(_blank()));
              },
              icon: const Icon(Icons.format_list_bulleted_rounded),
              label: const Text('Split into lines'),
            ),
          ],
        ),
      );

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
          type.accountLabel,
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
