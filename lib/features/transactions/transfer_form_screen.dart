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

/// Move money between cash and bank accounts (deposit, withdrawal, transfer).
class TransferFormScreen extends ConsumerStatefulWidget {
  const TransferFormScreen({super.key, this.editId});
  final int? editId;

  @override
  ConsumerState<TransferFormScreen> createState() => _TransferFormScreenState();
}

class _TransferFormScreenState extends ConsumerState<TransferFormScreen> {
  bool _loading = true;
  int? _from;
  int? _to;
  int _number = 1;
  String _prefix = '';
  DateTime _date = DateTime.now();
  final _amount = TextEditingController();
  final _notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final repo = ref.read(txnRepoProvider);
    final prefs = await ref.read(prefsProvider.future);
    if (widget.editId != null) {
      final t = (await repo.load(widget.editId!))!.txn;
      _from = t.accountId;
      _to = t.toAccountId;
      _number = t.number;
      _prefix = t.prefix;
      _date = t.date;
      _amount.text = numInput(t.total);
      _notes.text = t.notes;
    } else {
      _prefix = prefs.prefixFor(TxnType.transfer);
      _number = await repo.nextNumber(TxnType.transfer);
      _from = await ref.read(databaseProvider).cashAccountId();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    final amount = parseAmount(_amount.text);
    if (_from == null || _to == null || _from == _to) {
      showSnack(context, 'Pick two different accounts');
      return;
    }
    if (amount <= 0) {
      showSnack(context, 'Enter an amount');
      return;
    }
    await ref.read(txnRepoProvider).save(
          TxnsCompanion(
            id: widget.editId == null ? const Value.absent() : Value(widget.editId!),
            type: Value(TxnType.transfer.name),
            prefix: Value(_prefix),
            number: Value(_number),
            date: Value(_date),
            total: Value(round2(amount)),
            accountId: Value(_from),
            toAccountId: Value(_to),
            paymentMode: const Value('Transfer'),
            notes: Value(_notes.text.trim()),
          ),
          const [],
        );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      builder: (s) => Scaffold(
        appBar: AppBar(title: const Text('Cash / Bank transfer')),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton(onPressed: _save, child: const Text('Save')),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (s.accounts.length < 2)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Add a bank account under Cash & Bank to move money between accounts.'),
              ),
            DateField(label: 'Date', value: _date, onChanged: (d) => setState(() => _date = d ?? _date)),
            const SizedBox(height: 12),
            PickerField(
              label: 'From',
              valueText: s.accountById[_from]?.name,
              onTap: () async {
                final a = await showAccountPicker(context, s.accounts, selectedId: _from);
                if (a != null) setState(() => _from = a.id);
              },
            ),
            const SizedBox(height: 12),
            PickerField(
              label: 'To',
              valueText: s.accountById[_to]?.name,
              onTap: () async {
                final a = await showAccountPicker(context, s.accounts, selectedId: _to);
                if (a != null) setState(() => _to = a.id);
              },
            ),
            const SizedBox(height: 12),
            AmountField(controller: _amount, label: 'Amount'),
            const SizedBox(height: 12),
            TextField(controller: _notes, decoration: const InputDecoration(labelText: 'Notes')),
          ],
        ),
      ),
    );
  }
}
