import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../widgets/common.dart';
import '../../widgets/period.dart';
import '../nav.dart';
import '../parties/party_detail_screen.dart' show LedgerTable;

class CashBankScreen extends ConsumerWidget {
  const CashBankScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cash & Bank'),
        actions: [
          IconButton(
            tooltip: 'Transfer between accounts',
            icon: const Icon(Icons.swap_horiz),
            onPressed: () => openNewTxn(context, TxnType.transfer),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-bank',
        onPressed: () => push(context, const AccountFormScreen()),
        icon: const Icon(Icons.account_balance),
        label: const Text('Add Bank'),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final total = s.accounts.fold<double>(0, (a, acc) => a + (s.accountBalance[acc.id] ?? 0));
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              Card(
                margin: const EdgeInsets.all(16),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Total cash and bank balance', style: Theme.of(context).textTheme.bodyMedium),
                      const SizedBox(height: 4),
                      Text(inr(total),
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700, color: total < 0 ? AppColors.negative : null)),
                    ],
                  ),
                ),
              ),
              for (final a in s.accounts)
                ListTile(
                  leading: TileIcon(a.kind == 'cash' ? Icons.payments_outlined : Icons.account_balance_outlined,
                      color: a.kind == 'cash' ? AppColors.positive : AppColors.brand),
                  title: Text(a.name),
                  subtitle: Text(a.kind == 'cash'
                      ? 'Cash'
                      : [if (a.bankName.isNotEmpty) a.bankName, if (a.accountNumber.isNotEmpty) 'A/c ${_mask(a.accountNumber)}']
                          .join(' · ')),
                  trailing: Text(inr(s.accountBalance[a.id] ?? 0),
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: (s.accountBalance[a.id] ?? 0) < 0 ? AppColors.negative : null)),
                  onTap: () => push(context, AccountStatementScreen(accountId: a.id)),
                ),
            ],
          );
        },
      ),
    );
  }
}

String _mask(String n) => n.length <= 4 ? n : 'XX${n.substring(n.length - 4)}';

class AccountStatementScreen extends ConsumerStatefulWidget {
  const AccountStatementScreen({super.key, required this.accountId});
  final int accountId;

  @override
  ConsumerState<AccountStatementScreen> createState() => _AccountStatementScreenState();
}

class _AccountStatementScreenState extends ConsumerState<AccountStatementScreen> {
  Period _period = Period.of(PeriodPreset.thisMonth);

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final account = snap.value?.accountById[widget.accountId];
    return Scaffold(
      appBar: AppBar(
        title: Text(account?.name ?? 'Account'),
        actions: [
          if (account != null)
            IconButton(
              tooltip: 'Edit account',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => push(context, AccountFormScreen(account: account)),
            ),
        ],
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final a = s.accountById[widget.accountId];
          if (a == null) return const EmptyState(icon: Icons.account_balance, title: 'Account not found');
          final entries = accountStatement(a, s.txns, from: _period.from, to: _period.to);
          final inflow = entries.skip(1).fold<double>(0, (x, e) => x + e.debit);
          final outflow = entries.skip(1).fold<double>(0, (x, e) => x + e.credit);
          return Column(
            children: [
              PeriodBar(period: _period, onChanged: (p) => setState(() => _period = p)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    Expanded(child: _Stat('Money in', inflow, AppColors.positive)),
                    Expanded(child: _Stat('Money out', outflow, AppColors.negative)),
                    Expanded(child: _Stat('Closing', entries.last.balance, null)),
                  ],
                ),
              ),
              Expanded(child: LedgerTable(entries: entries, debitLabel: 'In', creditLabel: 'Out')),
            ],
          );
        },
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.color);
  final String label;
  final double value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(inr(value), style: TextStyle(fontWeight: FontWeight.w700, color: color)),
        ],
      );
}

class AccountFormScreen extends ConsumerStatefulWidget {
  const AccountFormScreen({super.key, this.account});
  final Account? account;

  @override
  ConsumerState<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends ConsumerState<AccountFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.account?.name ?? '');
  late final _bank = TextEditingController(text: widget.account?.bankName ?? '');
  late final _number = TextEditingController(text: widget.account?.accountNumber ?? '');
  late final _ifsc = TextEditingController(text: widget.account?.ifsc ?? '');
  late final _upi = TextEditingController(text: widget.account?.upiId ?? '');
  late final _opening = TextEditingController(
      text: (widget.account?.openingBalance ?? 0) == 0 ? '' : inrPlain(widget.account!.openingBalance).replaceAll(',', ''));

  bool get _isCash => widget.account?.kind == 'cash';

  @override
  void dispose() {
    for (final c in [_name, _bank, _number, _ifsc, _upi, _opening]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final repo = ref.read(accountRepoProvider);
    await repo.save(AccountsCompanion(
      id: widget.account == null ? const Value.absent() : Value(widget.account!.id),
      name: Value(_name.text.trim()),
      kind: Value(_isCash ? 'cash' : 'bank'),
      bankName: Value(_bank.text.trim()),
      accountNumber: Value(_number.text.trim()),
      ifsc: Value(_ifsc.text.trim().toUpperCase()),
      upiId: Value(_upi.text.trim()),
      openingBalance: Value(parseAmount(_opening.text)),
    ));
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final a = widget.account!;
    final snap = ref.read(snapshotProvider).value;
    final used = snap?.txns.any((t) => t.accountId == a.id || t.toAccountId == a.id) ?? false;
    final ok = await confirmDialog(context,
        title: 'Remove ${a.name}?',
        message: used
            ? 'This account has transactions, so it will be hidden from lists. Its history stays in reports.'
            : 'This account will be removed.',
        confirm: 'Remove');
    if (!ok) return;
    await ref.read(accountRepoProvider).deactivate(a.id);
    if (mounted) {
      Navigator.of(context)
        ..pop()
        ..pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.account == null ? 'Add bank account' : 'Edit account'),
        actions: [
          if (widget.account != null && !_isCash)
            IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Account display name *', hintText: 'e.g. HDFC Current'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a name' : null,
            ),
            if (!_isCash) ...[
              const SizedBox(height: 12),
              TextFormField(controller: _bank, decoration: const InputDecoration(labelText: 'Bank name')),
              const SizedBox(height: 12),
              TextFormField(
                  controller: _number,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Account number')),
              const SizedBox(height: 12),
              TextFormField(
                controller: _ifsc,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'IFSC'),
                validator: (v) {
                  final s = (v ?? '').trim().toUpperCase();
                  if (s.isEmpty) return null;
                  return RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$').hasMatch(s) ? null : 'IFSC looks wrong (e.g. HDFC0001234)';
                },
              ),
              const SizedBox(height: 12),
              TextFormField(controller: _upi, decoration: const InputDecoration(labelText: 'UPI ID')),
            ],
            const SizedBox(height: 12),
            AmountField(controller: _opening, label: 'Opening balance'),
            const SizedBox(height: 24),
            FilledButton(onPressed: _save, child: const Text('Save')),
          ],
        ),
      ),
    );
  }
}
