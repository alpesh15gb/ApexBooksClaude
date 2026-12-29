import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../core/indian_states.dart';
import '../../core/transport.dart';
import '../../data/books.dart';
import '../../data/business.dart';
import '../../data/db.dart';
import '../../data/item_costs.dart' show StockQty;
import '../../data/form_drafts.dart';
import '../../data/providers.dart';
import '../../data/repos.dart';
import '../../data/txn_type.dart';
import '../../pdf/invoice_pdf.dart' show hasTransport;
import '../sales/doc_actions.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../nav.dart';
import '../items/price_update.dart';
import '../purchases/bill_attachments.dart';
import '../sales/sales_logic.dart';
import 'doc_draft.dart';
import 'doc_guards.dart';
import 'doc_form/doc_frame.dart';
import 'doc_form/line_grid.dart';
import 'doc_form/line_item_card.dart';
import 'doc_form/party_field.dart';
import 'last_rates.dart';
import 'line_editor_sheet.dart';
import 'pickers.dart' show showItemPicker, showPartyPicker;
import 'returns.dart';
import 'txn_detail_screen.dart';
import 'unsaved_docs.dart';

part 'txn_form_phone.dart';

/// Create or edit any document with item lines: invoices, estimates,
/// challans, credit/debit notes, purchase bills and orders.
///
/// Laid out like a paper document: party on the top left, number and dates
/// on the top right, a spreadsheet grid of lines across the page, add-ons
/// (terms, description, images, documents) and totals below, Share and Save
/// at the bottom right. On desktop several documents can be open at once
/// in tabs. Ctrl S saves.
class TxnFormScreen extends StatefulWidget {
  const TxnFormScreen({
    super.key,
    required this.type,
    this.editId,
    this.partyId,
    this.itemId,
    this.convertFromId,
    this.returnOfId,
    this.convertFromIdForCopy,
    this.draftId,
  });

  final TxnType type;
  final int? editId;
  final int? partyId;

  /// Item to start the document with.
  final int? itemId;

  /// Estimate / challan / purchase order being converted.
  final int? convertFromId;

  /// Invoice or bill this credit/debit note returns goods from.
  final int? returnOfId;

  /// Document to copy as a new one of the same type (Duplicate).
  final int? convertFromIdForCopy;

  /// Unsaved document to carry on with.
  final String? draftId;

  /// A new document started from nothing, whose typing is kept if the app
  /// closes. The others can be started again from their source.
  bool get isPlainNew =>
      editId == null && convertFromId == null && returnOfId == null && convertFromIdForCopy == null;

  @override
  State<TxnFormScreen> createState() => _TxnFormScreenState();
}

/// Document name shown in the form header.
String formTitle(TxnType t) => switch (t) {
      TxnType.saleInvoice => 'Sale',
      TxnType.estimate => 'Estimate',
      TxnType.deliveryChallan => 'Delivery Challan',
      TxnType.saleReturn => 'Sale Return',
      TxnType.purchaseBill => 'Purchase',
      TxnType.purchaseOrder => 'Purchase Order',
      TxnType.purchaseReturn => 'Purchase Return',
      TxnType.paymentIn => 'Payment-In',
      TxnType.paymentOut => 'Payment-Out',
      TxnType.expense => 'Expense',
      TxnType.otherIncome => 'Other Income',
      TxnType.transfer => 'Transfer',
    };

/// One open document in the tab strip.
class _Tab {
  _Tab(this.form, this.serial) : key = UniqueKey();
  final TxnFormScreen form;
  final int serial;
  final Key key;
  bool Function()? isDirty;
  VoidCallback? discard;

  /// Takes the next free number when the one shown was used meanwhile.
  Future<void> Function()? refreshNumber;
}

class _TxnFormScreenState extends State<TxnFormScreen> {
  final List<_Tab> _tabs = [];
  int _active = 0;
  int _serial = 1;

  @override
  void initState() {
    super.initState();
    _tabs.add(_Tab(widget, _serial));
  }

  void _newTab() {
    setState(() {
      _tabs.add(_Tab(TxnFormScreen(type: widget.type), ++_serial));
      _active = _tabs.length - 1;
    });
  }

