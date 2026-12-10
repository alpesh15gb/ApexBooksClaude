import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import 'pickers.dart';

/// Expense or Other Income entry.
class ExpenseFormScreen extends ConsumerStatefulWidget {
  const ExpenseFormScreen({super.key, required this.type, this.editId});
  final TxnType type;
  final int? editId;

  @override
  ConsumerState<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends ConsumerState<ExpenseFormScreen> {
  bool _loading = true;
  String _prefix = '';
  int _number = 1;
  DateTime _date = DateTime.now();
  String _category = '';
  final _amount = TextEditingController();
  final _paidTo = TextEditingController();
  final _notes = TextEditingController();
  int? _accountId;
  String _mode = 'Cash';

  TxnType get type => widget.type;
  bool get isExpense => type == TxnType.expense;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _amount.dispose();
    _paidTo.dispose();
    _notes.dispose();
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
      _notes.text = t.notes;
      _accountId = t.accountId ?? _accountId;
      _mode = t.paymentMode;
    } else {
      _prefix = prefs.prefixFor(type);
      _number = await repo.nextNumber(type);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickCategory(List<String> existing) async {
    final defaults = isExpense ? defaultExpenseCategories : defaultIncomeCategories;
    final options = {...defaults, ...existing}.toList()..sort();
    final controller = TextEditingController();
    final picked = await showSearchPicker<String>(
      context,
      title: 'Category',
      options: options,
      labelOf: (c) => c,
      selected: _category,
      header: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                decoration: const InputDecoration(hintText: 'New category'),
              ),
            ),
            const SizedBox(width: 8),
            Builder(
              builder: (ctx) => FilledButton(
                onPressed: () {
                  final v = controller.text.trim();
                  if (v.isNotEmpty) Navigator.pop(ctx, v);
                },
                child: const Text('Add'),
              ),
            ),
          ],
        ),
      ),
    );
    if (picked != null) setState(() => _category = picked);
  }

  Future<void> _save() async {
    final amount = parseAmount(_amount.text);
    if (amount <= 0) {
      showSnack(context, 'Enter an amount');
      return;
    }
    if (_category.isEmpty) {
      showSnack(context, 'Pick a category');
      return;
    }
    final c = TxnsCompanion(
      id: widget.editId == null ? const Value.absent() : Value(widget.editId!),
      type: Value(type.name),
      prefix: Value(_prefix),
      number: Value(_number),
      date: Value(_date),
      category: Value(_category),
      partyName: Value(_paidTo.text.trim()),
      total: Value(round2(amount)),
      paid: Value(round2(amount)),
      taxable: Value(round2(amount)),
      accountId: Value(_accountId),
      paymentMode: Value(_mode),
      notes: Value(_notes.text.trim()),
    );
    await ref.read(txnRepoProvider).save(c, const []);
    if (!mounted) return;
    Navigator.pop(context);
    showSnack(context, '${type.label} of ${inr(amount)} saved');
  }

  @override
  Widget build(BuildContext context) {
    final title = '${widget.editId == null ? 'New' : 'Edit'} ${type.label}';
    if (_loading) return Scaffold(appBar: AppBar(title: Text(title)), body: const Center(child: CircularProgressIndicator()));
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      builder: (s) {
        final existing = {for (final t in s.txns) if (t.type == type.name && t.category.isNotEmpty) t.category}.toList();
        final account = s.accountById[_accountId];
        return Scaffold(
          appBar: AppBar(title: Text(title)),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(onPressed: _save, child: const Text('Save')),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Entry no.'),
                      child: Text('$_prefix$_number'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: DateField(label: 'Date', value: _date, onChanged: (d) => setState(() => _date = d ?? _date))),
                ],
              ),
              const SizedBox(height: 12),
              PickerField(
                label: 'Category *',
                valueText: _category,
                icon: Icons.category_outlined,
                onTap: () => _pickCategory(existing),
              ),
              const SizedBox(height: 12),
              AmountField(controller: _amount, label: 'Amount *', autofocus: widget.editId == null),
              const SizedBox(height: 12),
              TextField(
                controller: _paidTo,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: isExpense ? 'Paid to (optional)' : 'Received from (optional)'),
              ),
              const SizedBox(height: 12),
              PickerField(
                label: isExpense ? 'Paid from' : 'Received in',
                valueText: account?.name,
                icon: account?.kind == 'bank' ? Icons.account_balance_outlined : Icons.payments_outlined,
                onTap: () async {
                  final a = await showAccountPicker(context, s.accounts, selectedId: _accountId);
                  if (a != null) {
                    setState(() {
                      _accountId = a.id;
                      _mode = a.kind == 'cash' ? 'Cash' : (_mode == 'Cash' ? 'UPI' : _mode);
                    });
                  }
                },
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  for (final m in paymentModes)
                    ChoiceChip(label: Text(m), selected: _mode == m, onSelected: (_) => setState(() => _mode = m)),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
            ],
          ),
        );
      },
    );
  }
}
