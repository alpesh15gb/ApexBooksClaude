import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/repos.dart' show SettleLink;
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../cashbank/cash_bank_screen.dart' show AccountFormScreen;
import '../nav.dart' show push;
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
/// first, each with a tick to pay it in full and a box for the amount.
///
/// The money goes to the oldest dues until the user says otherwise. The
/// split shown is saved with the payment, so an invoice entered later with an
/// older date doesn't take it over.
class PaymentFormScreen extends ConsumerStatefulWidget {
  const PaymentFormScreen({super.key, required this.type, this.editId, this.partyId, this.amount, this.note, this.docId});

  final TxnType type;
  final int? editId;
  final int? partyId;
  final double? amount;
  final String? note;

  /// The invoice or bill this payment is for, picked when the form opens.
  final int? docId;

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

  /// The document, or null for the opening balance.
  int? get id => txn?.id;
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
  final _discount = TextEditingController();

  /// What the user chose to settle, by document id (null is the opening
  /// balance), in the order chosen. 0 leaves one out. The rest of the money
  /// goes to the oldest of the others.
  final _picks = <int?, double>{};

  /// Links of the payment being edited to documents that aren't open now,
  /// e.g. a cancelled invoice. Kept as they are.
  final _otherLinks = <SettleLink>[];

  /// The money as typed, so choosing invoices never lowers it. Null while the
  /// amount follows what is chosen.
  double? _typed;

  /// What a quick amount asked to settle; a discount comes off the money.
  double? _target;
  ({BooksSnapshot books, int partyId, List<_DueLine> lines})? _linesCache;
  double _originalAmount = 0;
  int? _originalPartyId;
  String _baseline = '';

