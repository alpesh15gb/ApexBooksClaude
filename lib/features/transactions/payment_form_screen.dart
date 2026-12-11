import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../parties/money_kit.dart';
import '../parties/party_insights.dart';
import '../sharing/share_actions.dart';
import 'pickers.dart';

/// Payment In (from customers) or Payment Out (to suppliers).
///
/// Big amount entry, mode chips, account cards, and a live preview of how
/// the payment settles open invoices (oldest first, the way the books do
/// it). After saving, a receipt can go out on WhatsApp.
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

/// One line of the settlement preview.
class _DueLine {
  _DueLine(this.label, this.date, this.due, this.txn);
  final String label;
  final DateTime date;
  final double due;
  final Txn? txn;
}

class _PaymentFormScreenState extends ConsumerState<PaymentFormScreen> {
  bool _loading = true;
  bool _saving = false;
  int? _partyId;
  String _prefix = '';
  int _number = 1;
  DateTime _date = DateTime.now();
  final _amount = TextEditingController();
  final _ref = TextEditingController();
  final _notes = TextEditingController();
  final _amountFocus = FocusNode();
  int? _accountId;
  String _mode = 'Cash';
  double _originalAmount = 0;
  int? _originalPartyId;

  /// The saved amount of this payment that is already in the party balance.
  double get _alreadyCounted => _partyId != null && _partyId == _originalPartyId ? _originalAmount : 0;

