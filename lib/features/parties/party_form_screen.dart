import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gstin.dart';
import '../../core/indian_states.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

/// Add or edit a customer/supplier. Pops with the saved party id.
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
  late final TextEditingController _name, _phone, _email, _gstin, _billing, _shipping,
      _opening, _creditLimit, _creditDays;
  late String _type;
  late String _stateCode;
  late bool _toReceive;
  late DateTime _openingDate;
  bool _sameShipping = true;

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
    _opening = TextEditingController(text: numInput((p?.openingBalance ?? 0).abs()));
    _creditLimit = TextEditingController(text: numInput(p?.creditLimit ?? 0));
    _creditDays = TextEditingController(text: (p?.creditDays ?? 0) == 0 ? '' : '${p!.creditDays}');
    _type = p?.partyType ?? widget.defaultType;
    _stateCode = p?.stateCode ?? '';
    _toReceive = (p?.openingBalance ?? 0) >= 0 ? _type != 'supplier' : false;
    if ((p?.openingBalance ?? 0) > 0) _toReceive = true;
    _openingDate = p?.openingDate ?? DateTime.now();
    _sameShipping = (p?.shippingAddress ?? '').isEmpty;
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _gstin, _billing, _shipping, _opening, _creditLimit, _creditDays]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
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
    final id = await ref.read(partyRepoProvider).save(c);
    if (mounted) Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.party == null ? 'Add party' : 'Edit party')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(onPressed: _save, child: const Text('Save party')),
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'customer', label: Text('Customer')),
                ButtonSegment(value: 'supplier', label: Text('Supplier')),
                ButtonSegment(value: 'both', label: Text('Both')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() {
                _type = s.first;
                if (widget.party == null) _toReceive = _type != 'supplier';
              }),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              autofocus: widget.party == null,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Party name *'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone number', prefixText: '+91 '),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _gstin,
              maxLength: 15,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                  labelText: 'GSTIN', helperText: 'Leave empty for unregistered parties', counterText: ''),
              onChanged: (v) {
                final code = Gstin.stateCodeOf(v);
                if (code != null && code != _stateCode) setState(() => _stateCode = code);
              },
              validator: (v) => Gstin.validate(v),
            ),
            const SizedBox(height: 12),
            PickerField(
              label: 'State (place of supply)',
              valueText: stateByCode(_stateCode)?.label,
              onTap: () async {
                final s = await pickState(context, current: _stateCode);
                if (s != null) setState(() => _stateCode = s.code);
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _billing,
              minLines: 2,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Billing address'),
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
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Shipping address'),
              ),
            const SizedBox(height: 16),
            Text('Opening balance', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: AmountField(controller: _opening, label: 'Amount')),
                const SizedBox(width: 12),
                Expanded(child: DateField(label: 'As of', value: _openingDate, onChanged: (d) => setState(() => _openingDate = d ?? _openingDate))),
              ],
            ),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('To receive')),
                ButtonSegment(value: false, label: Text('To pay')),
              ],
              selected: {_toReceive},
              onSelectionChanged: (s) => setState(() => _toReceive = s.first),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: AmountField(controller: _creditLimit, label: 'Credit limit')),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _creditDays,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Credit period', suffixText: 'days'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