  String _signature() =>
      '$_partyId|${_amount.text}|${_discount.text}|$_picks|$_date|$_mode|$_accountId|${_ref.text}|${_notes.text}|$_prefix$_number';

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
    _discount.dispose();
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
      _amount.text = numInput(cashAmount(t));
      if (t.discount > 0) _discount.text = numInput(t.discount);
      _typed = _value;
      _originalAmount = t.total;
      _originalPartyId = t.partyId;
      _ref.text = t.refNo;
      _notes.text = t.notes;
      _accountId = t.accountId ?? _accountId;
      _mode = t.paymentMode;
      final s = await ref.read(snapshotProvider.future);
      final lines = _openLines(s);
      final saved = [for (final l in s.settlements) if (l.sourceId == widget.editId) l];
      // What it settles now, whether it was chosen or not.
      for (final l in isActive(t) ? s.settles(t.id) : const <SettledLink>[]) {
        if (lines.any((x) => x.id == l.docId)) {
          _picks[l.docId] = round2((_picks[l.docId] ?? 0) + l.amount);
        }
      }
      if (saved.any(isHold)) {
        for (final l in lines) {
          _picks.putIfAbsent(l.id, () => 0);
        }
      }
      _otherLinks.addAll([
        for (final l in saved)
          if (l.docId != null && !lines.any((x) => x.id == l.docId)) (docId: l.docId, amount: l.amount),
      ]);
    } else {
      _partyId = widget.partyId;
      _prefix = prefs.prefixFor(type);
      _number = await repo.nextNumber(type, prefix: _prefix);
      if (widget.amount != null) {
        _target = round2(widget.amount!);
        _amount.text = numInput(_target!);
      }
      if (widget.note != null) _notes.text = widget.note!;
      // Smart default: the mode and account of the last payment of this kind.
      final s = await ref.read(snapshotProvider.future);
      if (widget.docId != null) {
        final due = s.dues[widget.docId] ?? 0;
        if (due > 0.009) _picks[widget.docId] = due;
        if (widget.amount == null) _amount.text = numInput(due);
      }
      final last = s.txns.where((t) => t.type == type.name && isActive(t)).firstOrNull;
      if (last != null && s.accounts.any((a) => a.id == last.accountId)) {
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
    if (_partyId != null && _amount.text.isEmpty && !_editing) _amountFocus.requestFocus();
  }

  double get _value => parseAmount(_amount.text);

  double get _discountValue => parseAmount(_discount.text);

  /// What comes off the party's balance: the money and the discount.
  double get _settled => round2(_value + _discountValue);

  /// Sets the money received for settling [v], the rest being the discount.
  void _setSettled(double v) {
    final cash = round2(v - _discountValue);
    if (cash != _value) _amount.text = cash > 0 ? numInput(cash) : '';
  }

  /// Brings the amount in line with what is chosen: never below what was
  /// typed, and enough for every choice.
  void _syncAmount() {
    final picked = round2(_picks.values.fold(0, (a, v) => a + v));
    if (_typed case final typed?) {
      final given = round2(typed + _discountValue);
      _setSettled(picked > given ? picked : given);
    } else if (_picks.isNotEmpty) {
      _setSettled(picked);
      if (picked <= 0.009) _picks.clear();
    } else if (_target case final target?) {
      _setSettled(target);
    }
  }

  /// Pays [v] in all, oldest first.
  void _payOldest(double v) => setState(() {
        _picks.clear();
        _typed = null;
        _target = v;
        _setSettled(v);
      });

  void _amountTyped() => setState(() => _typed = _value);

  /// Puts all the money on the oldest dues again.
  void _oldestFirst() => setState(() {
        _typed = _value;
        _picks.clear();
      });

  /// Puts nothing on any invoice; the money stays with the party.
  void _keepAsAdvance(List<_DueLine> lines) => setState(() {
        _typed = _value;
        _picks
          ..clear()
          ..addAll({for (final l in lines) l.id: 0});
      });

  AllocationPlan _plan(List<_DueLine> lines) => allocateOldestFirst(
        _settled,
        [for (final l in lines) l.due],
        chosen: {
          for (final id in _picks.keys)
            if (lines.indexWhere((l) => l.id == id) case final i when i >= 0) i: _picks[id]!,
        },
      );

  /// Puts [amount] on line [i], or as much of it as is due.
  void _put(List<_DueLine> lines, int i, double amount) {
    final plan = _plan(lines);
    final v = amount < 0 ? 0.0 : (amount > lines[i].due ? lines[i].due : round2(amount));
    setState(() {
      // Without a typed amount the money is the sum of the lines, so a change
      // here must not move what the others have.
      for (var j = 0; j < lines.length; j++) {
        final now = plan.rows[j].applied, id = lines[j].id;
        // An amount typed since may not reach all that was chosen before.
        if (_typed == null ? now > 0.009 : (_picks[id] ?? 0) > now) _picks[id] = now;
      }
      _picks[lines[i].id] = v;
      _syncAmount();
    });
  }

  /// Pays line [i] in full, or leaves it out.
  void _pick(List<_DueLine> lines, int i, bool on) => _put(lines, i, on ? lines[i].due : 0);

  void _discountChanged() => setState(() {
        if (_typed == null) _syncAmount();
      });

  /// The split as shown, so it stays that way. When dues are left open on
  /// purpose, an extra link keeps the rest as an advance.
  List<SettleLink> _links(List<_DueLine> lines) {
    final plan = _plan(lines);
    return [
      for (var i = 0; i < lines.length; i++)
        if (plan.rows[i].applied > 0.009) (docId: lines[i].id, amount: plan.rows[i].applied),
      ..._otherLinks,
      if (plan.holds) (docId: null, amount: 0),
    ];
  }

  void _changeParty(Party p) {
    setState(() {
      if (p.id != _partyId) {
        _picks.clear();
        _otherLinks.clear();
      }
      _partyId = p.id;
      _partyText.text = p.name;
    });
  }

  Future<void> _addBank() async {
    final id = await push<int>(context, const AccountFormScreen());
    if (id != null && mounted) setState(() => _accountId = id);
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
    if (party == null) {
      showSnack(context, _in ? 'Choose who paid you' : 'Choose who you paid');
      return null;
    }
    if (_settled <= 0) {
      showSnack(context, 'Enter an amount');
      _amountFocus.requestFocus();
      return null;
    }
    if (await ref.read(txnRepoProvider).numberTaken(type, _prefix, _number, exceptId: widget.editId)) {
      if (!mounted) return null;
      final go = await confirmDialog(context,
          title: 'Number already used',
          message: '$_prefix$_number is already used by another ${type.shortLabel.toLowerCase()}. Save anyway?',
          confirm: 'Save anyway',
          destructive: false);
      if (!go) return null;
    }
    if (!mounted) return null;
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
        total: Value(_settled),
        paid: Value(_settled),
        discount: Value(round2(_discountValue)),
        accountId: Value(_accountId),
        paymentMode: Value(_mode),
        notes: Value(_notes.text.trim()),
      );
      await ref.read(txnRepoProvider).save(c, const [], settles: _links(_openLines(s)));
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
        discount: _discountValue,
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
        _discount.clear();
        _picks.clear();
        _typed = null;
        _target = null;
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
      round2(_balanceNow(s) - type.partySign * _alreadyCounted + type.partySign * _settled);

  /// Open dues this payment would settle, oldest first, as if the payment
  /// being edited didn't exist.
  List<_DueLine> _openLines(BooksSnapshot s) {
    final party = _partyId == null ? null : s.partyById[_partyId];
    if (party == null) return const [];
    final cached = _linesCache;
    if (cached != null && identical(cached.books, s) && cached.partyId == party.id) return cached.lines;
    // What the payment being edited settles now counts as open.
    final own = <int?, double>{};
    if (_editing && party.id == _originalPartyId) {
      for (final l in s.settles(widget.editId!)) {
        own[l.docId] = (own[l.docId] ?? 0) + l.amount;
      }
    }
    double due(Txn t) => round2(s.dueOf(t) + (own[t.id] ?? 0));
    final types = _in ? {TxnType.saleInvoice.name} : {TxnType.purchaseBill.name, TxnType.expense.name};
    final docs = s.txns
        .where((t) => t.partyId == party.id && types.contains(t.type) && due(t) > 0.009)
        .toList()
      ..sort((a, b) {
        final c = a.date.compareTo(b.date);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    final opening = round2((s.settled.opening[party.id] ?? 0) * (_in ? 1 : -1) + (own[null] ?? 0));
    final lines = [
      if (opening > 0.009) _DueLine('Opening balance', party.openingDate, opening, null),
      for (final t in docs)
        _DueLine(docNumber(t).isNotEmpty ? docNumber(t) : typeOf(t).shortLabel, t.date, due(t), t),
    ];
    _linesCache = (books: s, partyId: party.id, lines: lines);
    return lines;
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
        final plan = _plan(lines);
        final party = _partyId == null ? null : s.partyById[_partyId];
        final after = _balanceAfter(s);
        final ready = _partyId != null && _settled > 0 && !_saving;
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
            caption: party == null || _settled <= 0 ? (_in ? 'Amount received' : 'Amount paid') : _afterText(after),
            captionColor: party == null || _settled <= 0 ? null : balanceColor(context, after),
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
              totals: _amountBlock(s, lines, plan),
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
    _changeParty(p);
    _amountFocus.requestFocus();
  }

  Widget _amountBlock(BooksSnapshot s, List<_DueLine> lines, AllocationPlan plan) {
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
            onChanged: (_) => _amountTyped(),
            onSubmitted: (_) => _save(s),
          ),
        ),
      ]),
      const SizedBox(height: Space.sm),
      Row(children: [
        Expanded(child: Text(_in ? 'Discount you gave' : 'Discount you got', style: context.tt.bodyMedium)),
        SizedBox(
          width: 180,
          child: TextField(
            key: const Key('payment-discount'),
            controller: _discount,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountFormatters,
            style: context.tt.bodyLarge?.copyWith(fontFeatures: tabular),
            decoration: metaDecoration(context, hint: '0'),
            onChanged: (_) => _discountChanged(),
            onSubmitted: (_) => _save(s),
          ),
        ),
      ]),
      if (full > 0.009 || lines.length > 1) ...[
        const SizedBox(height: Space.md),
        Wrap(alignment: WrapAlignment.end, spacing: Space.sm, runSpacing: Space.sm, children: [
          if (full > 0.009)
            QuickChip(label: 'Full due ${inr(full)}', icon: Icons.done_all_rounded, onTap: () => _payOldest(full)),
          if (lines.length > 1)
            QuickChip(
              label: 'Oldest ${inr(lines.first.due)}',
              icon: Icons.history_rounded,
              onTap: () => _payOldest(lines.first.due),
            ),
        ]),
      ],
      const Divider(height: Space.xl),
      for (final (label, v) in _totals(plan)) TotalLine(label, inr(v)),
      TotalLine(_in ? 'Money received' : 'Money paid', inr(_value), strong: true),
    ]);
  }

  /// Where the money goes: discount, invoices and what is left over.
  List<(String, double)> _totals(AllocationPlan plan) => [
        if (_discountValue > 0.009) ('Discount', _discountValue),
        ('Applied to ${_in ? 'invoices' : 'bills'}', plan.rows.fold(0, (a, r) => a + r.applied)),
        ('Left as advance', plan.advance),
      ];

  /// Shown when the money went to a bank but the books have only cash.
  Widget? _bankNote(BooksSnapshot s) => _mode == 'Cash' || s.accounts.any((a) => a.kind != 'cash')
      ? null
      : AddBankNote(mode: _mode, account: s.accountById[_accountId]?.name ?? 'cash', incoming: _in, onAdd: _addBank);

  Widget _methodBlock(BooksSnapshot s) {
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
      if (s.accounts.isNotEmpty)
        row(
          type.accountLabel,
          SmallDropdown<int>(
            key: const Key('payment-account'),
            value: account?.id ?? s.accounts.first.id,
            items: [
              for (final a in s.accounts) a.id,
              if (account != null && !account.isActive) account.id,
            ],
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
      ?_bankNote(s),
    ]);
  }

  Widget _settlement(List<_DueLine> lines, AllocationPlan plan) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('How this settles', style: context.tt.titleMedium)),
        if (plan.cleared > 0) Badge2('${plan.cleared} cleared', color: AppColors.positive, icon: Icons.check_rounded),
      ]),
      const SizedBox(height: 2),
      Text('The oldest are settled first. Type an amount to change how much goes to each.', style: context.tt.bodySmall),
      const SizedBox(height: Space.sm),
      for (var i = 0; i < lines.length; i++)
        _AllocationRow(
          index: i,
          line: lines[i],
          allocation: plan.rows[i],
          onChanged: (v) => _pick(lines, i, v),
          onAmount: (v) => _put(lines, i, v),
        ),
      if (plan.advance > 0.009)
        Padding(
          padding: const EdgeInsets.only(top: Space.sm),
          child: Row(children: [
            const Icon(Icons.savings_outlined, size: 18, color: AppColors.accent),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Text(_advanceText(plan),
                  style: context.tt.bodyMedium?.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
      if (_splitActions(lines, plan) case final actions?)
        Padding(padding: const EdgeInsets.only(top: Space.sm), child: actions),
    ]);
  }

  /// What happens to the money no invoice gets.
  String _advanceText(AllocationPlan plan) => plan.holds
      ? '${inr(plan.advance)} stays as an advance. Put it on an ${_in ? 'invoice' : 'bill'} whenever you like.'
      : '${inr(plan.advance)} stays as an advance and goes to the next ${_in ? 'invoice' : 'bill'}.';

  /// Shortcuts to put all the money on the oldest dues, or on none.
  Widget? _splitActions(List<_DueLine> lines, AllocationPlan plan) {
    if (_settled <= 0.009) return null;
    final advance = plan.rows.any((r) => r.applied > 0.009), oldest = plan.holds;
    if (!advance && !oldest) return null;
    return Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
      if (oldest)
        QuickChip(
            key: const Key('settle-oldest'),
            label: 'Settle the oldest first',
            icon: Icons.history_rounded,
            onTap: _oldestFirst),
      if (advance)
        QuickChip(
            key: const Key('settle-none'),
            label: 'Keep all as advance',
            icon: Icons.savings_outlined,
            onTap: () => _keepAsAdvance(lines)),
    ]);
  }

  // ------------------------------------------------------------ phone

  Future<void> _phonePickParty() async {
    final pick = await showPartyPicker(context, type: type);
    if (pick?.partyId == null || !mounted) return;
    final p = await ref.read(partyRepoProvider).byId(pick!.partyId!);
    if (p != null && mounted) {
      _changeParty(p);
    }
  }

  Future<void> _phoneEditNumber() async {
    final v = await askDocNumber(context, title: 'Receipt No', prefix: _prefix, number: _number);
    if (v == null || !mounted) return;
    setState(() {
      _prefix = v.prefix;
      _number = v.number;
    });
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

  Widget _phone(BuildContext context, BooksSnapshot s, List<_DueLine> lines, AllocationPlan plan, Party? party,
      double after, bool ready) {
    final role = _in ? 'Customer' : 'Supplier';
    final account = s.accountById[_accountId];
    final full = lines.fold<double>(0, (a, l) => a + l.due);
    final color = _in ? AppColors.positive : AppColors.negative;
    final showAfter = party != null && _settled > 0;
    return PhoneFormScaffold(
      title: formTitle(type),
      subtitle: _editing ? 'Editing $_prefix$_number' : null,
      accent: colorFor(type),
      confirmClose: () => _dirty,
      bottomBar: PhoneActionBar(
        amount: inr(_value),
        caption: _in ? 'Received' : 'Paid',
        busy: _saving,
        secondary: BarButton('WhatsApp', ready ? () => _save(s, share: true) : null,
            icon: Icons.chat_rounded, key: const Key('payment-share')),
        primary: BarButton('Save', _saving ? null : () => _save(s), key: const Key('payment-save')),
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
            onChanged: (_) => _amountTyped(),
          ),
          PhoneTextField(
            label: _in ? 'Discount you gave' : 'Discount you got',
            controller: _discount,
            fieldKey: const Key('payment-discount'),
            prefixText: '₹ ',
            hint: 'Optional',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountFormatters,
            onChanged: (_) => _discountChanged(),
          ),
          if (full > 0.009 || lines.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(kPhonePad, Space.sm, kPhonePad, Space.md),
              child: Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
                if (full > 0.009)
                  QuickChip(
                      key: const Key('payment-full-due'),
                      label: 'Full due ${inr(full)}',
                      icon: Icons.done_all_rounded,
                      onTap: () => _payOldest(full)),
                if (lines.length > 1)
                  QuickChip(
                    label: 'Oldest ${inr(lines.first.due)}',
                    icon: Icons.history_rounded,
                    onTap: () => _payOldest(lines.first.due),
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
          if (_bankNote(s) case final note?)
            Padding(padding: const EdgeInsets.fromLTRB(kPhonePad, Space.sm, kPhonePad, Space.md), child: note),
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
                child: Text('The oldest are settled first. Tick one to pay it in full, or type how much goes to it.',
                    style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
              ),
              for (var i = 0; i < lines.length; i++)
                _PhoneAllocationRow(
                  key: ValueKey('settle-row-$i'),
                  index: i,
                  line: lines[i],
                  allocation: plan.rows[i],
                  onChanged: (v) => _pick(lines, i, v),
                  onAmount: (v) => _put(lines, i, v),
                ),
              if (plan.advance > 0.009)
                Padding(
                  padding: const EdgeInsets.fromLTRB(kPhonePad, Space.md, kPhonePad, Space.sm),
                  child: Text(_advanceText(plan),
                      style: context.tt.bodyMedium?.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600)),
                ),
              if (_splitActions(lines, plan) case final actions?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(kPhonePad, Space.sm, kPhonePad, Space.md),
                  child: Align(alignment: Alignment.centerLeft, child: actions),
                ),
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
            AmountLine(_in ? 'Received' : 'Paid', inr(_value), color: color),
            for (final (label, v) in _totals(plan)) AmountLine(label, inr(v)),
            AmountLine(after > 0.009 ? 'They still owe' : (after < -0.009 ? 'You will owe' : 'Balance after'), inr(after.abs()), strong: true, color: balanceColor(context, after)),
          ]),
        const SizedBox(height: Space.lg),
      ],
    );
  }
}