  TxnType get type => widget.type;
  bool get _in => type == TxnType.paymentIn;
  bool get _editing => widget.editId != null;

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
    _amountFocus.dispose();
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
      _originalAmount = t.total;
      _originalPartyId = t.partyId;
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
      // Smart default: the mode and account of the last payment of this kind.
      final s = await ref.read(snapshotProvider.future);
      final last = s.txns.where((t) => t.type == type.name && isActive(t)).firstOrNull;
      if (last != null && s.accountById.containsKey(last.accountId)) {
        _accountId = last.accountId;
        _mode = last.paymentMode;
      }
    }
    if (!mounted) return;
    setState(() => _loading = false);
    if (_partyId != null && widget.amount == null && !_editing) _amountFocus.requestFocus();
  }

  double get _value => parseAmount(_amount.text);

  void _setAmount(double v) {
    setState(() => _amount.text = numInput(round2(v)));
  }

  void _pickMode(String m, BooksSnapshot s) {
    setState(() {
      _mode = m;
      final current = s.accountById[_accountId];
      if (m == 'Cash') {
        final cash = s.accounts.where((a) => a.kind == 'cash').firstOrNull;
        if (cash != null) _accountId = cash.id;
      } else if (current == null || current.kind == 'cash') {
        final bank = s.accounts.where((a) => a.kind != 'cash').firstOrNull;
        if (bank != null) _accountId = bank.id;
      }
    });
  }

  void _pickAccount(Account a) {
    setState(() {
      _accountId = a.id;
      if (a.kind == 'cash') {
        _mode = 'Cash';
      } else if (_mode == 'Cash') {
        _mode = 'UPI';
      }
    });
  }

  Future<void> _chooseParty() async {
    final pick = await showPartyPicker(context, type: type);
    if (pick?.partyId != null) {
      setState(() => _partyId = pick!.partyId);
      _amountFocus.requestFocus();
    }
  }

  /// Saves and returns the saved party, or null when something is missing.
  Future<Party?> _persist(BooksSnapshot s) async {
    if (_saving) return null;
    final party = _partyId == null ? null : s.partyById[_partyId];
    final amount = _value;
    if (party == null) {
      showSnack(context, _in ? 'Choose who paid you' : 'Choose who you paid');
      return null;
    }
    if (amount <= 0) {
      showSnack(context, 'Enter an amount');
      _amountFocus.requestFocus();
      return null;
    }
    setState(() => _saving = true);
    try {
      final c = TxnsCompanion(
        id: widget.editId == null ? const Value.absent() : Value(widget.editId!),
        type: Value(type.name),
        prefix: Value(_prefix),
        number: Value(_number),
        refNo: Value(_mode == 'Cash' ? '' : _ref.text.trim()),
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
      return party;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _shareReceipt(Party party, double amount, double balanceAfter) async {
    final business = await ref.read(businessProvider.future);
    if (!mounted) return;
    await shareOnWhatsApp(
      context,
      phone: party.phone,
      message: paymentReceiptMessage(
        business: business.name,
        party: party.name,
        amount: amount,
        received: _in,
        date: _date,
        number: '$_prefix$_number',
        mode: _mode,
        balanceAfter: balanceAfter,
      ),
    );
  }

  Future<void> _save(BooksSnapshot s, {bool share = false}) async {
    final amount = _value;
    final after = _balanceAfter(s);
    final party = await _persist(s);
    if (party == null || !mounted) return;
    if (share) {
      await _shareReceipt(party, amount, after);
      if (mounted) Navigator.pop(context);
      return;
    }
    final again = await showSuccessSheet<bool>(
      context,
      title: '${type.label} saved',
      subtitle: '${inr(amount)} ${_in ? 'received from' : 'paid to'} ${party.name}. ${balanceSentence(after)}.',
      actions: (ctx) => [
        GradientButton(
          label: _in ? 'Send receipt on WhatsApp' : 'Tell them on WhatsApp',
          icon: Icons.chat_rounded,
          expand: true,
          onPressed: () {
            Navigator.pop(ctx, false);
            _shareReceipt(party, amount, after);
          },
        ),
        const SizedBox(height: Space.sm),
        Row(children: [
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Record another'),
            ),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Done'),
            ),
          ),
        ]),
      ],
    );
    if (!mounted) return;
    if (again == true && !_editing) {
      final next = await ref.read(txnRepoProvider).nextNumber(type);
      setState(() {
        _number = next;
        _partyId = null;
        _amount.clear();
        _ref.clear();
        _notes.clear();
      });
      return;
    }
    Navigator.pop(context);
  }

  String _afterText(double after) {
    if (after > 0.009) return 'After this, they still owe you ${inr(after)}';
    if (after < -0.009) return 'After this, you owe them ${inr(-after)}';
    return 'After this, the account is fully settled';
  }

  double _balanceNow(BooksSnapshot s) => _partyId == null ? 0 : (s.partyBalance[_partyId] ?? 0);

  /// Party balance once this payment is saved.
  double _balanceAfter(BooksSnapshot s) =>
      round2(_balanceNow(s) - type.partySign * _alreadyCounted + type.partySign * _value);

  /// Open dues this payment would settle, oldest first.
  List<_DueLine> _openLines(BooksSnapshot s) {
    final party = _partyId == null ? null : s.partyById[_partyId];
    if (party == null) return const [];
    final txns = _editing ? s.txns.where((t) => t.id != widget.editId).toList() : s.txns;
    final dues = _editing ? documentDues(s.allParties, txns) : s.dues;
    final docType = _in ? TxnType.saleInvoice : TxnType.purchaseBill;
    final docs = txns
        .where((t) => t.partyId == party.id && isActive(t) && t.type == docType.name && (dues[t.id] ?? 0) > 0.009)
        .toList()
      ..sort((a, b) {
        final c = a.date.compareTo(b.date);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    final docDue = docs.fold<double>(0, (a, t) => a + (dues[t.id] ?? 0));
    // Balance in this payment's direction before it is applied.
    final before = round2((_balanceNow(s) - type.partySign * _alreadyCounted) * (_in ? 1 : -1));
    final opening = round2(before - docDue);
    return [
      if (opening > 0.009 && (_in ? party.openingBalance > 0 : party.openingBalance < 0))
        _DueLine('Opening balance', party.openingDate, opening, null),
      for (final t in docs) _DueLine(docNumber(t), t.date, dues[t.id] ?? 0, t),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final title = '${_editing ? 'Edit' : 'New'} ${_in ? 'payment in' : 'payment out'}';
    if (_loading) {
      return Scaffold(appBar: AppBar(title: Text(title)), body: const SkeletonList(header: false, count: 5));
    }
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      builder: (s) {
        final lines = _openLines(s);
        final plan = allocateOldestFirst(_value, [for (final l in lines) l.due]);
        final wide = MediaQuery.sizeOf(context).width >= 840;
        final content = ListView(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.xxxl),
          children: [
            FadeSlideIn(child: _partyCard(s)),
            const SizedBox(height: Space.lg),
            FadeSlideIn(index: 1, child: _amountCard(s, lines)),
            const SizedBox(height: Space.lg),
            FadeSlideIn(index: 2, child: _methodCard(s)),
            if (lines.isNotEmpty) ...[
              const SizedBox(height: Space.lg),
              FadeSlideIn(index: 3, child: _settlement(lines, plan)),
            ],
            const SizedBox(height: Space.lg),
            FadeSlideIn(index: 4, child: _moreCard()),
          ],
        );
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => _save(s),
            const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () => _save(s),
          },
          child: Scaffold(
            appBar: AppBar(
              title: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title),
                Text('$_prefix$_number · ${dateFmt(_date)}', style: context.tt.bodySmall),
              ]),
            ),
            body: wide
                ? Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: content),
                  )
                : content,
            bottomNavigationBar: _bottomBar(s),
          ),
        );
      },
    );
  }

  Widget _partyCard(BooksSnapshot s) {
    final party = _partyId == null ? null : s.partyById[_partyId];
    if (party == null) {
      return Panel(
        onTap: _chooseParty,
        child: Row(children: [
          IconBadge(Icons.person_add_alt_1_rounded, color: context.cs.primary, size: 44),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_in ? 'Who paid you?' : 'Who did you pay?', style: context.tt.titleMedium),
              Text(_in ? 'Choose a customer' : 'Choose a supplier', style: context.tt.bodySmall),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: context.cs.onSurfaceVariant),
        ]),
      );
    }
    final bal = s.partyBalance[party.id] ?? 0;
    return Panel(
      onTap: _chooseParty,
      child: Row(children: [
        InitialsAvatar(party.name, radius: 22),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_in ? 'Received from' : 'Paid to', style: context.tt.bodySmall),
            Text(party.name, style: context.tt.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(balanceSentence(bal),
                style: context.tt.bodySmall?.copyWith(color: balanceColor(context, bal), fontWeight: FontWeight.w600)),
          ]),
        ),
        TextButton(onPressed: _chooseParty, child: const Text('Change')),
      ]),
    );
  }

  Widget _amountCard(BooksSnapshot s, List<_DueLine> lines) {
    final full = lines.fold<double>(0, (a, l) => a + l.due);
    final party = _partyId == null ? null : s.partyById[_partyId];
    final after = _balanceAfter(s);
    final color = _in ? AppColors.positive : AppColors.negative;
    return Panel(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.xl, Space.lg, Space.lg),
      child: Column(children: [
        AmountEntry(
          controller: _amount,
          focusNode: _amountFocus,
          color: _value > 0 ? color : null,
          label: _in ? 'Amount received' : 'Amount paid',
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _save(s),
        ),
        const SizedBox(height: Space.md),
        if (full > 0.009 || lines.length > 1)
          Wrap(alignment: WrapAlignment.center, spacing: Space.sm, runSpacing: Space.sm, children: [
            if (full > 0.009)
              QuickChip(
                label: 'Full due ${inr(full)}',
                icon: Icons.done_all_rounded,
                onTap: () => _setAmount(full),
              ),
            if (lines.length > 1)
              QuickChip(
                label: 'Oldest ${inr(lines.first.due)}',
                icon: Icons.history_rounded,
                onTap: () => _setAmount(lines.first.due),
              ),
          ]),
        if (party != null && _value > 0) ...[
          const SizedBox(height: Space.md),
          AnimatedSwitcher(
            duration: Motion.fast,
            child: Text(
              _afterText(after),
              key: ValueKey(after),
              style: context.tt.bodyMedium?.copyWith(color: balanceColor(context, after), fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _methodCard(BooksSnapshot s) {
    final accounts = s.accounts;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_in ? 'Received by' : 'Paid by', style: context.tt.titleMedium),
        const SizedBox(height: Space.md),
        ModeChips(modes: paymentModes, selected: _mode, onSelected: (m) => _pickMode(m, s)),
        const SizedBox(height: Space.lg),
        Text(_in ? 'Into account' : 'From account', style: context.tt.labelLarge),
        const SizedBox(height: Space.sm),
        SizedBox(
          height: 112,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: accounts.length,
            separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
            itemBuilder: (_, i) {
              final a = accounts[i];
              return SizedBox(
                width: 200,
                child: AccountCard(
                  account: a,
                  index: i,
                  balance: s.accountBalance[a.id] ?? 0,
                  compact: true,
                  selected: a.id == _accountId,
                  onTap: () => _pickAccount(a),
                ),
              );
            },
          ),
        ),
        if (_mode != 'Cash') ...[
          const SizedBox(height: Space.lg),
          TextField(
            controller: _ref,
            decoration: InputDecoration(
              labelText: switch (_mode) {
                'Cheque' => 'Cheque number',
                'UPI' => 'UPI reference (optional)',
                'Card' => 'Card last 4 digits (optional)',
                _ => 'UTR or reference (optional)',
              },
              prefixIcon: Icon(modeIcon(_mode)),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _settlement(List<_DueLine> lines, AllocationPlan plan) {
    final dues = [for (final l in lines) l.due];
    return Panel(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('How this settles', style: context.tt.titleMedium)),
          if (plan.cleared > 0)
            Badge2('${plan.cleared} cleared', color: AppColors.positive, icon: Icons.check_rounded),
        ]),
        const SizedBox(height: 2),
        Text('Oldest dues are settled first. Tap a row to pay everything up to it.', style: context.tt.bodySmall),
        const SizedBox(height: Space.sm),
        for (var i = 0; i < lines.length; i++)
          _AllocationRow(
            line: lines[i],
            allocation: plan.rows[i],
            onTap: () => _setAmount(amountToClearThrough(dues, i)),
          ),
        if (plan.advance > 0.009)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Row(children: [
              const Icon(Icons.savings_outlined, size: 18, color: AppColors.accent),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text('${inr(plan.advance)} stays as an advance',
                    style: context.tt.bodyMedium?.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _moreCard() => Panel(
        padding: EdgeInsets.zero,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: _notes.text.isNotEmpty,
            tilePadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
            childrenPadding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
            shape: const RoundedRectangleBorder(side: BorderSide.none),
            collapsedShape: const RoundedRectangleBorder(side: BorderSide.none),
            title: Text('More details', style: context.tt.titleMedium),
            subtitle: Text('Date and notes', style: context.tt.bodySmall),
            children: [
              DateField(label: 'Date', value: _date, onChanged: (d) => setState(() => _date = d ?? _date)),
              const SizedBox(height: Space.md),
              TextField(
                controller: _notes,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
            ],
          ),
        ),
      );

  Widget _bottomBar(BooksSnapshot s) {
    final ready = _partyId != null && _value > 0 && !_saving;
    final party = _partyId == null ? null : s.partyById[_partyId];
    return StickyActionBar(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Row(children: [
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  party == null ? (_in ? 'Receiving' : 'Paying') : (_in ? 'From ${party.name}' : 'To ${party.name}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.bodySmall,
                ),
                MoneyText(inr(_value), size: 22),
              ]),
            ),
            IconButton.outlined(
              tooltip: 'Save and share on WhatsApp',
              onPressed: ready ? () => _save(s, share: true) : null,
              icon: const Icon(Icons.chat_rounded),
            ),
            const SizedBox(width: Space.sm),
            GradientButton(
              label: _editing ? 'Save changes' : 'Save',
              icon: Icons.check_rounded,
              onPressed: ready ? () => _save(s) : null,
            ),
          ]),
        ),
      ),
    );
  }
}

class _AllocationRow extends StatelessWidget {
  const _AllocationRow({required this.line, required this.allocation, required this.onTap});
  final _DueLine line;
  final Allocation allocation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final a = allocation;
    final covered = a.applied > 0.009;
    final color = a.clears && covered ? AppColors.positive : (covered ? AppColors.warning : context.cs.onSurfaceVariant);
    final status = !covered
        ? 'Not covered'
        : a.clears
            ? 'Cleared'
            : '${inr(a.applied)} of ${inr(a.due)}';
    return InkWell(
      borderRadius: BorderRadius.circular(Radii.md),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm, horizontal: Space.xs),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(
              a.clears && covered ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              size: 18,
              color: color,
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Text('${line.label} · ${dateFmt(line.date)}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium),
            ),
            Text(inr(line.due), style: context.tt.titleSmall?.copyWith(fontFeatures: tabular)),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            const SizedBox(width: 26),
            Expanded(child: ProgressBar(value: a.due <= 0 ? 0 : a.applied / a.due, color: color, height: 5)),
            const SizedBox(width: Space.sm),
            SizedBox(
              width: 120,
              child: Text(status,
                  textAlign: TextAlign.right,
                  style: context.tt.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700)),
            ),
          ]),
        ]),
      ),
    );
  }
}
