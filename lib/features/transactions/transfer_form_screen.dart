import 'package:drift/drift.dart' show Value;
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
import 'doc_form/doc_frame.dart';
import 'txn_form_screen.dart' show formTitle;

/// Move money between cash and bank accounts (deposit, withdrawal,
/// transfer), laid out like the other documents: the two accounts on the
/// top left with a swap button, number and date on the top right, the
/// amount bottom right.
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
  bool _showNotes = false;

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
    _showNotes = _notes.text.isNotEmpty;
    if (mounted) setState(() => _loading = false);
  }

  void _swap() => setState(() {
        final f = _from;
        _from = _to;
        _to = f;
        _turns += 0.5;
      });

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
        Widget accountBox(String label, Account? a, bool isFrom, Key key) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: context.tt.labelLarge?.copyWith(color: context.cs.onSurfaceVariant)),
                const SizedBox(height: Space.xs),
                SmallDropdown<int>(
                  key: key,
                  value: a?.id ?? s.accounts.first.id,
                  items: [for (final x in s.accounts) x.id],
                  labelOf: (id) => s.accountById[id]?.name ?? '',
                  onChanged: (id) => setState(() {
                    if (isFrom) {
                      if (id == _to) _to = _from;
                      _from = id;
                    } else {
                      if (id == _from) _from = _to;
                      _to = id;
                    }
                  }),
                ),
                if (a != null) ...[
                  const SizedBox(height: Space.xs),
                  Text('Balance ${inr(s.accountBalance[a.id] ?? 0)}', style: context.tt.bodySmall),
                ],
              ],
            );
        final swap = Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
          child: AnimatedRotation(
            turns: _turns,
            duration: Motion.medium,
            curve: Motion.curve,
            child: IconButton.filledTonal(
              tooltip: 'Swap accounts',
              onPressed: _swap,
              icon: const Icon(Icons.swap_horiz_rounded),
            ),
          ),
        );
        final accounts = LayoutBuilder(builder: (context, c) {
          final fromBox = accountBox('From account', from, true, const Key('transfer-from'));
          final toBox = accountBox('To account', to, false, const Key('transfer-to'));
          if (c.maxWidth < 520) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              fromBox,
              Center(child: RotatedBox(quarterTurns: 1, child: swap)),
              toBox,
            ]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 240, child: fromBox),
            Padding(padding: const EdgeInsets.only(top: Space.lg), child: swap),
            SizedBox(width: 240, child: toBox),
          ]);
        });

        return DocFrame(
          title: formTitle(TxnType.transfer),
          type: TxnType.transfer,
          onSave: _save,
          trailing: [
            if (widget.editId != null) ...[
              Badge2('Editing $_prefix$_number', color: colorFor(TxnType.transfer)),
              const SizedBox(width: Space.md),
            ],
          ],
          bottomBar: DocActionBar(
            total: amount,
            caption: from == null || to == null ? verb : '$verb · ${from.name} to ${to.name}',
            saving: _saving,
            onSave: _save,
            saveLabel: verb,
          ),
          children: [
            DocTopSection(
              left: accounts,
              right: [
                MetaRow(
                  label: 'Transfer No.',
                  child: DocNumberField(
                    prefix: _prefix,
                    number: _number,
                    onChanged: (p, n) {
                      _prefix = p;
                      _number = n;
                    },
                  ),
                ),
                MetaRow(label: 'Date', child: MetaDate(value: _date, onChanged: (d) => setState(() => _date = d))),
              ],
            ),
            const SizedBox(height: Space.lg),
            DocBottomSection(
              addOns: [
                AddOnSection(
                  label: 'Add description',
                  icon: Icons.notes_rounded,
                  open: _showNotes,
                  onOpen: () => setState(() => _showNotes = true),
                  child: TextField(
                    controller: _notes,
                    decoration: boxDecoration(context, 'Description', hint: 'e.g. Cash deposit at branch'),
                  ),
                ),
              ],
              totals: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(
                    child: Text('Amount', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  SizedBox(
                    width: 180,
                    child: TextField(
                      key: const Key('transfer-amount'),
                      controller: _amount,
                      autofocus: widget.editId == null,
                      textAlign: TextAlign.right,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, fontFeatures: tabular),
                      decoration: metaDecoration(context, hint: '0'),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _save(),
                    ),
                  ),
                ]),
                if (available > 0.009) ...[
                  const SizedBox(height: Space.md),
                  Align(
                    alignment: Alignment.centerRight,
                    child: QuickChip(
                      label: 'All of ${inr(available)}',
                      icon: Icons.select_all_rounded,
                      onTap: () => setState(() => _amount.text = numInput(round2(available))),
                    ),
                  ),
                ],
                if (short) ...[
                  const SizedBox(height: Space.md),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    const Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.warning),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text('$fromName has only ${inr(available)}',
                          style: context.tt.bodyMedium?.copyWith(color: AppColors.warning)),
                    ),
                  ]),
                ],
                const Divider(height: Space.xl),
                TotalLine('Total', inr(amount), strong: true),
              ]),
            ),
          ],
        );
      },
    );
  }
}