/// The amount of the payment that goes to one invoice. Follows [value]
/// except while it is being typed in.
class _SplitField extends StatefulWidget {
  const _SplitField({required this.index, required this.label, required this.due, required this.value, required this.onChanged});
  final int index;
  final double due;

  /// What the amount is for, read out by screen readers.
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_SplitField> createState() => _SplitFieldState();
}

class _SplitFieldState extends State<_SplitField> {
  late final _text = TextEditingController(text: _shown);
  late final _focus = FocusNode()..addListener(_focusChanged);

  String get _shown => widget.value > 0.009 ? numInput(widget.value) : '';

  void _focusChanged() {
    if (_focus.hasFocus) {
      _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
    } else {
      _follow();
    }
  }

  void _follow() {
    if (_text.text != _shown) _text.text = _shown;
  }

  @override
  void didUpdateWidget(_SplitField old) {
    super.didUpdateWidget(old);
    // While typing it stays as typed, unless a tick or shortcut changed it.
    final typed = parseAmount(_text.text), most = widget.due;
    if (!_focus.hasFocus || ((typed > most ? most : typed) - widget.value).abs() > 0.009) _follow();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: widget.label,
        child: TextField(
          key: ValueKey('settle-amount-${widget.index}'),
          controller: _text,
          focusNode: _focus,
          textAlign: TextAlign.right,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.done,
          inputFormatters: amountFormatters,
          style: context.tt.bodyLarge?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular),
          decoration: InputDecoration(
            isDense: true,
            prefixText: '₹ ',
            hintText: '0',
            contentPadding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 14),
          ),
          onChanged: (v) => widget.onChanged(parseAmount(v)),
        ),
      );
}

