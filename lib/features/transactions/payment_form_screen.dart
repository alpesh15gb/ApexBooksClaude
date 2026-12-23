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
import 'pickers.dart' show showPartyPicker;
import 'txn_form_screen.dart' show formTitle;

/// Payment In (from customers) or Payment Out (to suppliers).
///
/// Laid out like the other documents: party on the top left, receipt
/// number and date on the top right, how the payment settles open invoices
/// (oldest first, the way the books do it) across the page, payment type
/// and description bottom left, the amount bottom right. After saving, a
/// receipt can go out on WhatsApp.
///
/// On a phone the same form is a single column: the party as a tile, the
/// amount with quick "full due" chips, receipt number and date, where the
/// money went and how, then "Settle invoices": the open invoices oldest
/// first, each with a switch. Turning a switch on sets the amount to clear
/// everything up to that invoice, so the books still settle oldest first.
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

  /// The books as they were when Save was pressed. The form keeps showing
  /// them behind the "saved" sheet; the live books already count this
  /// payment, so using them would count it twice.
  BooksSnapshot? _savedFrom;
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
  String _baseline = '';

  String _signature() =>
      '$_partyId|${_amount.text}|$_date|$_mode|$_accountId|${_ref.text}|${_notes.text}|$_prefix$_number';

  /// Something changed since the form opened (asks before discarding).
  bool get _dirty => !_saving && _signature() != _baseline;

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
      _number = await repo.nextNumber(type, prefix: _prefix);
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
    _baseline = _signature();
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
    _savedFrom = s;
    Party? party;
    try {
      party = await _persist(s);
    } finally {
      if (party == null) _savedFrom = null;
    }
    if (party == null || !mounted) return;
    final saved = party;
    if (share) {
      await _shareReceipt(saved, amount, after);
      if (mounted) Navigator.pop(context);
      return;
    }
    final again = await showSuccessSheet<bool>(
      context,
      title: '${type.label} saved',
      subtitle: '${inr(amount)} ${_in ? 'received from' : 'paid to'} ${saved.name}. ${balanceSentence(after)}.',
      actions: (ctx) => [
        GradientButton(
          label: _in ? 'Send receipt on WhatsApp' : 'Tell them on WhatsApp',
          icon: Icons.chat_rounded,
          expand: true,
          onPressed: () {
            Navigator.pop(ctx, false);
            _shareReceipt(saved, amount, after);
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
      final next = await ref.read(txnRepoProvider).nextNumber(type, prefix: _prefix);
      if (!mounted) return;
      setState(() {
        _savedFrom = null;
        _number = next;
        _partyId = null;
        _partyText.clear();
        _showNotes = false;
        _amount.clear();
        _ref.clear();
        _notes.clear();
        _baseline = _signature();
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
      builder: (live) {
        final s = _savedFrom ?? live;
        final lines = _openLines(s);
        final plan = allocateOldestFirst(_value, [for (final l in lines) l.due]);
        final party = _partyId == null ? null : s.partyById[_partyId];
        final after = _balanceAfter(s);
        final ready = _partyId != null && _value > 0 && !_saving;
        if (isPhone(context)) return _phone(context, s, lines, plan, party, after, ready);
        return DocFrame(
          title: formTitle(type),
          type: type,
          onSave: () => _save(s),
          confirmClose: () => _dirty,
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
          type.accountLabel,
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

  // ------------------------------------------------------------ phone

  Future<void> _phonePickParty() async {
    final pick = await showPartyPicker(context, type: type);
    if (pick?.partyId == null || !mounted) return;
    final p = await ref.read(partyRepoProvider).byId(pick!.partyId!);
    if (p != null && mounted) {
      setState(() {
        _partyId = p.id;
        _partyText.text = p.name;
      });
    }
  }

  Future<void> _phoneEditNumber() async {
    final prefix = TextEditingController(text: _prefix);
    final number = TextEditingController(text: '$_number');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Receipt No'),
        content: Row(children: [
          Expanded(
            child: TextField(controller: prefix, decoration: const InputDecoration(labelText: 'Prefix')),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: TextField(
              key: const Key('payment-number-phone'),
              controller: number,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Number'),
            ),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Done')),
        ],
      ),
    );
    final n = int.tryParse(number.text.trim());
    if (ok == true && n != null && n > 0 && mounted) {
      setState(() {
        _prefix = prefix.text.trim();
        _number = n;
      });
    }
    prefix.dispose();
    number.dispose();
  }

  Future<void> _phonePickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null && mounted) setState(() => _date = d);
  }

  Future<void> _phonePickAccount(BooksSnapshot s) async {
    final accounts = s.accounts;
    final account = s.accountById[_accountId];
    final id = await showChoiceSheet<int>(context,
        title: _in ? 'Received in' : 'Paid from',
        selected: account?.id,
        options: [
          for (final a in accounts)
            ChoiceOption(a.id, a.name,
                subtitle: inr(s.accountBalance[a.id] ?? 0),
                icon: a.kind == 'cash' ? Icons.payments_outlined : Icons.account_balance_outlined),
        ]);
    if (id == null || !mounted) return;
    final a = s.accountById[id];
    if (a != null) _pickAccount(a);
  }

  Future<void> _phonePickMode(BooksSnapshot s) async {
    final m = await showChoiceSheet<String>(context,
        title: _in ? 'How did they pay?' : 'How did you pay?',
        selected: _mode,
        options: [for (final m in paymentModes) ChoiceOption(m, m, icon: modeIcon(m))]);
    if (m != null && mounted) _pickMode(m, s);
  }

  /// Turning invoice [i] on pays everything up to and including it; turning
  /// it off pays only what comes before it. Oldest first either way.
  void _toggleSettle(List<double> dues, int i, bool on) {
    if (on) return _setAmount(amountToClearThrough(dues, i));
    if (i == 0) return setState(() => _amount.clear());
    _setAmount(amountToClearThrough(dues, i - 1));
  }

  Widget _phone(BuildContext context, BooksSnapshot s, List<_DueLine> lines, AllocationPlan plan, Party? party,
      double after, bool ready) {
    final role = _in ? 'Customer' : 'Supplier';
    final account = s.accountById[_accountId];
    final full = lines.fold<double>(0, (a, l) => a + l.due);
    final dues = [for (final l in lines) l.due];
    final color = _in ? AppColors.positive : AppColors.negative;
    final showAfter = party != null && _value > 0;
    return PhoneFormScaffold(
      title: formTitle(type),
      subtitle: _editing ? 'Editing $_prefix$_number' : null,
      accent: colorFor(type),
      confirmClose: () => _dirty,
      bottomBar: PhoneActionBar(
        amount: inr(_value),
        caption: showAfter ? _afterText(after) : (_in ? 'Amount received' : 'Amount paid'),
        captionColor: showAfter ? balanceColor(context, after) : null,
        busy: _saving,
        secondary: BarButton('WhatsApp', ready ? () => _save(s, share: true) : null,
            icon: Icons.chat_rounded, key: const Key('payment-share')),
        primary: BarButton(_editing ? 'Save changes' : 'Save', _saving ? null : () => _save(s),
            key: const Key('payment-save')),
      ),
      children: [
        FormSection(title: role, children: [
          if (party == null)
            FieldTile(
              key: const Key('pick-party'),
              label: '$role *',
              placeholder: _in ? 'Who paid you?' : 'Who did you pay?',
              leading: IconBadge(Icons.person_add_alt_1_rounded, color: AppColors.brand, size: 40),
              onTap: _phonePickParty,
            )
          else
            InkWell(
              key: const Key('pick-party'),
              onTap: _phonePickParty,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(kPhonePad, 12, Space.sm, 12),
                child: Row(children: [
                  InitialsAvatar(party.name, radius: 20),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(party.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.tt.titleSmall?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w700)),
                      Text(balanceSentence(_balanceNow(s)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.tt.bodySmall?.copyWith(
                              color: balanceColor(context, _balanceNow(s)), fontWeight: FontWeight.w600)),
                    ]),
                  ),
                  TextButton(onPressed: _phonePickParty, child: const Text('Change')),
                ]),
              ),
            ),
        ]),
        FormSection(title: _in ? 'Amount received' : 'Amount paid', children: [
          PhoneTextField(
            label: 'Amount *',
            controller: _amount,
            fieldKey: const Key('payment-amount'),
            prefixText: '₹ ',
            hint: '0',
            autofocus: party != null && widget.amount == null && !_editing,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountFormatters,
            onChanged: (_) => setState(() {}),
          ),
          if (full > 0.009 || lines.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.md),
              child: Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
                if (full > 0.009)
                  QuickChip(
                      key: const Key('payment-full-due'),
                      label: 'Full due ${inr(full)}',
                      icon: Icons.done_all_rounded,
                      onTap: () => _setAmount(full)),
                if (lines.length > 1)
                  QuickChip(
                    label: 'Oldest ${inr(lines.first.due)}',
                    icon: Icons.history_rounded,
                    onTap: () => _setAmount(lines.first.due),
                  ),
              ]),
            ),
        ]),
        FormSection(title: 'Details', children: [
          Row(children: [
            Expanded(
              child: FieldTile(
                key: const Key('payment-number'),
                label: 'Receipt No',
                value: '$_prefix$_number',
                icon: Icons.edit_outlined,
                onTap: _phoneEditNumber,
              ),
            ),
            Expanded(
              child: FieldTile(
                key: const Key('payment-date'),
                label: 'Date',
                value: dateFmt(_date),
                icon: Icons.calendar_today_outlined,
                onTap: _phonePickDate,
              ),
            ),
          ]),
          if (s.accounts.isNotEmpty)
            FieldTile(
              key: const Key('payment-account'),
              label: _in ? 'Received in' : 'Paid from',
              value: account?.name,
              caption: account == null ? null : 'Balance ${inr(s.accountBalance[account.id] ?? 0)}',
              leading: Icon(account?.kind == 'cash' ? Icons.payments_outlined : Icons.account_balance_outlined,
                  color: context.cs.onSurfaceVariant),
              onTap: () => _phonePickAccount(s),
            ),
          FieldTile(
            key: const Key('payment-mode'),
            label: 'Mode',
            value: _mode,
            leading: Icon(modeIcon(_mode), color: context.cs.onSurfaceVariant),
            onTap: () => _phonePickMode(s),
          ),
          if (_mode != 'Cash')
            PhoneTextField(
              label: switch (_mode) {
                'Cheque' => 'Cheque No',
                'Card' => 'Card last 4',
                _ => 'Reference No',
              },
              hint: 'Optional',
              controller: _ref,
              fieldKey: const Key('payment-ref'),
              onChanged: (_) => setState(() {}),
            ),
        ]),
        if (lines.isNotEmpty)
          FormSection(
            title: _in ? 'Settle invoices' : 'Settle bills',
            trailing: plan.cleared > 0
                ? StatusChip('${plan.cleared} cleared', tone: StatusTone.success, icon: Icons.check_rounded)
                : null,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(kPhonePad, Space.sm, kPhonePad, 0),
                child: Text('Oldest first. Turn one on to pay everything up to it.',
                    style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
              ),
              for (var i = 0; i < lines.length; i++)
                SwitchTile(
                  key: ValueKey('settle-row-$i'),
                  switchKey: ValueKey('settle-$i'),
                  title: '${lines[i].label} · ${inr(lines[i].due)}',
                  subtitle: _settleStatus(lines[i], plan.rows[i]),
                  value: plan.rows[i].clears && plan.rows[i].applied > 0.009,
                  onChanged: (v) => _toggleSettle(dues, i, v),
                ),
              if (plan.advance > 0.009)
                AmountLine('Kept as advance', inr(plan.advance), color: AppColors.accent),
            ],
          ),
        FormSection(title: 'Note', children: [
          PhoneTextField(
            label: 'Description',
            hint: 'Optional',
            controller: _notes,
            fieldKey: const Key('payment-notes'),
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
          ),
        ]),
        if (showAfter)
          FormSection(children: [
            AmountLine(_in ? 'Received now' : 'Paid now', inr(_value), color: color),
            AmountLine('Balance after', inr(after.abs()), strong: true, color: balanceColor(context, after)),
          ]),
        const SizedBox(height: Space.lg),
      ],
    );
  }

  String _settleStatus(_DueLine line, Allocation a) {
    final when = dateFmt(line.date);
    if (a.applied <= 0.009) return '$when · Not covered';
    if (a.clears) return '$when · Cleared';
    return '$when · ${inr(a.applied)} of ${inr(a.due)}, ${inr(a.remaining)} left';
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
