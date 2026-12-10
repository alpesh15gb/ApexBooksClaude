import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import 'pickers.dart';

/// Payment In (from customers) or Payment Out (to suppliers).
class PaymentFormScreen extends ConsumerStatefulWidget {
  const PaymentFormScreen({super.key, required this.type, this.editId, this.partyId, this.amount, this.note});

  final TxnType type;
  final int? editId;
  final int? partyId;
  final double? amount;
  final String? note;

  @override
  ConsumerState<PaymentFormScreen> createState() => _PaymentFormScreenState();
}

class _PaymentFormScreenState extends ConsumerState<PaymentFormScreen> {
  bool _loading = true;
  int? _partyId;
  String _prefix = '';
  int _number = 1;
  DateTime _date = DateTime.now();
  final _amount = TextEditingController();
  final _ref = TextEditingController();
  final _notes = TextEditingController();
  int? _accountId;
  String _mode = 'Cash';

  TxnType get type => widget.type;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _amount.dispose();
    _ref.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final prefs = await ref.read(prefsProvider.future);
    final repo = ref.read(txnRepoProvider);
    _accountId = await ref.read(databaseProvider).cashAccountId();
    if (widget.editId != null) {
      final t = (await repo.load(widget.editId!))!.txn;
      _partyId = t.partyId;
      _prefix = t.prefix;
      _number = t.number;
      _date = t.date;
      _amount.text = numInput(t.total);
      _ref.text = t.refNo;
      _notes.text = t.notes;
      _accountId = t.accountId ?? _accountId;
      _mode = t.paymentMode;
    } else {
      _partyId = widget.partyId;
      _prefix = prefs.prefixFor(type);
      _number = await repo.nextNumber(type);
      if (widget.amount != null) _amount.text = numInput(round2(widget.amount!));
      if (widget.note != null) _notes.text = widget.note!;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save(BooksSnapshot s) async {
    final party = _partyId == null ? null : s.partyById[_partyId];
    final amount = parseAmount(_amount.text);
    if (party == null) {
      showSnack(context, 'Select a party');
      return;
    }
    if (amount <= 0) {
      showSnack(context, 'Enter an amount');
      return;
    }
    final c = TxnsCompanion(
      id: widget.editId == null ? const Value.absent() : Value(widget.editId!),
      type: Value(type.name),
      prefix: Value(_prefix),
      number: Value(_number),
      refNo: Value(_ref.text.trim()),
      date: Value(_date),
      partyId: Value(party.id),
      partyName: Value(party.name),
      partyGstin: Value(party.gstin),
      partyPhone: Value(party.phone),
      total: Value(round2(amount)),
      paid: Value(round2(amount)),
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
    final snap = ref.watch(snapshotProvider);
    final title = '${widget.editId == null ? 'New' : 'Edit'} ${type.label}';
    if (_loading) return Scaffold(appBar: AppBar(title: Text(title)), body: const Center(child: CircularProgressIndicator()));
    return AsyncBody(
      value: snap,
      builder: (s) {
        final party = _partyId == null ? null : s.partyById[_partyId];
        final bal = party == null ? 0.0 : (s.partyBalance[party.id] ?? 0);
        final account = s.accountById[_accountId];
        final openDocs = party == null
            ? <Txn>[]
            : s.txns
                .where((t) =>
                    t.partyId == party.id &&
                    t.status == 'active' &&
                    t.type == (type == TxnType.paymentIn ? TxnType.saleInvoice : TxnType.purchaseBill).name &&
                    s.dueOf(t) > 0.009)
                .toList()
                .reversed
                .toList();
        return Scaffold(
          appBar: AppBar(title: Text(title)),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(onPressed: () => _save(s), child: const Text('Save')),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Receipt no.'),
                      child: Text('$_prefix$_number'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: DateField(label: 'Date', value: _date, onChanged: (d) => setState(() => _date = d ?? _date))),
                ],
              ),
              const SizedBox(height: 12),
              PickerField(
                label: type == TxnType.paymentIn ? 'Received from *' : 'Paid to *',
                valueText: party?.name,
                icon: Icons.person_outline,
                onTap: () async {
                  final pick = await showPartyPicker(context, type: type);
                  if (pick?.partyId != null) setState(() => _partyId = pick!.partyId);
                },
              ),
              if (party != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 4),
                  child: Row(
                    children: [
                      const Text('Current balance: '),
                      BalanceText(bal, showLabel: false),
                      Text(bal > 0 ? ' to collect' : bal < 0 ? ' to pay' : ''),
                      const Spacer(),
                      if (bal.abs() > 0.009)
                        TextButton(
                          onPressed: () => setState(() => _amount.text = numInput(bal.abs())),
                          child: const Text('Use full'),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              AmountField(controller: _amount, label: 'Amount *', autofocus: widget.amount == null, onChanged: (_) => setState(() {})),
              const SizedBox(height: 12),
              PickerField(
                label: type == TxnType.paymentIn ? 'Received in' : 'Paid from',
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
                controller: _ref,
                decoration: const InputDecoration(labelText: 'Reference (cheque no., UTR) optional'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              if (openDocs.isNotEmpty) ...[
                const SectionTitle('Open documents (settled oldest first)'),
                Card(
                  child: Column(
                    children: [
                      for (final t in openDocs)
                        ListTile(
                          dense: true,
                          title: Text('${docNumber(t)} · ${dateFmt(t.date)}'),
                          subtitle: Text('Total ${inr(t.total)}'),
                          trailing: Text('Due ${inr(s.dueOf(t))}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