/// One open invoice on a phone: a tick to pay it in full and the amount that
/// goes to it.
class _PhoneAllocationRow extends StatelessWidget {
  const _PhoneAllocationRow({
    super.key,
    required this.index,
    required this.line,
    required this.allocation,
    required this.onChanged,
    required this.onAmount,
  });
  final int index;
  final _DueLine line;
  final Allocation allocation;
  final ValueChanged<bool> onChanged;
  final ValueChanged<double> onAmount;

  @override
  Widget build(BuildContext context) {
    final a = allocation;
    final covered = a.applied > 0.009;
    final paid = a.clears && covered;
    final muted = context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, kPhonePad, 6),
      child: Row(children: [
        Checkbox(
          key: ValueKey('settle-$index'),
          tristate: true,
          value: paid ? true : (covered ? null : false),
          onChanged: (_) => onChanged(!paid),
          semanticLabel: 'Pay ${line.label} in full',
        ),
        Expanded(
          child: InkWell(
            onTap: () => onChanged(!paid),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kTapTarget),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(line.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.bodyLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                  Text('${inr(line.due)} due', style: muted),
                  Text(covered && !paid ? '${inr(a.remaining)} left' : dateFmt(line.date),
                      style: covered && !paid
                          ? muted?.copyWith(color: AppColors.warning, fontWeight: FontWeight.w700)
                          : muted),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: Space.sm),
        SizedBox(
          width: 124,
          child: _SplitField(
              index: index, label: 'Amount for ${line.label}', due: a.due, value: a.applied, onChanged: onAmount),
        ),
      ]),
    );
  }
}

