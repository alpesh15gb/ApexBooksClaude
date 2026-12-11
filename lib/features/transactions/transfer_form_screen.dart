import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../cashbank/cash_bank_screen.dart' show AccountFormScreen;
import '../nav.dart';
import '../parties/money_kit.dart';

/// Move money between cash and bank accounts (deposit, withdrawal,
/// transfer): pick the two account cards, swap them, enter the amount.
class TransferFormScreen extends ConsumerStatefulWidget {
  const TransferFormScreen({super.key, this.editId, this.fromId, this.toId});
  final int? editId;

  /// Optional preset accounts, e.g. "deposit cash" from the cash & bank screen.
  final int? fromId;
  final int? toId;

  @override
  ConsumerState<TransferFormScreen> createState() => _TransferFormScreenState();
}

class _TransferFormScreenState extends ConsumerState<TransferFormScreen> {
  bool _loading = true;
  bool _saving = false;
  int? _from;
  int? _to;
  int _number = 1;
  String _prefix = '';
  DateTime _date = DateTime.now();
  double _originalAmount = 0;
  int? _originalFrom;
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  double _turns = 0;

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
      _originalFrom = t.accountId;
      _originalAmount = t.total;
      _number = t.number;
      _prefix = t.prefix;
      _date = t.date;
      _amount.text = numInput(t.total);
      _notes.text = t.notes;
    } else {
      _prefix = prefs.prefixFor(TxnType.transfer);
      _number = await repo.nextNumber(TxnType.transfer);
      final s = await ref.read(snapshotProvider.future);
      _from = widget.fromId ?? await ref.read(databaseProvider).cashAccountId();
      _to = widget.toId ?? s.accounts.where((a) => a.id != _from).firstOrNull?.id;
    }
    if (mounted) setState(() => _loading = false);
  }

  void _swap() => setState(() {
        final f = _from;
        _from = _to;
        _to = f;
        _turns += 0.5;
      });

  Future<void> _pick(List<Account> accounts, bool from) async {
    final a = await showModalBottomSheet<Account>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
          children: [
            Text(from ? 'Move money from' : 'Move money to', style: ctx.tt.titleMedium),
            const SizedBox(height: Space.md),
            for (final a in accounts)
              ListRow(
                title: a.name,
                subtitle: accountCaption(a),
                leading: IconBadge(accountIcon(a), color: a.kind == 'cash' ? AppColors.positive : AppColors.brand),
                trailing: (from ? a.id == _from : a.id == _to)
                    ? Icon(Icons.check_circle_rounded, color: ctx.cs.primary)
                    : null,
                onTap: () => Navigator.pop(ctx, a),
              ),
          ],
        ),
      ),
    );
    if (a == null) return;
    setState(() {
      if (from) {
        if (a.id == _to) _to = _from;
        _from = a.id;
      } else {
        if (a.id == _from) _from = _to;
        _to = a.id;
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final amount = parseAmount(_amount.text);
    if (_from == null || _to == null || _from == _to) {
      showSnack(context, 'Pick two different accounts');
      return;
    }
    if (amount <= 0) {
      showSnack(context, 'Enter an amount');
      return;
    }
    setState(() => _saving = true);
    try {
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
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    Navigator.pop(context);
    showSnack(context, 'Moved ${inr(amount)}');
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.editId == null ? 'Move money' : 'Edit transfer';
    if (_loading) {
      return Scaffold(appBar: AppBar(title: Text(title)), body: const SkeletonList(header: false, count: 4));
    }
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      loading: const Scaffold(body: SkeletonList()),
      builder: (s) {
        if (s.accounts.length < 2) {
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: EmptyIllustration(
              icon: Icons.account_balance_rounded,
              title: 'Add a bank account first',
              message: 'Transfers move money between cash and your bank accounts.',
              action: GradientButton(
                label: 'Add bank account',
                icon: Icons.add_rounded,
                onPressed: () => push(context, const AccountFormScreen()),
              ),
            ),
          );
        }
        final from = s.accountById[_from];
        final to = s.accountById[_to];
        final amount = parseAmount(_amount.text);
        // Balance available in the source account, ignoring this transfer if editing.
        final available = from == null
            ? 0.0
            : (s.accountBalance[from.id] ?? 0) + (from.id == _originalFrom ? _originalAmount : 0);
        final short = from != null && amount > available + 0.009;
        final fromName = from?.name ?? '';
        final verb = from?.kind == 'cash' && to?.kind != 'cash'
            ? 'Deposit'
            : from?.kind != 'cash' && to?.kind == 'cash'
                ? 'Withdraw'
                : 'Transfer';
        int idx(Account? a) => a == null ? 0 : s.accounts.indexOf(a);
        Widget slot(Account? a, bool isFrom) => a == null
            ? Panel(
                onTap: () => _pick(s.accounts, isFrom),
                child: Row(children: [
                  const Icon(Icons.add_card_rounded),
                  const SizedBox(width: Space.md),
                  Text(isFrom ? 'Choose where from' : 'Choose where to'),
                ]),
              )
            : AccountCard(
                account: a,
                index: idx(a),
                balance: s.accountBalance[a.id] ?? 0,
                onTap: () => _pick(s.accounts, isFrom),
              );

        final content = ListView(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.xxxl),
          children: [
            FadeSlideIn(
              child: Text('From', style: context.tt.labelLarge?.copyWith(color: context.cs.onSurfaceVariant)),
            ),
            const SizedBox(height: Space.sm),
            FadeSlideIn(child: slot(from, true)),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.sm),
                child: AnimatedRotation(
                  turns: _turns,
                  duration: Motion.medium,
                  curve: Motion.curve,
                  child: IconButton.filledTonal(
                    tooltip: 'Swap accounts',
                    onPressed: _swap,
                    icon: const Icon(Icons.swap_vert_rounded),
                  ),
                ),
              ),
            ),
            FadeSlideIn(
              index: 1,
              child: Text('To', style: context.tt.labelLarge?.copyWith(color: context.cs.onSurfaceVariant)),
            ),
            const SizedBox(height: Space.sm),
            FadeSlideIn(index: 1, child: slot(to, false)),
            const SizedBox(height: Space.lg),
            FadeSlideIn(
              index: 2,
              child: Panel(
                padding: const EdgeInsets.fromLTRB(Space.lg, Space.xl, Space.lg, Space.lg),
                child: Column(children: [
                  AmountEntry(
                    controller: _amount,
                    autofocus: widget.editId == null,
                    label: 'Amount',
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _save(),
                  ),
                  const SizedBox(height: Space.md),
                  if (available > 0.009)
                    QuickChip(
                      label: 'All of ${inr(available)}',
                      icon: Icons.select_all_rounded,
                      onTap: () => setState(() => _amount.text = numInput(round2(available))),
                    ),
                  if (short) ...[
                    const SizedBox(height: Space.md),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.warning),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text('$fromName has only ${inr(available)}',
                            style: context.tt.bodyMedium?.copyWith(color: AppColors.warning)),
                      ),
                    ]),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: Space.lg),
            FadeSlideIn(
              index: 3,
              child: Panel(
                child: Column(children: [
                  DateField(label: 'Date', value: _date, onChanged: (d) => setState(() => _date = d ?? _date)),
                  const SizedBox(height: Space.md),
                  TextField(
                    controller: _notes,
                    decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'e.g. Cash deposit at branch'),
                  ),
                ]),
              ),
            ),
          ],
        );
        final wide = MediaQuery.sizeOf(context).width >= 840;
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
            const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
          },
          child: Scaffold(
            appBar: AppBar(title: Text(title)),
            body: wide
                ? Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: content),
                  )
                : content,
            bottomNavigationBar: StickyActionBar(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: GradientButton(
                    label: amount > 0 ? '$verb ${inr(amount)}' : verb,
                    icon: Icons.swap_horiz_rounded,
                    expand: true,
                    onPressed: _saving || amount <= 0 || from == null || to == null ? null : _save,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
