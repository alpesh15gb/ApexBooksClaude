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
import '../../widgets/pickers.dart';
import '../purchases/purchase_logic.dart';
import 'pickers.dart';

/// Quick Expense or Other Income entry (area 2).
///
/// Amount first in large type, category chips (most recent first, add a new
/// one inline), the account it was paid from as tappable cards, and the rest
/// (paid to, GST split, notes, entry number) under "More details".
/// Ctrl S saves on desktop.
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
  String _prefix = '';
  int _number = 1;
  DateTime _date = dateOnly(DateTime.now());
  String _category = '';
  final _amount = TextEditingController();
  final _paidTo = TextEditingController();
  final _notes = TextEditingController();
  final _newCategory = TextEditingController();
  final _amountFocus = FocusNode();
  bool _addingCategory = false;
  int? _accountId;
  String _mode = 'Cash';
  int? _partyId;
  String _partyGstin = '';
  bool _gst = false;
  double _rate = 18;
  bool _interState = false;
  bool _more = false;

  TxnType get type => widget.type;
  bool get isExpense => type == TxnType.expense;
  double get _amountValue => parseAmount(_amount.text);

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
    _init();
  }

  @override
  void dispose() {
    for (final c in [_amount, _paidTo, _notes, _newCategory]) {
      c.dispose();
    }
    _amountFocus.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final prefs = await ref.read(prefsProvider.future);
    final repo = ref.read(txnRepoProvider);
    _accountId = await ref.read(databaseProvider).cashAccountId();
    if (widget.editId != null) {
      final t = (await repo.load(widget.editId!))!.txn;
      _prefix = t.prefix;
      _number = t.number;
      _date = t.date;
      _category = t.category;
      _amount.text = numInput(t.total);
      _paidTo.text = t.partyName;
      _partyId = t.partyId;
      _partyGstin = t.partyGstin;
      _notes.text = t.notes;
      _accountId = t.accountId ?? _accountId;
      _mode = t.paymentMode;
      final tax = t.cgst + t.sgst + t.igst;
      if (tax > 0 && t.taxable > 0) {
        _gst = true;
        _interState = t.igst > 0;
        final r = tax / t.taxable * 100;
        _rate = gstRates.reduce((a, b) => (a - r).abs() <= (b - r).abs() ? a : b);
      }
      _more = _paidTo.text.isNotEmpty || _notes.text.isNotEmpty || _gst;
    } else {
      _prefix = prefs.prefixFor(type);
      _number = await repo.nextNumber(type);
      // Start from the account and mode used last time.
      final last = (await repo.byType(type)).firstOrNull;
      if (last != null) {
        _accountId = last.accountId ?? _accountId;
        _mode = last.paymentMode;
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickParty(BooksSnapshot s) async {
    final pick = await showPartyPicker(context, type: TxnType.purchaseBill);
    if (pick == null || pick.partyId == null) return;
    final p = s.partyById[pick.partyId];
    if (p == null) return;
    setState(() {
      _partyId = p.id;
      _paidTo.text = p.name;
      _partyGstin = p.gstin;
      if (p.stateCode.isNotEmpty) {
        final own = ref.read(businessProvider).value?.stateCode ?? '';
        _interState = own.isNotEmpty && own != p.stateCode;
      }
    });
  }

  Future<void> _pickCategoryFromAll(List<String> options) async {
    final picked = await showSearchPicker<String>(
      context,
      title: 'Category',
      options: options,
      labelOf: (c) => c,
      selected: _category,
    );
    if (picked != null) setState(() => _category = picked);
  }

  void _addCategory() {
    final v = _newCategory.text.trim();
    if (v.isEmpty) return;
    setState(() {
      _category = v;
      _addingCategory = false;
      _newCategory.clear();
    });
  }

  Future<void> _save({bool andNew = false}) async {
    if (_saving) return;
    final amount = _amountValue;
    if (amount <= 0) {
      showSnack(context, 'Enter an amount');
      _amountFocus.requestFocus();
      return;
    }
    if (_category.isEmpty) {
      showSnack(context, 'Pick a category');
      return;
    }
    setState(() => _saving = true);
    final split = _gst ? expenseTaxSplit(amount, _rate, interState: _interState) : expenseTaxSplit(amount, 0);
    final repo = ref.read(txnRepoProvider);
    final c = TxnsCompanion(
      id: widget.editId == null ? const Value.absent() : Value(widget.editId!),
      type: Value(type.name),
      prefix: Value(_prefix),
      number: Value(_number),
      date: Value(_date),
      category: Value(_category),
      partyId: Value(_partyId != null && _paidTo.text.trim().isNotEmpty ? _partyId : null),
      partyName: Value(_paidTo.text.trim()),
      partyGstin: Value(_partyId != null ? _partyGstin : ''),
      interState: Value(_gst && _interState),
      gross: Value(round2(amount)),
      taxable: Value(split.taxable),
      cgst: Value(split.cgst),
      sgst: Value(split.sgst),
      igst: Value(split.igst),
      total: Value(round2(amount)),
      paid: Value(round2(amount)),
      accountId: Value(_accountId),
      paymentMode: Value(_mode),
      notes: Value(_notes.text.trim()),
    );
    await repo.save(c, const []);
    if (!mounted) return;
    HapticFeedback.lightImpact();
    if (andNew) {
      final next = await repo.nextNumber(type);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _number = next;
        _amount.clear();
        _notes.clear();
        _paidTo.clear();
        _partyId = null;
        _partyGstin = '';
      });
      showSnack(context, '${type.shortLabel} of ${inr(amount)} saved. Add the next one.');
      _amountFocus.requestFocus();
      return;
    }
    Navigator.pop(context);
    showSnack(context, '${type.shortLabel} of ${inr(amount)} saved');
  }

  @override
  Widget build(BuildContext context) {
    final title = '${widget.editId == null ? 'New' : 'Edit'} ${type.shortLabel.toLowerCase()}';
    final snap = ref.watch(snapshotProvider);
    ref.watch(prefsProvider); // keeps settings loaded while _init reads them
    if (_loading || !snap.hasValue) {
      return Scaffold(appBar: AppBar(title: Text(title)), body: const SkeletonList(count: 5, header: false));
    }
    final s = snap.requireValue;
    final defaults = isExpense ? defaultExpenseCategories : defaultIncomeCategories;
    final quick = recentCategories(s.txns, type, defaults, limit: 10);
    if (_category.isNotEmpty && !quick.contains(_category)) quick.insert(0, _category);
    final all = {
      ...defaults,
      for (final t in s.txns)
        if (t.type == type.name && t.category.isNotEmpty) t.category,
    }.toList()
      ..sort();
    final accent = isExpense ? AppColors.negative : AppColors.positive;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(title),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: Space.md),
                child: Center(
                  child: Badge2('$_prefix$_number', color: context.cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          bottomNavigationBar: StickyActionBar(
            child: Row(children: [
              Expanded(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_category.isEmpty ? 'Pick a category' : _category,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelMedium),
                  MoneyText(inr(_amountValue), size: 20),
                ]),
              ),
              if (widget.editId == null) ...[
                OutlinedButton(
                  onPressed: _saving ? null : () => _save(andNew: true),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  child: const Text('Save & new'),
                ),
                const SizedBox(width: Space.sm),
              ],
              GradientButton(
                label: 'Save',
                icon: Icons.check_rounded,
                height: 48,
                onPressed: _saving ? null : _save,
              ),
            ]),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.xxxl),
            children: [
              _amountCard(context, accent),
              const SizedBox(height: Space.lg),
              _section(context, 'Category', Icons.category_rounded, [
                Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
                  for (final c in quick)
                    ChoiceChip(
                      label: Text(c),
                      selected: _category == c,
                      onSelected: (_) => setState(() => _category = c),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('New'),
                    onPressed: () => setState(() => _addingCategory = true),
                  ),
                  if (all.length > quick.length)
                    ActionChip(
                      avatar: const Icon(Icons.search_rounded, size: 18),
                      label: const Text('All'),
                      onPressed: () => _pickCategoryFromAll(all),
                    ),
                ]),
                AnimatedSize(
                  duration: Motion.fast,
                  child: !_addingCategory
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: Space.md),
                          child: Row(children: [
                            Expanded(
                              child: TextField(
                                controller: _newCategory,
                                autofocus: true,
                                textCapitalization: TextCapitalization.words,
                                decoration: const InputDecoration(hintText: 'New category, e.g. Packaging'),
                                onSubmitted: (_) => _addCategory(),
                              ),
                            ),
                            const SizedBox(width: Space.sm),
                            FilledButton(onPressed: _addCategory, child: const Text('Add')),
                          ]),
                        ),
                ),
              ]),
              const SizedBox(height: Space.lg),
              _section(context, isExpense ? 'Paid from' : 'Received in', Icons.account_balance_wallet_rounded, [
                SizedBox(
                  height: 76,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: s.accounts.length,
                    separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
                    itemBuilder: (_, i) {
                      final a = s.accounts[i];
                      final sel = a.id == _accountId;
                      return _AccountChip(
                        account: a,
                        balance: s.accountBalance[a.id] ?? 0,
                        selected: sel,
                        onTap: () => setState(() {
                          _accountId = a.id;
                          _mode = a.kind == 'cash' ? 'Cash' : (_mode == 'Cash' ? 'UPI' : _mode);
                        }),
                      );
                    },
                  ),
                ),
                const SizedBox(height: Space.md),
                FilterChipBar<String>(
                  options: [for (final m in paymentModes) FilterOption(m, m)],
                  selected: _mode,
                  onSelected: (m) => setState(() => _mode = m),
                ),
              ]),
              const SizedBox(height: Space.lg),
              Panel(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  InkWell(
                    onTap: () => setState(() => _more = !_more),
                    child: Padding(
                      padding: const EdgeInsets.all(Space.lg),
                      child: Row(children: [
                        IconBadge(Icons.tune_rounded, color: context.cs.onSurfaceVariant, size: 32),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('More details', style: context.tt.titleSmall),
                            Text(
                              isExpense ? 'Paid to, GST, notes' : 'Received from, GST, notes',
                              style: context.tt.bodySmall,
                            ),
                          ]),
                        ),
                        AnimatedRotation(
                          turns: _more ? 0.5 : 0,
                          duration: Motion.fast,
                          child: const Icon(Icons.expand_more_rounded),
                        ),
                      ]),
                    ),
                  ),
                  AnimatedSize(
                    duration: Motion.medium,
                    curve: Motion.curve,
                    alignment: Alignment.topCenter,
                    child: _more ? _moreDetails(context, s) : const SizedBox(width: double.infinity),
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _amountCard(BuildContext context, Color accent) {
    final today = dateOnly(DateTime.now());
    final yesterday = today.subtract(const Duration(days: 1));
    final custom = _date != today && _date != yesterday;
    return Panel(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.lg),
      child: Column(children: [
        Text(isExpense ? 'How much did you spend?' : 'How much did you receive?',
            style: context.tt.labelLarge?.copyWith(color: context.cs.onSurfaceVariant)),
        const SizedBox(height: Space.sm),
        // The rupee sign sits right next to the number, which stays centred.
        Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
          Text('₹',
              style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: _amountValue > 0 ? accent : context.cs.onSurfaceVariant)),
          const SizedBox(width: Space.xs),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40, maxWidth: 360),
            child: IntrinsicWidth(
              child: TextField(
                key: const Key('expense-amount'),
                controller: _amount,
                focusNode: _amountFocus,
                autofocus: widget.editId == null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 44,
                  fontWeight: FontWeight.w800,
                  fontFeatures: tabular,
                  letterSpacing: -1.2,
                  color: _amountValue > 0 ? accent : context.cs.onSurface,
                ),
                decoration: InputDecoration(
                  hintText: '0',
                  hintStyle: TextStyle(
                    fontSize: 44,
                    fontWeight: FontWeight.w800,
                    color: context.cs.onSurfaceVariant.withValues(alpha: 0.35),
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: Space.sm),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                ),
                onSubmitted: (_) => _save(),
              ),
            ),
          ),
        ]),
        const SizedBox(height: Space.xs),
        Wrap(alignment: WrapAlignment.center, spacing: Space.sm, runSpacing: Space.sm, children: [
          for (final add in const [100, 500, 1000, 5000])
            ActionChip(
              label: Text('+${inrRound(add)}'),
              onPressed: () {
                _amount.text = numInput(_amountValue + add);
                _amount.selection = TextSelection.collapsed(offset: _amount.text.length);
              },
            ),
        ]),
        const SizedBox(height: Space.md),
        Divider(color: context.line, height: 1),
        const SizedBox(height: Space.md),
        Wrap(alignment: WrapAlignment.center, spacing: Space.sm, runSpacing: Space.sm, children: [
          ChoiceChip(
            label: const Text('Today'),
            selected: _date == today,
            onSelected: (_) => setState(() => _date = today),
          ),
          ChoiceChip(
            label: const Text('Yesterday'),
            selected: _date == yesterday,
            onSelected: (_) => setState(() => _date = yesterday),
          ),
          ChoiceChip(
            avatar: const Icon(Icons.calendar_today_rounded, size: 16),
            label: Text(custom ? dateFmt(_date) : 'Pick date'),
            selected: custom,
            onSelected: (_) async {
              final d = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2015),
                lastDate: DateTime(2100),
              );
              if (d != null) setState(() => _date = dateOnly(d));
            },
          ),
        ]),
      ]),
    );
  }

  Widget _section(BuildContext context, String title, IconData icon, List<Widget> children) => Panel(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 18, color: context.cs.onSurfaceVariant),
            const SizedBox(width: Space.sm),
            Text(title, style: context.tt.titleSmall),
          ]),
          const SizedBox(height: Space.md),
          ...children,
        ]),
      );

  Widget _moreDetails(BuildContext context, BooksSnapshot s) {
    final split = expenseTaxSplit(_amountValue, _gst ? _rate : 0, interState: _interState);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: _paidTo,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) {
            if (_partyId != null) {
              setState(() {
                _partyId = null;
                _partyGstin = '';
              });
            }
          },
          decoration: InputDecoration(
            labelText: isExpense ? 'Paid to (optional)' : 'Received from (optional)',
            helperText: _partyId != null && _partyGstin.isNotEmpty ? 'GSTIN $_partyGstin' : null,
            suffixIcon: IconButton(
              tooltip: 'Pick a party',
              icon: const Icon(Icons.contacts_outlined),
              onPressed: () => _pickParty(s),
            ),
          ),
        ),
        const SizedBox(height: Space.md),
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _gst,
            onChanged: (v) => setState(() => _gst = v),
            title: const Text('Amount includes GST'),
            subtitle: Text(_gst ? 'The GST part is shown separately' : 'Turn on for bills with GST'),
          ),
        ),
        AnimatedSize(
          duration: Motion.fast,
          child: !_gst
              ? const SizedBox(width: double.infinity)
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
                    for (final r in gstRates.where((r) => r > 0))
                      ChoiceChip(
                        label: Text(rateLabel(r)),
                        selected: _rate == r,
                        onSelected: (_) => setState(() => _rate = r),
                      ),
                  ]),
                  const SizedBox(height: Space.sm),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: false, label: Text('CGST + SGST')),
                      ButtonSegment(value: true, label: Text('IGST')),
                    ],
                    selected: {_interState},
                    onSelectionChanged: (v) => setState(() => _interState = v.first),
                  ),
                  const SizedBox(height: Space.sm),
                  InfoRow('Before GST', inr(split.taxable)),
                  if (_interState)
                    InfoRow('IGST ${rateLabel(_rate)}', inr(split.igst))
                  else ...[
                    InfoRow('CGST ${rateLabel(_rate / 2)}', inr(split.cgst)),
                    InfoRow('SGST ${rateLabel(_rate / 2)}', inr(split.sgst)),
                  ],
                ]),
        ),
        const SizedBox(height: Space.md),
        TextField(
          controller: _notes,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Notes'),
        ),
      ]),
    );
  }
}

class _AccountChip extends StatelessWidget {
  const _AccountChip({required this.account, required this.balance, required this.selected, required this.onTap});
  final Account account;
  final double balance;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cash = account.kind == 'cash';
    final c = cash ? AppColors.positive : AppColors.sky;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: Motion.fast,
        width: 168,
        padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
        decoration: BoxDecoration(
          gradient: selected ? AppGradients.tint(c) : null,
          color: selected ? null : context.panel,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(color: selected ? Colors.transparent : context.line),
          boxShadow: selected ? Elevations.glow(c) : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: Row(children: [
              Icon(cash ? Icons.payments_rounded : Icons.account_balance_rounded,
                  color: selected ? Colors.white : c, size: 22),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(account.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.labelLarge?.copyWith(color: selected ? Colors.white : null)),
                  Text(inr(balance),
                      maxLines: 1,
                      style: context.tt.bodySmall?.copyWith(
                          fontFeatures: tabular,
                          color: selected ? Colors.white.withValues(alpha: 0.85) : null)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
