import 'package:drift/drift.dart' show Value;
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
import '../sales/sales_logic.dart';
import 'doc_form/doc_frame.dart';
import 'doc_form/party_field.dart';
import 'txn_form_screen.dart' show formTitle;

/// Payment In (from customers) or Payment Out (to suppliers).
///
/// Laid out like the other documents: party on the top left, receipt
/// number and date on the top right, how the payment settles open invoices
/// (oldest first, the way the books do it) across the page, payment type
/// and description bottom left, the amount bottom right. After saving, a
/// receipt can go out on WhatsApp.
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
  final _partyText = TextEditingController();
  bool _showNotes = false;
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
    _partyText.dispose();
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
    if (_partyId != null) {
      _partyText.text = (await ref.read(partyRepoProvider).byId(_partyId!))?.name ?? '';
    }
    _showNotes = _notes.text.isNotEmpty;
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
        _partyText.clear();
        _showNotes = false;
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
    if (_loading) {
      return Scaffold(
          appBar: AppBar(title: Text(formTitle(type))), body: const SkeletonList(header: false, count: 5));
    }
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      builder: (s) {
        final lines = _openLines(s);
        final plan = allocateOldestFirst(_value, [for (final l in lines) l.due]);
        final party = _partyId == null ? null : s.partyById[_partyId];
        final after = _balanceAfter(s);
        final ready = _partyId != null && _value > 0 && !_saving;
        return DocFrame(
          title: formTitle(type),
          type: type,
          onSave: () => _save(s),
          trailing: [
            if (_editing) ...[
              Badge2('Editing $_prefix$_number', color: colorFor(type)),
              const SizedBox(width: Space.md),
            ],
          ],
          bottomBar: DocActionBar(
            total: _value,
            caption: party == null || _value <= 0 ? (_in ? 'Amount received' : 'Amount paid') : _afterText(after),
            captionColor: party == null || _value <= 0 ? null : balanceColor(context, after),
            saving: _saving,
            onSave: () => _save(s),
            onShare: ready ? () => _save(s, share: true) : null,
            shareLabel: 'WhatsApp',
            saveLabel: _editing ? 'Save changes' : 'Save',
          ),
          children: [
            DocTopSection(
              left: _partyBlock(s, party),
              right: [
                MetaRow(
                  label: 'Receipt No.',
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
                  child: MetaDate(value: _date, onChanged: (d) => setState(() => _date = d)),
                ),
              ],
            ),
            if (lines.isNotEmpty) ...[
              const SizedBox(height: Space.lg),
              DocCard(child: _settlement(lines, plan)),
            ],
            const SizedBox(height: Space.lg),
            DocBottomSection(
              addOns: [
                _methodBlock(s),
                AddOnSection(
                  label: 'Add description',
                  icon: Icons.notes_rounded,
                  open: _showNotes,
                  onOpen: () => setState(() => _showNotes = true),
                  child: TextField(
                    key: const Key('payment-notes'),
                    controller: _notes,
                    minLines: 2,
                    maxLines: 4,
                    decoration: boxDecoration(context, 'Description'),
                  ),
                ),
              ],
              totals: _amountBlock(s, lines),
            ),
          ],
        );
      },
    );
  }

  Widget _partyBlock(BooksSnapshot s, Party? party) {
    final bal = party == null ? 0.0 : (s.partyBalance[party.id] ?? 0);
    final recent = recentPartyIds(s.txns, type.side, limit: 6);
    final parties = [
      for (final id in recent) ?s.partyById[id],
      ...s.parties.where((p) => !recent.contains(p.id)),
    ];
    final field = PartyField(
      label: _in ? 'Customer *' : 'Supplier *',
      controller: _partyText,
      parties: parties,
      balances: s.partyBalance,
      side: type.side,
      selected: party,
      onTyped: (v) {
        if (party != null && v.trim() != party.name) setState(() => _partyId = null);
      },
      onPicked: (p) => _setParty(p),
      onAdded: (id) async {
        final p = await ref.read(partyRepoProvider).byId(id);
        if (p != null && mounted) _setParty(p);
      },
    );
    final phone = InputDecorator(
      decoration: boxDecoration(context, 'Phone No.'),
      isEmpty: (party?.phone ?? '').isEmpty,
      child: Text(party?.phone ?? '', style: context.tt.bodyLarge),
    );
    return LayoutBuilder(builder: (context, c) {
      final row = c.maxWidth >= 520;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (row)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: (c.maxWidth * 0.55).clamp(260.0, 380.0), child: field),
            const SizedBox(width: Space.md),
            SizedBox(width: (c.maxWidth * 0.35).clamp(160.0, 220.0), child: phone),
          ])
        else ...[
          field,
          const SizedBox(height: Space.md),
          phone,
        ],
        if (party != null) ...[
          const SizedBox(height: Space.sm),
          Text(balanceSentence(bal),
              style: context.tt.bodySmall?.copyWith(color: balanceColor(context, bal), fontWeight: FontWeight.w600)),
        ],
      ]);
    });
  }

  void _setParty(Party p) {
    setState(() {
      _partyId = p.id;
      _partyText.text = p.name;
    });
    _amountFocus.requestFocus();
  }

  Widget _amountBlock(BooksSnapshot s, List<_DueLine> lines) {
    final full = lines.fold<double>(0, (a, l) => a + l.due);
    final color = _in ? AppColors.positive : AppColors.negative;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Text(_in ? 'Received' : 'Paid',
              style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        ),
        SizedBox(
          width: 180,
          child: TextField(
            key: const Key('payment-amount'),
            controller: _amount,
            focusNode: _amountFocus,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: context.tt.titleLarge?.copyWith(
                fontWeight: FontWeight.w800, fontFeatures: tabular, color: _value > 0 ? color : null),
            decoration: metaDecoration(context, hint: '0'),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(s),
          ),
        ),
      ]),
      if (full > 0.009 || lines.length > 1) ...[
        const SizedBox(height: Space.md),
        Wrap(alignment: WrapAlignment.end, spacing: Space.sm, runSpacing: Space.sm, children: [
          if (full > 0.009)
            QuickChip(label: 'Full due ${inr(full)}', icon: Icons.done_all_rounded, onTap: () => _setAmount(full)),
          if (lines.length > 1)
            QuickChip(
              label: 'Oldest ${inr(lines.first.due)}',
              icon: Icons.history_rounded,
              onTap: () => _setAmount(lines.first.due),
            ),
        ]),
      ],
      const Divider(height: Space.xl),
      TotalLine('Total', inr(_value), strong: true),
    ]);
  }

  Widget _methodBlock(BooksSnapshot s) {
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
            onChanged: (id) {
              final a = s.accountById[id];
              if (a != null) _pickAccount(a);
            },
          ),
        ),
      row(
        'Mode',
        SmallDropdown<String>(
          key: const Key('payment-mode'),
          value: _mode,
          items: paymentModes,
          labelOf: (m) => m,
          onChanged: (m) => _pickMode(m, s),
        ),
      ),
      if (_mode != 'Cash')
        row(
          switch (_mode) {
            'Cheque' => 'Cheque No.',
            'Card' => 'Card last 4',
            _ => 'Reference No.',
          },
          MetaText(controller: _ref, hint: 'Optional', fieldKey: const Key('payment-ref')),
        ),
    ]);
  }

  Widget _settlement(List<_DueLine> lines, AllocationPlan plan) {
    final dues = [for (final l in lines) l.due];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('How this settles', style: context.tt.titleMedium)),
        if (plan.cleared > 0) Badge2('${plan.cleared} cleared', color: AppColors.positive, icon: Icons.check_rounded),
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
    ]);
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
              width: 200,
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
