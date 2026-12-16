import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gstin.dart';
import '../../core/indian_states.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import 'money_kit.dart';

/// Add or edit a customer or supplier. Pops with the saved party id.
/// Essentials first; balance, credit and addresses below. Ctrl S saves.
class PartyFormScreen extends ConsumerStatefulWidget {
  const PartyFormScreen({super.key, this.party, this.defaultType = 'customer', this.initialName});

  final Party? party;
  final String defaultType;
  final String? initialName;

  @override
  ConsumerState<PartyFormScreen> createState() => _PartyFormScreenState();
}

class _PartyFormScreenState extends ConsumerState<PartyFormScreen> {
  final _form = GlobalKey<FormState>();
  final _nameFocus = FocusNode();
  late final TextEditingController _name, _phone, _email, _gstin, _billing, _shipping,
      _opening, _creditLimit, _creditDays;
  late String _type;
  late String _stateCode;
  late bool _toReceive;
  late DateTime _openingDate;
  bool _sameShipping = true;
  bool _stateFromGstin = false;
  bool _saving = false;
  late bool _moreOpen;

  static const _dayPresets = [0, 7, 15, 30, 45, 60];

  bool get _editing => widget.party != null;

  @override
  void initState() {
    super.initState();
    final p = widget.party;
    _name = TextEditingController(text: p?.name ?? widget.initialName ?? '');
    _phone = TextEditingController(text: p?.phone ?? '');
    _email = TextEditingController(text: p?.email ?? '');
    _gstin = TextEditingController(text: p?.gstin ?? '');
    _billing = TextEditingController(text: p?.billingAddress ?? '');
    _shipping = TextEditingController(text: p?.shippingAddress ?? '');
    final ob = p?.openingBalance ?? 0;
    _opening = TextEditingController(text: ob == 0 ? '' : numInput(ob.abs()));
    _creditLimit = TextEditingController(text: (p?.creditLimit ?? 0) == 0 ? '' : numInput(p!.creditLimit));
    _creditDays = TextEditingController(text: (p?.creditDays ?? 0) == 0 ? '' : '${p!.creditDays}');
    _type = p?.partyType ?? widget.defaultType;
    _stateCode = p?.stateCode ?? '';
    _toReceive = ob > 0 || (ob == 0 && _type != 'supplier');
    _openingDate = p?.openingDate ?? DateTime.now();
    _sameShipping = (p?.shippingAddress ?? '').isEmpty;
    _moreOpen = p != null && (p.email.isNotEmpty || p.billingAddress.isNotEmpty || p.shippingAddress.isNotEmpty);
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _gstin, _billing, _shipping, _opening, _creditLimit, _creditDays]) {
      c.dispose();
    }
    _nameFocus.dispose();
    super.dispose();
  }

  Future<int?> _persist() async {
    if (_saving || !_form.currentState!.validate()) return null;
    setState(() => _saving = true);
    final ob = parseAmount(_opening.text);
    final c = PartiesCompanion(
      id: widget.party == null ? const Value.absent() : Value(widget.party!.id),
      name: Value(_name.text.trim()),
      partyType: Value(_type),
      phone: Value(_phone.text.trim()),
      email: Value(_email.text.trim()),
      gstin: Value(Gstin.normalize(_gstin.text)),
      stateCode: Value(_stateCode),
      billingAddress: Value(_billing.text.trim()),
      shippingAddress: Value(_sameShipping ? '' : _shipping.text.trim()),
      openingBalance: Value(_toReceive ? ob : -ob),
      openingDate: Value(_openingDate),
      creditLimit: Value(parseAmount(_creditLimit.text)),
      creditDays: Value(int.tryParse(_creditDays.text.trim()) ?? 0),
    );
    try {
      return await ref.read(partyRepoProvider).save(c);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    final id = await _persist();
    if (id != null && mounted) Navigator.pop(context, id);
  }

  Future<void> _saveAndNew() async {
    final name = _name.text.trim();
    final id = await _persist();
    if (id == null || !mounted) return;
    for (final c in [_name, _phone, _email, _gstin, _billing, _shipping, _opening, _creditLimit, _creditDays]) {
      c.clear();
    }
    setState(() {
      _stateCode = '';
      _stateFromGstin = false;
      _sameShipping = true;
      _toReceive = _type != 'supplier';
      _openingDate = DateTime.now();
    });
    _form.currentState?.reset();
    _nameFocus.requestFocus();
    showSnack(context, '$name saved. Add the next one.');
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final body = Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.xxxl),
        children: [
          _typePicker(),
          const SizedBox(height: Space.lg),
          _essentials(),
          const SizedBox(height: Space.lg),
          _balance(),
          const SizedBox(height: Space.lg),
          _more(),
        ],
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
      },
      child: Scaffold(
        appBar: AppBar(title: Text(_editing ? 'Edit party' : 'New party')),
        body: wide
            ? Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: body),
              )
            : body,
        bottomNavigationBar: StickyActionBar(
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Row(children: [
                if (!_editing) ...[
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: _saving ? null : _saveAndNew,
                      child: const Text('Save & add another'),
                    ),
                  ),
                  const SizedBox(width: Space.md),
                ],
                Expanded(
                  child: GradientButton(
                    label: _editing ? 'Save changes' : 'Save party',
                    icon: Icons.check_rounded,
                    expand: true,
                    onPressed: _saving ? null : _save,
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _typePicker() {
    Widget card(String value, IconData icon, String title, String caption) {
      final sel = _type == value;
      final c = context.cs.primary;
      return Expanded(
        child: Pressable(
          onTap: () => setState(() {
            _type = value;
            if (!_editing && parseAmount(_opening.text) == 0) _toReceive = value != 'supplier';
          }),
          child: AnimatedContainer(
            duration: Motion.fast,
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(
              color: sel ? c.withValues(alpha: context.isDark ? 0.22 : 0.08) : context.panel,
              borderRadius: BorderRadius.circular(Radii.lg),
              border: Border.all(color: sel ? c : context.line, width: sel ? 1.6 : 1),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, color: sel ? c : context.cs.onSurfaceVariant, size: 22),
                const Spacer(),
                AnimatedOpacity(
                  duration: Motion.fast,
                  opacity: sel ? 1 : 0,
                  child: Icon(Icons.check_circle_rounded, color: c, size: 18),
                ),
              ]),
              const SizedBox(height: Space.sm),
              Text(title, style: context.tt.titleSmall?.copyWith(color: sel ? c : null)),
              Text(caption, style: context.tt.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
        ),
      );
    }

    return Row(children: [
      card('customer', Icons.person_rounded, 'Customer', 'You sell to them'),
      const SizedBox(width: Space.sm),
      card('supplier', Icons.local_shipping_rounded, 'Supplier', 'You buy from them'),
      const SizedBox(width: Space.sm),
      card('both', Icons.sync_alt_rounded, 'Both', 'Buy and sell'),
    ]);
  }

  Widget _essentials() {
    final g = Gstin.normalize(_gstin.text);
    final gValid = g.length == 15 && Gstin.validate(g) == null;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Essentials', style: context.tt.titleMedium),
        const SizedBox(height: Space.md),
        TextFormField(
          controller: _name,
          focusNode: _nameFocus,
          autofocus: !_editing && widget.initialName == null,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Party name *', prefixIcon: Icon(Icons.badge_outlined)),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
        ),
        const SizedBox(height: Space.md),
        TextFormField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
          decoration: const InputDecoration(
            labelText: 'Phone number',
            prefixIcon: Icon(Icons.phone_outlined),
            prefixText: '+91 ',
            helperText: 'Used for WhatsApp reminders and receipts',
          ),
        ),
        const SizedBox(height: Space.md),
        TextFormField(
          controller: _gstin,
          maxLength: 15,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: 'GSTIN',
            prefixIcon: const Icon(Icons.verified_outlined),
            helperText: _stateFromGstin && _stateCode.isNotEmpty
                ? 'State set to ${stateName(_stateCode)} from the GSTIN'
                : 'Leave empty for unregistered parties',
            counterText: '',
            suffixIcon: gValid ? const Icon(Icons.check_circle_rounded, color: AppColors.positive) : null,
          ),
          onChanged: (v) {
            final code = Gstin.stateCodeOf(v);
            setState(() {
              if (code != null && code != _stateCode) {
                _stateCode = code;
                _stateFromGstin = true;
              }
            });
          },
          validator: (v) => Gstin.validate(v),
        ),
        const SizedBox(height: Space.md),
        PickerField(
          label: 'State (place of supply)',
          icon: Icons.place_outlined,
          valueText: stateByCode(_stateCode)?.label,
          onTap: () async {
            final s = await pickState(context, current: _stateCode);
            if (s != null) {
              setState(() {
                _stateCode = s.code;
                _stateFromGstin = false;
              });
            }
          },
        ),
      ]),
    );
  }

  Widget _balance() {
    final days = int.tryParse(_creditDays.text.trim()) ?? 0;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Opening balance', style: context.tt.titleMedium)),
          PillToggle<bool>(
            options: const [(true, 'To receive'), (false, 'To pay')],
            selected: _toReceive,
            onChanged: (v) => setState(() => _toReceive = v),
          ),
        ]),
        const SizedBox(height: Space.xs),
        Text(
          _toReceive ? 'What they owed you before using ApexBooks' : 'What you owed them before using ApexBooks',
          style: context.tt.bodySmall,
        ),
        const SizedBox(height: Space.md),
        Row(children: [
          Expanded(child: AmountField(controller: _opening, label: 'Amount')),
          const SizedBox(width: Space.md),
          Expanded(
            child: DateField(
              label: 'As of',
              value: _openingDate,
              onChanged: (d) => setState(() => _openingDate = d ?? _openingDate),
            ),
          ),
        ]),
        const SizedBox(height: Space.xl),
        Text('Credit terms', style: context.tt.titleMedium),
        const SizedBox(height: Space.xs),
        Text('Sets the due date on new invoices', style: context.tt.bodySmall),
        const SizedBox(height: Space.md),
        Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
          for (final d in _dayPresets)
            ChoiceChip(
              label: Text(d == 0 ? 'On receipt' : '$d days'),
              selected: days == d,
              onSelected: (_) => setState(() => _creditDays.text = d == 0 ? '' : '$d'),
            ),
          SizedBox(
            width: 120,
            child: TextFormField(
              controller: _creditDays,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Custom', suffixText: 'days', isDense: true),
            ),
          ),
        ]),
        const SizedBox(height: Space.md),
        AmountField(
          controller: _creditLimit,
          label: 'Credit limit',
          helper: 'You will see a warning when their balance goes over this',
        ),
      ]),
    );
  }

  Widget _more() => Panel(
        padding: EdgeInsets.zero,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: _moreOpen,
            onExpansionChanged: (v) => _moreOpen = v,
            tilePadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
            childrenPadding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
            shape: const RoundedRectangleBorder(side: BorderSide.none),
            collapsedShape: const RoundedRectangleBorder(side: BorderSide.none),
            title: Text('More details', style: context.tt.titleMedium),
            subtitle: Text('Email and addresses', style: context.tt.bodySmall),
            children: [
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline_rounded)),
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                controller: _billing,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Billing address', alignLabelWithHint: true),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _sameShipping,
                title: const Text('Shipping address same as billing'),
                onChanged: (v) => setState(() => _sameShipping = v ?? true),
              ),
              if (!_sameShipping)
                TextFormField(
                  controller: _shipping,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'Shipping address', alignLabelWithHint: true),
                ),
            ],
          ),
        ),
      );
}