class _AllocationRow extends StatelessWidget {
  const _AllocationRow({
    required this.index,
    required this.line,
    required this.allocation,
    required this.onChanged,
    required this.onAmount,
  });
  final int index;
  final _DueLine line;
  final Allocation allocation;
  final ValueChanged<bool> onChanged;
  final ValueChanged<double> onAmount;

  @override
  Widget build(BuildContext context) {
    final a = allocation;
    final covered = a.applied > 0.009;
    final paid = a.clears && covered;
    final color = paid ? AppColors.positive : (covered ? AppColors.warning : context.cs.onSurfaceVariant);
    final status = !covered
        ? 'Not covered'
        : a.clears
            ? 'Cleared'
            : '${inr(a.applied)} of ${inr(a.due)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm, horizontal: Space.xs),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(
              paid ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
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
              width: 170,
              child: Text(status,
                  textAlign: TextAlign.right,
                  style: context.tt.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700)),
            ),
          ]),
        ])),
        const SizedBox(width: Space.md),
        SizedBox(
          width: 140,
          child: _SplitField(
              index: index, label: 'Amount for ${line.label}', due: a.due, value: a.applied, onChanged: onAmount),
        ),
        const SizedBox(width: Space.sm),
        SizedBox(
          width: 124,
          child: OutlinedButton(
            onPressed: () => onChanged(!paid),
            child: Text(paid ? 'Leave out' : 'Pay in full'),
          ),
        ),
      ]),
    );
  }
}