  Future<void> _closeTab(int i) async {
    final tab = _tabs[i];
    if (tab.isDirty?.call() ?? false) {
      final ok = await confirmDialog(context,
          title: 'Close without saving?',
          message: 'This ${formTitle(widget.type).toLowerCase()} has not been saved yet.',
          confirm: 'Close');
      if (!ok || !mounted) return;
      tab.discard?.call();
    }
    if (_tabs.length == 1) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _tabs.removeAt(i);
      if (_active > i) _active--;
      if (_active >= _tabs.length) _active = _tabs.length - 1;
    });
  }

  /// Called by a form after it saved. Returns true when the host handled
  /// what happens next (other tabs stay open, or a fresh form replaces it).
  bool _onSaved(_Tab tab, int id, String label, {required bool andNew}) {
    final i = _tabs.indexOf(tab);
    if (i < 0) return false;
    for (final t in _tabs) {
      if (t != tab) t.refreshNumber?.call();
    }
    if (andNew) {
      setState(() => _tabs[i] = _Tab(TxnFormScreen(type: widget.type), tab.serial));
      _savedSnack(id, label);
      return true;
    }
    if (_tabs.length == 1) return false;
    setState(() {
      _tabs.removeAt(i);
      if (_active >= _tabs.length) _active = _tabs.length - 1;
    });
    _savedSnack(id, label);
    return true;
  }

  /// Puts an unsaved document in the place of the empty form on screen.
  void _continueDraft(_Tab tab, String draftId) {
    final i = _tabs.indexOf(tab);
    if (i < 0) return;
    setState(() => _tabs[i] = _Tab(TxnFormScreen(type: widget.type, draftId: draftId), tab.serial));
  }

  void _savedSnack(int id, String label) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('$label saved'),
        action: SnackBarAction(label: 'View', onPressed: () => push(context, TxnDetailScreen(txnId: id))),
      ));
  }

  Widget? _strip(BuildContext context) {
    if (widget.editId != null || MediaQuery.sizeOf(context).width < docWideBreakpoint) return null;
    final name = formTitle(widget.type);
    return Material(
      color: context.cs.surfaceContainer,
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            Flexible(
              child: ListView(
                scrollDirection: Axis.horizontal,
                shrinkWrap: true,
                padding: const EdgeInsets.only(left: Space.sm, top: Space.xs),
                children: [
                  for (var i = 0; i < _tabs.length; i++)
                    _DocTabChip(
                      label: '$name #${_tabs[i].serial}',
                      active: i == _active,
                      onTap: () => setState(() => _active = i),
                      onClose: () => _closeTab(i),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Open another ${name.toLowerCase()}',
              visualDensity: VisualDensity.compact,
              onPressed: _newTab,
              icon: Icon(Icons.add_circle_rounded, color: context.cs.primary),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strip = _strip(context);
    return UnsavedGuard(
      isDirty: () => _tabs.any((t) => t.isDirty?.call() ?? false),
      onDiscard: () {
        for (final t in _tabs) {
          t.discard?.call();
        }
      },
      child: _stack(strip),
    );
  }

  Widget _stack(Widget? strip) {
    return IndexedStack(
      index: _active,
      children: [
        for (var i = 0; i < _tabs.length; i++)
          TickerMode(
            key: _tabs[i].key,
            enabled: i == _active,
            child: ExcludeFocus(
              excluding: i != _active,
              // Every tab shows the same message; only one may animate it.
              child: HeroMode(
                enabled: i == _active,
                child: _TxnForm(
                  spec: _tabs[i].form,
                  tabs: strip,
                  register: (dirty, discard, refreshNumber) => _tabs[i]
                    ..isDirty = dirty
                    ..discard = discard
                    ..refreshNumber = refreshNumber,
                  onContinueDraft: (id) => _continueDraft(_tabs[i], id),
                  onSaved: (id, label, {required andNew}) => _onSaved(_tabs[i], id, label, andNew: andNew),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DocTabChip extends StatelessWidget {
  const _DocTabChip({required this.label, required this.active, required this.onTap, required this.onClose});
  final String label;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 2),
        child: Material(
          color: active ? context.panel : Colors.transparent,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.sm)),
          child: InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.sm)),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.md, 0, Space.xs, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label,
                      style: context.tt.labelLarge?.copyWith(
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: active ? null : context.cs.onSurfaceVariant)),
                  const SizedBox(width: Space.sm),
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onClose,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.close_rounded, size: 16, color: context.cs.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

/// A sentence that explains how the form was filled in.
class _InfoNote extends StatelessWidget {
  const _InfoNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline_rounded, size: 18, color: context.cs.primary),
        const SizedBox(width: Space.sm),
        Expanded(child: Text(text, style: context.tt.bodyMedium)),
      ]);
}

/// A computer, where a form starts with the cursor in its first box. On
/// phones and tablets that would open the on-screen keyboard.
bool get _hasKeyboard => switch (defaultTargetPlatform) {
      TargetPlatform.windows || TargetPlatform.linux || TargetPlatform.macOS => true,
      _ => false,
    };

typedef _SavedCallback = bool Function(int id, String label, {required bool andNew});

/// Setting that keeps the company's last choice of prices with or without
/// GST for sales or purchases, so the next document starts the same way.
String _priceModeKey(TxnSide side) => 'form.priceInclusive.${side.name}';

class _TxnForm extends ConsumerStatefulWidget {
  const _TxnForm({
    required this.spec,
    required this.tabs,
    required this.register,
    required this.onContinueDraft,
    required this.onSaved,
  });

  final TxnFormScreen spec;
  final Widget? tabs;
  final void Function(bool Function() isDirty, VoidCallback discard, Future<void> Function() refreshNumber) register;
  final ValueChanged<String> onContinueDraft;
  final _SavedCallback onSaved;

  @override
  ConsumerState<_TxnForm> createState() => _TxnFormState();
}

class _TxnFormState extends ConsumerState<_TxnForm> {
  bool _loading = true;

  /// Writing to the books: the buttons show it.
  bool _saving = false;

  /// From the tap on Save until it is over, questions included, so a second
  /// tap can't save the document twice.
  bool _inSave = false;
  late BusinessProfile _business;
  late AppPrefs _prefs;

  String _prefix = '';
  int _number = 1;

  /// The number was typed, so it isn't changed behind the user's back.
  bool _numberTyped = false;

  /// What is in the number box can be used.
  bool _numberOk = true;
  final _refNo = TextEditingController();
  DateTime _date = DateTime.now();
  DateTime? _dueDate;
  Party? _party;
  bool _cash = false;
  final _partyText = TextEditingController();
  final _phone = TextEditingController();
  String _placeOfSupply = '';
  final List<LineDraft> _lines = [];
  bool _priceIncl = false;
  final _charges = TextEditingController();

  /// Discount on the whole bill, in rupees or percent. Saving spreads it
  /// over the lines, so it is empty again when the document is opened.
  final _billDisc = TextEditingController();
  bool _billDiscPct = false;
  final _vehicle = TextEditingController();
  final _transporter = TextEditingController();
  bool _showTransport = false;
  bool _roundOff = true;
  final _paid = TextEditingController();
  final _paidFocus = FocusNode();
  final _linesFocus = LinesFocus();
  bool _fullyPaid = false;
  int? _accountId;
  String _mode = 'Cash';
  final _notes = TextEditingController();
  final _terms = TextEditingController();
  bool _showNotes = false;
  bool _showTerms = false;

  /// Phone layout: the payment switch is on with no amount typed yet.
  bool _phonePaidOpen = false;
  final List<PendingFile> _newFiles = [];
  List<File> _oldFiles = const [];
  final List<File> _dropFiles = [];
  int? _originalId;
  Txn? _original;
  String _sourceLabel = '';

  TxnFormScreen get spec => widget.spec;
  TxnType get type => spec.type;
  bool get _hasPayment => !type.isDraftLike;
  bool get _inter => isInterState(_business.stateCode, _placeOfSupply);
  bool get _hasDueDate =>
      type == TxnType.saleInvoice || type == TxnType.purchaseBill || type == TxnType.estimate;

  /// Documents that may go without a customer or supplier when paid in cash.
  bool get _canBeCash => type.canBeCash;
  bool get _partyOptional => _canBeCash && _cash;

  /// An estimate for someone who isn't a customer yet: just their name.
  bool get _nameOnly => type == TxnType.estimate && _party == null && _partyText.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    widget.register(() => _dirty, _dropDraft, _refreshNumber);
    _drafts = spec.isPlainNew ? ref.read(formDraftsProvider) : null;
    _draftVersion = ref.read(draftVersionProvider.notifier);
    if (_drafts != null) {
      _drafts!.open.add(_draftId);
      for (final c in _texts) {
        c.addListener(_keepDraft);
      }
    }
    _init();
  }

  // ---------------------------------------------------------------- unsaved

  /// Business can charge GST, or this document already has it. Without it
  /// the form has no tax fields at all.
  bool _gst = true;

  late final _texts = [
    _refNo,
    _partyText,
    _phone,
    _charges,
    _billDisc,
    _vehicle,
    _transporter,
    _paid,
    _notes,
    _terms,
  ];
  late final String _draftId = spec.draftId ?? 'd${DateTime.now().microsecondsSinceEpoch}';
  FormDrafts? _drafts;
  late final DraftVersion _draftVersion;
  Timer? _draftTimer;
  bool _done = false;

  /// The form as it was opened, to tell whether anything was changed.
  String _baseline = '';

  Map<String, Object?> _state() => {
        'prefix': _prefix,
        'number': _number,
        'refNo': _refNo.text,
        'date': _date.toIso8601String(),
        'dueDate': _dueDate?.toIso8601String(),
        'partyId': _party?.id,
        'party': _partyText.text,
        'phone': _phone.text,
        'cash': _cash,
        'placeOfSupply': _placeOfSupply,
        'lines': [for (final l in _realLines) l.toJson()],
        'charges': _charges.text,
        'billDiscount': _billDisc.text,
        'billDiscountPercent': _billDiscPct,
        'vehicle': _vehicle.text,
        'transporter': _transporter.text,
        'roundOff': _roundOff,
        'paid': _paid.text,
        'fullyPaid': _fullyPaid,
        'accountId': _accountId,
        'mode': _mode,
        'notes': _notes.text,
        'terms': _terms.text,
      };

  bool get _dirty =>
      !_loading &&
      !_done &&
      (_newFiles.isNotEmpty || _dropFiles.isNotEmpty || spec.draftId != null || jsonEncode(_state()) != _baseline);

  /// Keeps what was typed on this device shortly after each change.
  void _keepDraft() {
    if (_drafts == null || _loading || _done) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 700), _writeDraft);
  }

  void _writeDraft() {
    if (_done) return;
    if (_dirty) {
      _drafts?.write(_draftId, type, {..._state(), 'priceIncl': _priceIncl});
    } else {
      _drafts?.clear(_draftId);
    }
  }

  /// Forgets the kept copy: the document was saved or thrown away.
  void _dropDraft() {
    _done = true;
    _draftTimer?.cancel();
    _drafts?.clear(_draftId);
  }

  Future<void> _restoreDraft(FormDraft d) async {
    final m = d.state;
    DateTime? day(String k) => DateTime.tryParse(m[k] as String? ?? '');
    final repo = ref.read(txnRepoProvider);
    _prefix = m['prefix'] as String? ?? _prefix;
    _number = m['number'] as int? ?? _number;
    // The number may have gone to another document meanwhile.
    if (await repo.numberTaken(type, _prefix, _number)) {
      _useNumber(await repo.nextDocNumber(type, _basePrefix));
    }
    _refNo.text = m['refNo'] as String? ?? '';
    _date = day('date') ?? _date;
    _dueDate = day('dueDate');
    final partyId = m['partyId'] as int?;
    if (partyId != null) _party = await ref.read(partyRepoProvider).byId(partyId);
    _partyText.text = m['party'] as String? ?? '';
    _phone.text = m['phone'] as String? ?? '';
    _cash = m['cash'] as bool? ?? false;
    _placeOfSupply = m['placeOfSupply'] as String? ?? _placeOfSupply;
    _lines.addAll([for (final l in m['lines'] as List? ?? const []) LineDraft.fromJson(l as Map<String, dynamic>)]);
    _charges.text = m['charges'] as String? ?? '';
    _billDisc.text = m['billDiscount'] as String? ?? '';
    _billDiscPct = m['billDiscountPercent'] as bool? ?? false;
    _vehicle.text = m['vehicle'] as String? ?? '';
    _transporter.text = m['transporter'] as String? ?? '';
    _roundOff = m['roundOff'] as bool? ?? _roundOff;
    _paid.text = m['paid'] as String? ?? '';
    _fullyPaid = m['fullyPaid'] as bool? ?? false;
    _accountId = m['accountId'] as int? ?? _accountId;
    _mode = m['mode'] as String? ?? _mode;
    _notes.text = m['notes'] as String? ?? '';
    _terms.text = m['terms'] as String? ?? '';
    _priceIncl = m['priceIncl'] as bool? ?? _priceIncl;
  }

  @override
  void dispose() {
    if (_draftTimer?.isActive ?? false) {
      _draftTimer!.cancel();
      _writeDraft();
    }
    _drafts?.open.remove(_draftId);
    if (_drafts != null) {
      final version = _draftVersion;
      Future(version.bump).ignore();
    }
    for (final c in _texts) {
      c.dispose();
    }
    _paidFocus.dispose();
    super.dispose();
  }

  /// [setState] for the phone layout, which lives in an extension.
  void _update(VoidCallback f) => setState(f);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _keepDraft();
  }

  LineDraft _blank() => LineDraft(
      name: '', qty: 0, priceIncludesTax: _priceIncl, taxRate: typedLineTaxRate(gst: _gst));

  /// The prefix without the zeros that pad the number: "INV-" of INV-0012.
  String get _basePrefix {
    final usual = _prefs.prefixFor(type);
    final padded = _prefix.startsWith(usual) && _prefix.substring(usual.length).replaceAll('0', '').isEmpty;
    return padded ? usual : _prefix;
  }

  void _useNumber((String, int) next) {
    _prefix = next.$1;
    _number = next.$2;
  }

  /// Another document took this number: use the next one, unless it was
  /// typed by hand.
  Future<void> _refreshNumber() async {
    if (_loading || _done || _numberTyped || spec.editId != null) return;
    final repo = ref.read(txnRepoProvider);
    if (!await repo.numberTaken(type, _prefix, _number)) return;
    final next = await repo.nextDocNumber(type, _basePrefix);
    if (!mounted || _done || _numberTyped) return;
    final untouched = !_dirty;
    setState(() => _useNumber(next));
    if (untouched) _baseline = jsonEncode(_state());
  }

  Future<void> _init() async {
    _business = await ref.read(businessProvider.future);
    _prefs = await ref.read(prefsProvider.future);
    final repo = ref.read(txnRepoProvider);
    final db = ref.read(databaseProvider);
    _roundOff = _prefs.roundOff;
    _placeOfSupply = _business.stateCode;
    _accountId = await db.cashAccountId();
    _terms.text = type.side == TxnSide.sale ? _business.terms : '';
    _priceIncl = (await ref.read(settingsRepoProvider).all())[_priceModeKey(type.side)] == '1';

    TxnWithLines? source;
    if (spec.editId != null) {
      source = await repo.load(spec.editId!);
      final t = source!.txn;
      _original = t;
      _originalId = t.id;
      _prefix = t.prefix;
      _number = t.number;
      _date = t.date;
      _dueDate = t.dueDate;
      _refNo.text = t.refNo;
      _placeOfSupply = t.placeOfSupply;
      _charges.text = t.additionalCharges == 0 ? '' : numInput(t.additionalCharges);
      // Keep the document's own choice: a total with paise and no round-off
      // was saved with round-off turned off.
      _roundOff = t.roundOff != 0 || (_prefs.roundOff && (t.total - t.total.roundToDouble()).abs() < 0.005);
      _paid.text = t.paid == 0 ? '' : numInput(t.paid);
      _accountId = t.accountId ?? _accountId;
      _mode = t.paymentMode;
      _notes.text = t.notes;
      _terms.text = t.terms;
      if (t.partyId != null) {
        _party = await ref.read(partyRepoProvider).byId(t.partyId!);
        _partyText.text = _party?.name ?? t.partyName;
        _phone.text = _party?.phone ?? t.partyPhone;
      } else {
        _cash = _cashFrom(t);
        _partyText.text = t.partyName == type.cashName ? '' : t.partyName;
        _phone.text = t.partyPhone;
      }
      if (hasTransport(type)) _readTransport(t);
      _oldFiles = await ref.read(billFilesProvider).list(t.id);
    } else {
      _prefix = _prefs.prefixFor(type);
      _useNumber(await repo.nextDocNumber(type, _prefix));
      _dueDate = _defaultDue();
      final draft = spec.draftId == null ? null : await _drafts?.byId(spec.draftId!);
      if (draft != null) await _restoreDraft(draft);
      final fromId = spec.convertFromId ?? spec.returnOfId ?? spec.convertFromIdForCopy;
      if (fromId != null) {
        source = await repo.load(fromId);
        final t = source!.txn;
        _sourceLabel = docNumber(t);
        if (t.partyId != null) {
          _party = await ref.read(partyRepoProvider).byId(t.partyId!);
          _partyText.text = _party?.name ?? t.partyName;
          _phone.text = _party?.phone ?? '';
        } else {
          _cash = _cashFrom(t);
          _partyText.text = t.partyName == TxnType.parse(t.type).cashName ? '' : t.partyName;
          _phone.text = t.partyPhone;
        }
        _placeOfSupply = t.placeOfSupply;
        _charges.text = spec.returnOfId == null && t.additionalCharges != 0 ? numInput(t.additionalCharges) : '';
        _notes.text = t.notes;
        if (spec.returnOfId != null) _refNo.text = docNumber(t);
        if (spec.convertFromId != null) {
          _refNo.text = t.refNo;
          if (hasTransport(type) && hasTransport(source.type)) _readTransport(t);
        }
        _applyPartyTerms();
      } else if (spec.partyId != null) {
        _party = await ref.read(partyRepoProvider).byId(spec.partyId!);
        _partyText.text = _party?.name ?? '';
        _phone.text = _party?.phone ?? '';
        _applyPartyDefaults();
      }
    }
    final registered = _business.isGstRegistered;
    final taxed = source?.lines.any((l) => l.taxRate > 0) ?? false;
    // A document that already charged GST, and a return of one, keeps it.
    _gst = registered || (taxed && (spec.editId != null || spec.returnOfId != null));
    if (source != null) {
      final lines = source.lines.map(LineDraft.fromLine).toList();
      final back = spec.returnOfId == null ? const <String, double>{} : await returnedSoFar(repo, source.txn);
      _lines.addAll(back.isEmpty ? lines : linesToReturn(lines, back));
      _returnNote = back.isEmpty
          ? null
          : _lines.isEmpty
              ? 'Everything on $_sourceLabel was returned already.'
              : 'Part of $_sourceLabel was returned already. These are the quantities left.';
      if (!_gst) {
        for (final l in _lines) {
          l.taxRate = 0;
        }
      }
      if (_lines.isNotEmpty) _priceIncl = _lines.every((l) => l.priceIncludesTax);
    }
    final first = spec.itemId == null || _lines.isNotEmpty ? null : await ref.read(itemRepoProvider).byId(spec.itemId!);
    if (first != null) {
      _lines.add(_blank()..applyItem(first, salePrice: type.usesSalePrice, includesTax: _priceIncl, taxed: _gst));
      _lines.add(_blank());
    }
    if (_lines.isEmpty) _lines.addAll([_blank(), _blank()]);
    _showNotes = _notes.text.isNotEmpty;
    _showTerms = _terms.text.isNotEmpty;
    _baseline = jsonEncode(_state());
    if (mounted) setState(() => _loading = false);
  }

  /// Says that some goods of the source were returned before.
  String? _returnNote;

  void _readTransport(Txn t) {
    final tr = Transport.parse(t.category);
    _vehicle.text = tr.vehicle;
    _transporter.text = tr.transporter;
    _showTransport = tr.rows.isNotEmpty;
  }

  /// Whether a document without a customer or supplier opens as a cash one.
  /// An unpaid bill stays unpaid instead of turning into a paid one, and an
  /// estimate given to a name asks who to bill.
  bool _cashFrom(Txn t) => typeOf(t).isDraftLike
      ? false
      : type == TxnType.saleInvoice ||
          (type.canBeCash && (spec.returnOfId != null || (t.paid > 0 && t.paid >= t.total - 0.01)));

  void _applyPartyDefaults() {
    final p = _party;
    if (p == null) return;
    _placeOfSupply = p.stateCode.isNotEmpty ? p.stateCode : _business.stateCode;
    _applyPartyTerms();
  }

  /// Due date from the party's credit period, else the shop's usual term.
  void _applyPartyTerms() {
    final days = _party?.creditDays ?? 0;
    if (days != 0 && (type == TxnType.saleInvoice || type == TxnType.purchaseBill)) {
      _dueDate = days == dueOnReceipt ? dateOnly(_date) : dueDateFor(_date, days);
    } else if (spec.editId == null) {
      _dueDate = _defaultDue();
    }
  }

  /// Due date from the usual payment term in Settings, for sales.
  DateTime? _defaultDue() => type == TxnType.saleInvoice && _prefs.creditDays > 0
      ? dueDateFor(_date, _prefs.creditDays)
      : null;

  /// Moves extra charges into a line of their own, so GST can be charged on
  /// them at the rate of the goods they come with.
  void _chargesToLine() {
    final amount = parseAmount(_charges.text);
    if (amount <= 0) return;
    final byRate = <double, double>{};
    for (final l in _realLines) {
      byRate[l.taxRate] = (byRate[l.taxRate] ?? 0) + l.calc(_inter).taxable;
    }
    final rate = byRate.isEmpty ? 18.0 : byRate.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    setState(() {
      _lines
        ..removeWhere((l) => l.isBlank)
        ..add(LineDraft(
          name: 'Delivery and other charges',
          rate: amount,
          taxRate: rate > 0 ? rate : 18,
          priceIncludesTax: _priceIncl,
        ));
      _charges.clear();
    });
  }

  /// What the customer will owe with this sale, when it goes over their
  /// credit limit; null otherwise.
  double? _overLimit(BooksSnapshot? snap, double due) {
    final p = _party;
    if (snap == null || p == null || type != TxnType.saleInvoice || p.creditLimit <= 0 || due <= 0.009) return null;
    final o = _original;
    final counted = o != null && o.partyId == p.id && o.status == 'active' ? round2(o.total - o.paid) : 0.0;
    final after = round2((snap.partyBalance[p.id] ?? 0) - counted + due);
    return after > p.creditLimit + 0.009 ? after : null;
  }

  List<LineDraft> get _realLines => [for (final l in _lines) if (!l.isBlank) l];

  /// The lines as they are saved, with the whole-bill discount in them.
  List<LineDraft> get _billedLines =>
      withBillDiscount(_realLines, parseAmount(_billDisc.text), percent: _billDiscPct);

  DocTotals get _totals => totalsFor(_billedLines,
      interState: _inter, additionalCharges: parseAmount(_charges.text), roundOff: _roundOff);

  /// Rows of the totals block down to the tax, as on the PDF. Charges and
  /// round-off are boxes on the form.
  List<(String, String)> _summaryRows(DocTotals t) => totalRows(
        gst: _gst,
        interState: _inter,
        taxable: t.taxable,
        discountExTax: t.discountExTax,
        discountHasGst: _billedLines.any((l) => l.discountPercent > 0 && l.priceIncludesTax && l.taxRate > 0),
        cgst: t.cgst,
        sgst: t.sgst,
        igst: t.igst,
        charges: t.additionalCharges,
        roundOff: t.roundOff,
      ).takeWhile((r) => r.$1 != 'Additional charges' && r.$1 != 'Round off').toList();

  /// Where the whole-bill discount is taken off.
  String? get _billDiscountNote {
    if (parseAmount(_billDisc.text) <= 0) return null;
    final off = _billDiscPct
        ? '${inr(billDiscountAmount(_realLines, parseAmount(_billDisc.text), percent: true))} spread over the items'
        : 'Spread over the items';
    return !_gst ? off : '$off, taken off ${_priceIncl ? 'prices with GST' : 'before GST'}';
  }

  /// Label and amount under what was received: the balance, or what was
  /// paid beyond a total that was lowered later.
  (String, double) _balanceRow(double due) =>
      due < -0.009 ? ('Extra, kept as advance', -due) : ('Balance', due);

  double _paidFor(DocTotals totals) =>
      _hasPayment ? (_fullyPaid || _cash ? totals.total : parseAmount(_paid.text)) : 0.0;

  // ---------------------------------------------------------------- party

  Future<void> _usePartyId(int id) async {
    final p = await ref.read(partyRepoProvider).byId(id);
    if (!mounted || p == null) return;
    setState(() {
      _party = p;
      _partyText.text = p.name;
      _phone.text = p.phone;
      _applyPartyDefaults();
    });
  }

  void _partyTyped(String v) {
    setState(() {
      if (_party != null && v.trim() != _party!.name) {
        _party = null;
        _phone.clear();
        _placeOfSupply = _business.stateCode;
      }
    });
  }

  void _setCash(bool on) {
    setState(() {
      _cash = on;
      if (on) _fullyPaid = false;
    });
  }

  void _setPriceMode(bool incl) {
    var converted = false, kept = false;
    setState(() {
      _priceIncl = incl;
      for (final l in _lines) {
        if (l.taxRate > 0 && l.rate > 0 && l.priceIncludesTax != incl) {
          if (l.rateFromItem) {
            l.rate = convertPrice(l.rate, l.taxRate, from: l.priceIncludesTax, to: incl);
            converted = true;
          } else {
            kept = true;
          }
        }
        l.priceIncludesTax = incl;
      }
    });
    ref.read(settingsRepoProvider).set(_priceModeKey(type.side), incl ? '1' : '0').ignore();
    if (kept) {
      showSnack(
          context,
          '${converted ? 'Item prices were converted. ' : ''}Prices you typed keep their number'
          '${incl ? ' and now include GST' : ', with GST added on top'}.');
    }
  }

  // ---------------------------------------------------------------- files

  Future<void> _pickFiles({required bool images}) async {
    try {
      final picked = await BillAttachments.pick(images: images);
      if (picked.isNotEmpty && mounted) setState(() => _newFiles.addAll(picked));
    } catch (e) {
      if (mounted) showSnack(context, 'Could not add the file: $e');
    }
  }

  // ---------------------------------------------------------------- save

  /// Saves once however often it is tapped. A failure shows its reason and
  /// leaves the form as it was, ready to try again.
  Future<void> _save({bool share = false, bool andNew = false, bool print = false}) async {
    if (_inSave || _done) return;
    _inSave = true;
    try {
      await _checkAndSave(share: share, andNew: andNew, print: print);
    } catch (e) {
      if (mounted) showSnack(context, _done ? 'Saved, but something went wrong after it: $e' : 'Could not save: $e');
    } finally {
      _inSave = false;
      if (mounted && _saving) setState(() => _saving = false);
    }
  }

  /// A question with two ways to go on. Null when it was closed instead.
  Future<bool?> _choose({required String title, required String message, required String main, required String other}) =>
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(other)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(main)),
          ],
        ),
      );

  /// Another active bill from this supplier with the same bill number.
  Future<Txn?> _sameSupplierBill() async {
    String plain(String s) => s.replaceAll(RegExp(r'\s'), '').toLowerCase();
    final no = plain(_refNo.text);
    if (type != TxnType.purchaseBill || no.isEmpty || _party == null) return null;
    final bills = await ref.read(txnRepoProvider).byType(TxnType.purchaseBill);
    return bills
        .where((t) => t.id != _originalId && isActive(t) && t.partyId == _party!.id && plain(t.refNo) == no)
        .firstOrNull;
  }

  /// The invoice or bill this note returns goods of.
  Future<Txn?> _returnSource() async {
    final sourceType = returnSourceType(type);
    if (sourceType == null) return null;
    final repo = ref.read(txnRepoProvider);
    final id = spec.returnOfId;
    if (id != null) {
      final doc = (await repo.load(id))?.txn;
      if (doc != null && doc.partyId == _party?.id && docNumber(doc) == _refNo.text.trim()) return doc;
    }
    return returnSourceOf(await repo.byType(sourceType), noteType: type, refNo: _refNo.text, partyId: _party?.id);
  }

  /// Links a note to the invoice or bill it returns, so it settles that one
  /// first. Null leaves the links of an edited note as they are.
  Future<List<SettleLink>?> _returnLink(double open) async {
    if (returnSourceType(type) == null) return null;
    final was = _original;
    if (spec.editId != null && was != null && was.refNo == _refNo.text.trim() && was.partyId == _party?.id) return null;
    final source = await _returnSource();
    if (source == null) return const [];
    final due = ref.read(snapshotProvider).value?.dues[source.id] ?? 0;
    return [(docId: source.id, amount: open < due ? open : due)];
  }

  /// Lines that return more than was sold or bought, in plain words.
  Future<List<String>> _overReturned(List<LineDraft> lines) async {
    final repo = ref.read(txnRepoProvider);
    final source = await _returnSource();
    final doc = source == null ? null : await repo.load(source.id);
    if (doc == null) return const [];
    return returnedTooMuch(
      doc.lines.map(LineDraft.fromLine).toList(),
      await returnedSoFar(repo, source!, except: _originalId),
      lines,
      purchase: type == TxnType.purchaseReturn,
    );
  }

  /// Leaves [order] open with only the lines still to come.
  Future<void> _keepOrderOpen(TxnRepo repo, Txn order, List<LineDraft> rest) {
    // Its charges went on the bill.
    final t = totalsFor(rest, interState: order.interState, roundOff: order.roundOff != 0 || _prefs.roundOff);
    return repo.save(
      order.toCompanion(false).copyWith(
            gross: Value(t.gross),
            discount: Value(t.discount),
            taxable: Value(t.taxable),
            cgst: Value(t.cgst),
            sgst: Value(t.sgst),
            igst: Value(t.igst),
            additionalCharges: const Value(0),
            roundOff: Value(t.roundOff),
            total: Value(t.total),
          ),
      [for (final l in rest) l.toCompanion(order.interState)],
    );
  }

  Future<void> _checkAndSave({required bool share, required bool andNew, required bool print}) async {
    final typed = _partyText.text.trim();
    if (_party == null && typed.isNotEmpty) {
      // A name typed in full that matches a party picks that party.
      final snap = ref.read(snapshotProvider).value;
      final match = snap?.parties.where((p) => p.name.toLowerCase() == typed.toLowerCase()).firstOrNull;
      if (match != null) await _usePartyId(match.id);
    }
    if (!mounted) return;
    if (type.needsParty && _party == null && !_partyOptional && !_nameOnly) {
      showSnack(
          context,
          typed.isEmpty
              ? 'Select a ${type.partyRole.toLowerCase()} first'
              : 'Pick "$typed" from the list, or add them as a new ${type.partyRole.toLowerCase()}');
      return;
    }
    final lines = _realLines;
    for (final l in lines) {
      if (l.name.trim().isEmpty) {
        showSnack(context, 'Row ${_lines.indexOf(l) + 1} needs an item name');
        return;
      }
    }
    if (lines.isEmpty) {
      showSnack(context, 'Add at least one item');
      return;
    }
    if (!_numberOk) {
      showSnack(context, 'End the ${_numberLabel.replaceAll(' No.', '').toLowerCase()} number with a number above 0');
      return;
    }
    final repo = ref.read(txnRepoProvider);
    final totals = _totals;
    var paid = _paidFor(totals);
    final free = [for (final l in lines) if (l.qty <= 0 || l.rate <= 0) l];
    if (free.isNotEmpty && type != TxnType.deliveryChallan) {
      final go = await confirmDialog(context,
          title: free.length == 1 ? 'Nothing charged for an item' : 'Nothing charged for ${free.length} items',
          message: '${[
            for (final l in free.take(5)) '${l.name}: ${l.qty <= 0 ? 'quantity is 0' : 'price is ₹0'}',
            if (free.length > 5) 'and ${free.length - 5} more',
          ].join('\n')}\n\nSave it like this?',
          confirm: 'Save anyway',
          destructive: false);
      if (!go || !mounted) return;
    }
    if (paid > totals.total + 0.009) {
      // Money already in the books stays unless the user says otherwise.
      if (_original == null || _party == null || paid > _original!.paid + 0.009) {
        showSnack(context, '${type.paidLabel} amount is more than the total');
        return;
      }
      final extra = inr(round2(paid - totals.total));
      final keep = await _choose(
        title: '${type.paidLabel} is more than the new total',
        message: '${inr(paid)} was ${type.paidLabel.toLowerCase()}, and the total is now ${inr(totals.total)}. '
            'Keep it, and the extra $extra stays as an advance on ${_party!.name}\'s account. '
            'Or lower it to ${inr(totals.total)} if the money was given back.',
        main: 'Keep ${inr(paid)}',
        other: 'Lower to ${inr(totals.total)}',
      );
      if (keep == null || !mounted) return;
      if (!keep) {
        paid = totals.total;
        setState(() => _paid.text = numInput(paid));
      }
    }
    final over = await _overReturned(lines);
    if (!mounted) return;
    if (over.isNotEmpty) {
      final go = await confirmDialog(context,
          title: type == TxnType.saleReturn ? 'More than was sold' : 'More than was bought',
          message: '${over.join('\n')}\n\nSave it like this?',
          confirm: 'Save anyway',
          destructive: false);
      if (!go || !mounted) return;
    }
    final same = await _sameSupplierBill();
    if (!mounted) return;
    if (same != null) {
      final go = await confirmDialog(context,
          title: 'This bill may be entered already',
          message: 'Bill ${same.refNo} from ${_party!.name} is ${docNumber(same)}, '
              '${dateFmt(same.date)}, ${inr(same.total)}. Save this one too?',
          confirm: 'Save anyway',
          destructive: false);
      if (!go || !mounted) return;
    }
    if (!await confirmFiled(context, ref, type, [_date, ?_original?.date],
        doing: 'Saving this', confirm: 'Save anyway')) {
      return;
    }
    if (!mounted) return;
    final owes = _overLimit(ref.read(snapshotProvider).value, round2(totals.total - paid));
    if (owes != null) {
      final go = await confirmDialog(context,
          title: 'Over the credit limit',
          message: '${_party!.name} will owe you ${inr(owes)}. '
              'You set their limit to ${inr(_party!.creditLimit)}.',
          confirm: 'Save anyway',
          destructive: false);
      if (!go || !mounted) return;
    }
    if (await repo.numberTaken(type, _prefix, _number, exceptId: _originalId)) {
      final (prefix, number) = await repo.nextDocNumber(type, _basePrefix);
      if (!mounted) return;
      final next = await _choose(
        title: 'Number already used',
        message: '$_prefix$_number is on another ${type.shortLabel.toLowerCase()}. '
            '$prefix$number is the next free number.',
        main: 'Use $prefix$number',
        other: 'Keep $_prefix$_number',
      );
      if (next == null || !mounted) return;
      if (next) {
        setState(() => _useNumber((prefix, number)));
      }
    }
    // Stock warning for documents that take stock out.
    if (type.stockSign < 0 && _prefs.lowStockWarning && mounted) {
      final snap = await ref.read(snapshotProvider.future);
      final previous = <int, double>{};
      // What this document took out already, and what the challan it is made
      // from did: that one stops counting when this is saved.
      for (final id in [if (_original?.status == 'active') ?_originalId, ?spec.convertFromId]) {
        final old = await repo.load(id);
        if (old == null || old.type.stockSign >= 0 || !isActive(old.txn)) continue;
        for (final l in old.lines) {
          if (l.itemId != null) previous[l.itemId!] = (previous[l.itemId!] ?? 0) + l.stockQty;
        }
      }
      final short = <String>[];
      final need = <int, double>{};
      for (final l in lines) {
        if (l.itemId != null) need[l.itemId!] = (need[l.itemId!] ?? 0) + l.stockQty;
      }
      for (final e in need.entries) {
        final item = snap.itemById[e.key];
        if (item == null || item.itemType == 'service') continue;
        final available = (snap.stock[e.key] ?? 0) + (previous[e.key] ?? 0);
        if (e.value > available + 1e-9) short.add('${item.name} (in stock ${qtyFmt(available)})');
      }
      if (short.isNotEmpty && mounted) {
        final go = await confirmDialog(context,
            title: 'Not enough stock',
            message: '${short.join('\n')}\n\nStock will go negative. Save anyway?',
            confirm: 'Save anyway',
            destructive: false);
        if (!go) return;
      }
    }
    if (!mounted) return;
    // An order that came in part can stay open for the rest.
    TxnWithLines? order;
    var rest = const <LineDraft>[];
    if (type == TxnType.purchaseBill && spec.convertFromId != null) {
      order = await repo.load(spec.convertFromId!);
      if (order != null && order.type == TxnType.purchaseOrder) {
        final got = <String, double>{};
        for (final l in lines) {
          got.update(returnKey(l.itemId, l.name), (v) => v + l.stockQty, ifAbsent: () => l.stockQty);
        }
        rest = linesToReturn(order.lines.map(LineDraft.fromLine).toList(), got);
      }
      if (!mounted) return;
      if (rest.isNotEmpty) {
        final open = await _choose(
          title: 'Keep the order open for the rest?',
          message: 'Still to come on ${docNumber(order!.txn)}:\n'
              '${[for (final l in rest) '${l.name}: ${qtyFmt(l.qty)} ${l.unit}'.trim()].join('\n')}',
          main: 'Keep it open',
          other: 'Close the order',
        );
        if (open == null || !mounted) return;
        if (!open) rest = const [];
      }
    }
    setState(() => _saving = true);
    final transport = Transport(vehicle: _vehicle.text.trim(), transporter: _transporter.text.trim()).toString();
    // Other text an old document has in this column stays.
    final keepCategory = !hasTransport(type) ||
        (transport.isEmpty && Transport.parse(_original?.category ?? '').rows.isEmpty);
    final companion = docCompanion(
      id: _originalId,
      type: type,
      prefix: _prefix,
      number: _number,
      refNo: _refNo.text.trim(),
      date: _date,
      dueDate: _hasDueDate ? _dueDate : null,
      party: _party,
      partyName: _party != null ? '' : (typed.isEmpty ? type.cashName : typed),
      partyPhone: _party != null ? '' : _phone.text.trim(),
      placeOfSupply: _placeOfSupply,
      interState: _inter,
      totals: totals,
      paid: paid,
      accountId: _accountId,
      paymentMode: _mode,
      notes: _notes.text.trim(),
      terms: _terms.text.trim(),
      category: keepCategory ? null : transport,
    );
    final billed = [for (final l in _billedLines) l.toCompanion(_inter)];
    final link = await _returnLink(round2(totals.total - paid));
    final id = rest.isEmpty
        ? await repo.save(companion, billed, convertedFromId: spec.convertFromId, settles: link)
        : await ref.read(databaseProvider).transaction(() async {
            final id = await repo.save(companion, billed);
            await _keepOrderOpen(repo, order!.txn, rest);
            return id;
          });
    _dropDraft();
    // Images and documents picked in the form.
    if (BillAttachments.supported && (_newFiles.isNotEmpty || _dropFiles.isNotEmpty)) {
      try {
        for (final f in _dropFiles) {
          await BillAttachments.remove(f);
        }
        for (final f in _newFiles) {
          await ref.read(billFilesProvider).add(id, f.name, f.bytes);
        }
        refreshAttachments(ref);
      } catch (e) {
        if (mounted) showSnack(context, 'Saved, but a file could not be attached: $e');
      }
    }
    if (!mounted) return;
    if (type == TxnType.purchaseBill) await offerPriceUpdates(context, ref, id);
    if (!mounted) return;
    if (share || print) {
      try {
        final doc = await repo.load(id);
        if (doc != null) await (print ? printDoc(ref, doc) : shareDocPdf(ref, doc));
      } catch (e) {
        if (mounted) showSnack(context, 'Saved, but could not ${print ? 'print' : 'share'}: $e');
      }
    }
    if (!mounted) return;
    final label = '${type.shortLabel} $_prefix$_number';
    if (spec.editId == null && widget.onSaved(id, label, andNew: andNew)) return;
    if (!mounted) return;
    if (spec.editId != null) {
      Navigator.pop(context);
      showSnack(context, '$label saved');
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => TxnDetailScreen(txnId: id, justSaved: !share && !print)),
      );
      if (share || print) showSnack(context, '$label saved');
    }
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(formTitle(type))),
        body: const Padding(padding: EdgeInsets.all(Space.lg), child: SkeletonList(count: 4)),
      );
    }
    final snap = ref.watch(snapshotProvider).value;
    final recent = ref.watch(recentItemsProvider(type.side)).value ?? const <int>[];
    final totals = _totals;
    final paid = _paidFor(totals);

    final items = <Item>[];
    if (snap != null) {
      items.addAll([for (final id in recent) ?snap.itemById[id]]);
      items.addAll(snap.items.where((i) => !recent.contains(i.id)));
    }

    final badge = spec.editId != null
        ? 'Editing $_prefix$_number'
        : spec.convertFromId != null
            ? 'From $_sourceLabel'
            : spec.returnOfId != null
                ? 'Return of $_sourceLabel'
                : spec.convertFromIdForCopy != null
                    ? 'Copy of $_sourceLabel'
                    : null;

    if (MediaQuery.sizeOf(context).width < docWideBreakpoint) {
      return _phoneForm(context, snap: snap, items: items, totals: totals, paid: paid, badge: badge);
    }

    final due = round2(totals.total - paid);
    final count = _realLines.length;
    return DocFrame(
      title: formTitle(type),
      type: type,
      tabs: widget.tabs,
      onSave: () => _save(),
      onSaveNew: spec.editId == null ? () => _save(andNew: true) : null,
      onSavePrint: () => _save(print: true),
      toggle: _hasPayment ? CreditCashToggle(cash: _cash, onChanged: _setCash) : null,
      trailing: [
        if (badge != null) ...[Badge2(badge, color: colorFor(type)), const SizedBox(width: Space.md)],
      ],
      bottomBar: DocActionBar(
        total: totals.total,
        caption: !_hasPayment || count == 0
            ? '$count ${count == 1 ? 'item' : 'items'}'
            : due.abs() > 0.009
                ? '${_balanceRow(due).$1} ${inr(_balanceRow(due).$2)}'
                : 'Fully ${type.paidLabel.toLowerCase()}',
        captionColor: _hasPayment && count > 0 && due > 0.009 ? AppColors.negative : null,
        saving: _saving,
        onSave: () => _save(),
        onShare: () => _save(share: true),
        onSaveNew: spec.editId == null ? () => _save(andNew: true) : null,
        onSavePrint: () => _save(print: true),
      ),
      children: [
        _unsaved(const EdgeInsets.only(bottom: Space.lg)),
        if (_returnNote != null) ...[
          _InfoNote(_returnNote!, key: const Key('return-note')),
          const SizedBox(height: Space.md),
        ],
        DocTopSection(left: _partyBlock(context, snap), right: _metaRows(context)),
        const SizedBox(height: Space.lg),
        LinesEditor(
          type: type,
          lines: _lines,
          interState: _inter,
          priceIncludesTax: _priceIncl,
          onPriceMode: _setPriceMode,
          focus: _linesFocus,
          onFinished: _hasPayment && !_cash && !_fullyPaid ? _paidFocus.requestFocus : null,
          onChanged: () => setState(() {}),
          items: items,
          stock: snap?.stock ?? const {},
          gst: _gst,
          pastRates: _party == null
              ? null
              : (itemId) => lastRates(ref.read(databaseProvider),
                  itemId: itemId, partyId: _party!.id, side: type.side),
          onNewItem: (name) async {
            final id = await openNewItem(context, name: name);
            if (id is! int) return null;
            return ref.read(itemRepoProvider).byId(id);
          },
        ),
        const SizedBox(height: Space.lg),
        DocBottomSection(addOns: _addOns(context), totals: _totalsBlock(context, snap, totals, paid)),
      ],
    );
  }

  /// Offers unsaved documents of this kind while this one is still empty.
  Widget _unsaved(EdgeInsets padding) => !spec.isPlainNew || spec.draftId != null || _dirty
      ? const SizedBox.shrink()
      : UnsavedDocs(type: type, padding: padding, onContinue: (d) => widget.onContinueDraft(d.id));

  /// "Owes ₹x of a ₹y limit" once this sale goes over it.
  Widget? _limitNote(BuildContext context, double? over) => over == null
      ? null
      : Row(key: const Key('over-limit'), mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.warning),
          const SizedBox(width: 6),
          Flexible(
            child: Text('Will owe ${inr(over)}, over the ${inr(_party!.creditLimit)} limit',
                style: context.tt.bodySmall?.copyWith(color: AppColors.warning, fontWeight: FontWeight.w600)),
          ),
        ]);

  Widget _partyBlock(BuildContext context, BooksSnapshot? snap) {
    final role = type.partyRole;
    final balance = _party == null ? null : snap?.partyBalance[_party!.id];
    final recentIds = snap == null ? const <int>[] : recentPartyIds(snap.txns, type.side, limit: 6);
    final parties = snap == null
        ? const <Party>[]
        : [
            for (final id in recentIds) ?snap.partyById[id],
            ...snap.parties.where((p) => !recentIds.contains(p.id)),
          ];
    final party = PartyField(
      label: _partyOptional ? (type.side == TxnSide.sale ? 'Billing name' : 'Supplier name (optional)') : '$role *',
      controller: _partyText,
      parties: parties,
      balances: snap?.partyBalance ?? const {},
      side: type.side,
      selected: _party,
      onTyped: _partyTyped,
      onPicked: (p) => _usePartyId(p.id),
      onAdded: _usePartyId,
      onDone: _linesFocus.first,
      optional: _partyOptional,
      autofocus: _hasKeyboard && spec.isPlainNew && _party == null,
    );
    final phone = TextField(
      key: const Key('party-phone'),
      controller: _phone,
      readOnly: _party != null,
      // Tab passes by the phone of a saved party, which can't be changed here.
      canRequestFocus: _party == null,
      onSubmitted: (_) => _linesFocus.first(),
      keyboardType: TextInputType.phone,
      decoration: boxDecoration(context, 'Phone No.'),
    );
    final info = <String>[
      if (_party != null && (_gst || _party!.gstin.isNotEmpty))
        _party!.gstin.isNotEmpty ? 'GSTIN ${_party!.gstin}' : 'Unregistered',
      if (_party != null && _party!.billingAddress.isNotEmpty) _party!.billingAddress.replaceAll('\n', ', '),
      if (_party == null && _partyOptional) '${type.cashName}: no ${role.toLowerCase()} account needed',
      if (_nameOnly) 'Name only. Pick or add a ${role.toLowerCase()} to keep an account.',
    ];
    final hasBalance = balance != null && balance.abs() > 0.009;
    final totals = _totals;
    final limit = _limitNote(context, _overLimit(snap, round2(totals.total - _paidFor(totals))));
    return LayoutBuilder(builder: (context, c) {
      final row = c.maxWidth >= 520;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (row)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: (c.maxWidth * 0.55).clamp(260.0, 380.0), child: party),
                const SizedBox(width: Space.md),
                SizedBox(width: (c.maxWidth * 0.35).clamp(160.0, 220.0), child: phone),
              ],
            )
          else ...[
            party,
            const SizedBox(height: Space.md),
            phone,
          ],
          if (info.isNotEmpty || hasBalance || limit != null) ...[
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.md,
              runSpacing: Space.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (info.isNotEmpty)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: c.maxWidth),
                    child: Text(info.join(', '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
                  ),
                if (hasBalance) BalanceText(balance, showLabel: true, align: CrossAxisAlignment.start),
                ?limit,
              ],
            ),
          ],
        ],
      );
    });
  }

  String get _numberLabel => switch (type) {
        TxnType.saleInvoice => 'Invoice No.',
        TxnType.estimate => 'Estimate No.',
        TxnType.deliveryChallan => 'Challan No.',
        TxnType.saleReturn => 'Return No.',
        TxnType.purchaseBill => 'Bill No.',
        TxnType.purchaseOrder => 'Order No.',
        TxnType.purchaseReturn => 'Return No.',
        _ => 'Number',
      };

  String get _refLabel => switch (type) {
        TxnType.purchaseBill => 'Supplier Bill No.',
        TxnType.saleReturn || TxnType.purchaseReturn => 'Against No.',
        TxnType.saleInvoice => 'PO / Ref. No.',
        _ => 'Reference No.',
      };

  List<Widget> _metaRows(BuildContext context) {
    final state = stateName(_placeOfSupply);
    return [
      MetaRow(
        label: _numberLabel,
        child: DocNumberField(
          prefix: _prefix,
          number: _number,
          onValid: (ok) {
            _numberOk = ok;
            _numberTyped = true;
          },
          onChanged: (p, n) {
            _prefix = p;
            _number = n;
          },
        ),
      ),
      MetaRow(
        label: type == TxnType.saleInvoice ? 'Invoice Date' : 'Date',
        child: MetaDate(
          value: _date,
          onChanged: (d) => setState(() {
            final old = _date;
            _date = d;
            if (_dueDate != null) _dueDate = _dueDate!.add(_date.difference(old));
          }),
        ),
      ),
      if (_hasDueDate)
        MetaRow(
          label: type == TxnType.estimate ? 'Valid Till' : 'Due Date',
          child: MetaDate(
            value: _dueDate,
            placeholder: 'None',
            onClear: () => setState(() => _dueDate = null),
            onChanged: (d) => setState(() => _dueDate = d),
          ),
        ),
      if (type != TxnType.estimate)
        MetaRow(
          label: _refLabel,
          child: MetaText(controller: _refNo, hint: 'Optional', fieldKey: const Key('ref-no')),
        ),
      if (_gst) MetaRow(
        label: 'State of Supply',
        child: MetaPicker(
          text: state.isEmpty ? null : '$state, ${_inter ? 'IGST' : 'CGST + SGST'}',
          onTap: () async {
            final s = await pickState(context, current: _placeOfSupply);
            if (s != null) setState(() => _placeOfSupply = s.code);
          },
        ),
      ),
    ];
  }

  List<Widget> _addOns(BuildContext context) {
    final kept = _oldFiles.where((f) => !_dropFiles.contains(f)).toList();
    return [
      AddOnSection(
        label: 'Add terms and conditions',
        icon: Icons.format_list_bulleted_rounded,
        open: _showTerms,
        onOpen: () => setState(() => _showTerms = true),
        child: TextField(
          controller: _terms,
          minLines: 2,
          maxLines: 6,
          decoration: boxDecoration(context, 'Terms and conditions'),
        ),
      ),
      AddOnSection(
        label: 'Add description',
        icon: Icons.notes_rounded,
        open: _showNotes,
        onOpen: () => setState(() => _showNotes = true),
        child: TextField(
          key: const Key('doc-notes'),
          controller: _notes,
          minLines: 2,
          maxLines: 4,
          decoration: boxDecoration(context, 'Description (printed on the document)'),
        ),
      ),
      if (hasTransport(type))
        AddOnSection(
          label: 'Add vehicle and transporter',
          icon: Icons.local_shipping_outlined,
          open: _showTransport,
          onOpen: () => setState(() => _showTransport = true),
          child: Row(children: [
            Expanded(
              child: TextField(
                key: const Key('vehicle'),
                controller: _vehicle,
                textCapitalization: TextCapitalization.characters,
                decoration: boxDecoration(context, 'Vehicle number'),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: TextField(
                key: const Key('transporter'),
                controller: _transporter,
                decoration: boxDecoration(context, 'Transporter'),
              ),
            ),
          ]),
        ),
      if (BillAttachments.supported)
        Wrap(
          spacing: Space.md,
          runSpacing: Space.md,
          children: [
            AddOnSection(
              label: 'Add image',
              icon: Icons.add_a_photo_outlined,
              open: false,
              onOpen: () => _pickFiles(images: true),
              child: const SizedBox.shrink(),
            ),
            AddOnSection(
              label: 'Add document',
              icon: Icons.description_outlined,
              open: false,
              onOpen: () => _pickFiles(images: false),
              child: const SizedBox.shrink(),
            ),
          ],
        ),
      if (_newFiles.isNotEmpty || kept.isNotEmpty)
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final f in kept)
              InputChip(
                avatar: Icon(BillAttachments.isImage(f) ? Icons.image_outlined : Icons.picture_as_pdf_outlined,
                    size: 18),
                label: Text(BillAttachments.displayName(f)),
                onDeleted: () async {
                  if (await confirmRemoveFile(context) && mounted) setState(() => _dropFiles.add(f));
                },
              ),
            for (final f in _newFiles)
              InputChip(
                avatar: Icon(
                    f.name.toLowerCase().endsWith('.pdf') ? Icons.picture_as_pdf_outlined : Icons.image_outlined,
                    size: 18),
                label: Text(f.name),
                onDeleted: () => setState(() => _newFiles.remove(f)),
              ),
          ],
        ),
    ];
  }

  /// Rupees or percent for the whole-bill discount.
  Widget _discountUnit(BuildContext context) => SegmentedButton<bool>(
        key: const Key('bill-discount-unit'),
        showSelectedIcon: false,
        style: MediaQuery.sizeOf(context).width < docWideBreakpoint
            ? null
            : const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: const [
          ButtonSegment(value: false, label: Text('₹'), tooltip: 'Discount in rupees'),
          ButtonSegment(value: true, label: Text('%'), tooltip: 'Discount in percent'),
        ],
        selected: {_billDiscPct},
        onSelectionChanged: (s) => setState(() => _billDiscPct = s.first),
      );

  Widget _totalsBlock(BuildContext context, BooksSnapshot? snap, DocTotals totals, double paid) {
    final accounts = snap?.accounts ?? const <Account>[];
    final account = accounts.where((a) => a.id == _accountId).firstOrNull;
    final due = round2(totals.total - paid);
    final small = context.tt.bodyMedium;
    final muted = small?.copyWith(color: context.cs.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value) in _summaryRows(totals)) TotalLine(label, value),
        const SizedBox(height: Space.xs),
        Row(
          children: [
            Expanded(child: Text('Discount on the bill', style: muted)),
            _discountUnit(context),
            const SizedBox(width: Space.sm),
            SizedBox(
              width: 80,
              child: TextField(
                key: const Key('bill-discount'),
                controller: _billDisc,
                textAlign: TextAlign.right,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: amountFormatters,
                decoration: metaDecoration(context, hint: '0'),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        if (_billDiscountNote != null)
          Text(_billDiscountNote!, style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
        Row(
          children: [
            Expanded(child: Text('Additional charges', style: muted)),
            SizedBox(
              width: 120,
              child: TextField(
                key: const Key('charges'),
                controller: _charges,
                textAlign: TextAlign.right,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: metaDecoration(context, hint: '0'),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        if (_gst && parseAmount(_charges.text) > 0)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('charges-gst'),
              onPressed: _chargesToLine,
              child: const Text('Charge GST on this'),
            ),
          ),
        Row(
          children: [
            Checkbox(
              key: const Key('round-off'),
              value: _roundOff,
              onChanged: (v) => setState(() => _roundOff = v ?? false),
              visualDensity: VisualDensity.compact,
            ),
            Expanded(child: Text('Round off', style: small)),
            Text(totals.roundOff == 0 ? '0' : numInput(totals.roundOff),
                style: muted?.copyWith(fontFeatures: tabular)),
          ],
        ),
        const Divider(height: Space.lg),
        TotalLine('Total', inr(totals.total), strong: true),
        if (_hasPayment) ...[
          const SizedBox(height: Space.sm),
          Row(
            children: [
              Checkbox(
                key: const Key('paid-full'),
                value: _cash || _fullyPaid,
                onChanged: _cash
                    ? null
                    : (v) => setState(() {
                          _fullyPaid = v ?? false;
                          _paid.text = _fullyPaid ? numInput(totals.total) : '';
                        }),
                visualDensity: VisualDensity.compact,
              ),
              Expanded(child: Text(type.paidLabel, style: small?.copyWith(fontWeight: FontWeight.w600))),
              SizedBox(
                width: 140,
                child: _cash || _fullyPaid
                    ? Align(
                        alignment: Alignment.centerRight,
                        child: Text(inr(paid), style: small?.copyWith(fontFeatures: tabular)),
                      )
                    : TextField(
                        key: const Key('paid-amount'),
                        controller: _paid,
                        focusNode: _paidFocus,
                        textAlign: TextAlign.right,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: metaDecoration(context, hint: '0'),
                        onChanged: (_) => setState(() {}),
                      ),
              ),
            ],
          ),
          TotalLine(_balanceRow(due).$1, inr(_balanceRow(due).$2), color: due > 0.009 ? AppColors.negative : AppColors.positive),
          if (paid > 0 && accounts.isNotEmpty) ...[
            const SizedBox(height: Space.sm),
            Row(
              children: [
                Expanded(child: Text(type.accountLabel, style: muted)),
                SizedBox(
                  width: 180,
                  child: SmallDropdown<int>(
                    key: const Key('payment-account'),
                    value: account?.id ?? accounts.first.id,
                    items: [for (final a in accounts) a.id],
                    labelOf: (id) => accounts.firstWhere((a) => a.id == id).name,
                    onChanged: (id) => setState(() {
                      _accountId = id;
                      final a = accounts.firstWhere((a) => a.id == id);
                      if (a.kind == 'cash') {
                        _mode = 'Cash';
                      } else if (_mode == 'Cash') {
                        _mode = 'UPI';
                      }
                    }),
                  ),
                ),
              ],
            ),
            if (account != null && account.kind != 'cash')
              Row(
                children: [
                  Expanded(child: Text('Mode', style: muted)),
                  SizedBox(
                    width: 180,
                    child: SmallDropdown<String>(
                      value: _mode,
                      items: [for (final m in paymentModes) if (m != 'Cash') m],
                      labelOf: (m) => m,
                      onChanged: (m) => setState(() => _mode = m),
                    ),
                  ),
                ],
              ),
          ],
        ],
      ],
    );
  }
}
