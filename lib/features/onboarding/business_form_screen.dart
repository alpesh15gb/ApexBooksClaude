import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/gstin.dart';
import '../../core/indian_states.dart';
import '../../data/business.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

const businessTypes = ['Retail', 'Wholesale', 'Distributor', 'Manufacturer', 'Services', 'Other'];

/// Business profile form, used for first-run setup and later edits.
class BusinessFormScreen extends ConsumerStatefulWidget {
  const BusinessFormScreen({super.key, this.initial, this.onboarding = false});

  final BusinessProfile? initial;
  final bool onboarding;

  @override
  ConsumerState<BusinessFormScreen> createState() => _BusinessFormScreenState();
}

class _BusinessFormScreenState extends ConsumerState<BusinessFormScreen> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _c;
  late String _stateCode;
  late String _businessType;
  late bool _showUpi;
  late bool _showBank;
  bool _saving = false;
  bool _stateMissing = false;

  @override
  void initState() {
    super.initState();
    final p = widget.initial ?? const BusinessProfile();
    _c = {
      'name': TextEditingController(text: p.name),
      'gstin': TextEditingController(text: p.gstin),
      'phone': TextEditingController(text: p.phone),
      'email': TextEditingController(text: p.email),
      'address': TextEditingController(text: p.address),
      'pan': TextEditingController(text: p.pan),
      'upiId': TextEditingController(text: p.upiId),
      'bankName': TextEditingController(text: p.bankName),
      'accountNo': TextEditingController(text: p.accountNo),
      'ifsc': TextEditingController(text: p.ifsc),
      'accountHolder': TextEditingController(text: p.accountHolder),
      'terms': TextEditingController(text: p.terms),
      'signatory': TextEditingController(text: p.signatory),
    };
    _stateCode = p.stateCode;
    _businessType = p.businessType;
    _showUpi = p.showUpiQr;
    _showBank = p.showBankDetails;
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _onGstinChanged(String v) {
    final g = Gstin.normalize(v);
    if (g.length >= 2) {
      final code = Gstin.stateCodeOf(g);
      if (code != null && code != _stateCode) setState(() => _stateCode = code);
    }
    if (g.length >= 12 && _c['pan']!.text.isEmpty) {
      _c['pan']!.text = Gstin.panOf(g) ?? '';
    }
  }

  Future<void> _save() async {
    setState(() => _stateMissing = _stateCode.isEmpty);
    if (!_form.currentState!.validate() || _stateCode.isEmpty) return;
    setState(() => _saving = true);
    String t(String k) => _c[k]!.text.trim();
    final profile = BusinessProfile(
      name: t('name'),
      gstin: Gstin.normalize(t('gstin')),
      stateCode: _stateCode,
      phone: t('phone'),
      email: t('email'),
      address: t('address'),
      pan: t('pan').toUpperCase(),
      businessType: _businessType,
      upiId: t('upiId'),
      bankName: t('bankName'),
      accountNo: t('accountNo'),
      ifsc: t('ifsc').toUpperCase(),
      accountHolder: t('accountHolder'),
      terms: _c['terms']!.text,
      signatory: t('signatory'),
      showUpiQr: _showUpi,
      showBankDetails: _showBank,
    );
    await ref.read(settingsRepoProvider).saveBusiness(profile);
    if (!mounted) return;
    setState(() => _saving = false);
    if (!widget.onboarding) {
      Navigator.pop(context);
      showSnack(context, 'Business profile saved');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: widget.onboarding ? null : AppBar(title: const Text('Business profile')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (widget.onboarding) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                          color: cs.primary, borderRadius: BorderRadius.circular(12)),
                      child: Icon(Icons.auto_graph, color: cs.onPrimary),
                    ),
                    const SizedBox(width: 12),
                    Text('ApexBooks',
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
                const SizedBox(height: 20),
                Text('Set up your business',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                    'These details appear on your invoices. You can change them any time in Settings.',
                    style: TextStyle(color: cs.onSurfaceVariant)),
                const SizedBox(height: 20),
              ],
              TextFormField(
                controller: _c['name'],
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Business name *'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Enter your business name' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _c['gstin'],
                textCapitalization: TextCapitalization.characters,
                maxLength: 15,
                decoration: const InputDecoration(
                    labelText: 'GSTIN (optional)',
                    helperText: 'State and PAN fill in from a valid GSTIN',
                    counterText: ''),
                onChanged: _onGstinChanged,
                validator: (v) => Gstin.validate(v),
              ),
              const SizedBox(height: 12),
              PickerField(
                label: 'State *',
                valueText: stateByCode(_stateCode)?.label,
                errorText: _stateMissing ? 'Select your state' : null,
                onTap: () async {
                  final s = await pickState(context, current: _stateCode);
                  if (s != null) setState(() => _stateCode = s.code);
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _c['phone'],
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Phone'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _c['pan'],
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(labelText: 'PAN'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _c['email'],
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _c['address'],
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(labelText: 'Business address'),
              ),
              const SizedBox(height: 16),
              Text('Business type', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final t in businessTypes)
                    ChoiceChip(
                      label: Text(t),
                      selected: _businessType == t,
                      onSelected: (_) => setState(() => _businessType = t),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Card(
                child: ExpansionTile(
                  shape: const Border(),
                  initiallyExpanded: !widget.onboarding,
                  title: const Text('Bank and UPI details'),
                  subtitle: const Text('Shown on invoices so customers can pay you'),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    TextFormField(
                      controller: _c['upiId'],
                      decoration: const InputDecoration(
                          labelText: 'UPI ID', hintText: 'yourname@bank'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Print UPI QR code on invoices'),
                      value: _showUpi,
                      onChanged: (v) => setState(() => _showUpi = v),
                    ),
                    TextFormField(
                      controller: _c['bankName'],
                      decoration: const InputDecoration(labelText: 'Bank name'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _c['accountNo'],
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Account number'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _c['ifsc'],
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(labelText: 'IFSC'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _c['accountHolder'],
                            decoration:
                                const InputDecoration(labelText: 'Account holder'),
                          ),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Print bank details on invoices'),
                      value: _showBank,
                      onChanged: (v) => setState(() => _showBank = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: ExpansionTile(
                  shape: const Border(),
                  initiallyExpanded: false,
                  title: const Text('Invoice terms and signature'),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    TextFormField(
                      controller: _c['terms'],
                      maxLines: 4,
                      minLines: 2,
                      decoration:
                          const InputDecoration(labelText: 'Default terms and conditions'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _c['signatory'],
                      decoration: const InputDecoration(
                          labelText: 'Authorised signatory name'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(widget.onboarding ? 'Start using ApexBooks' : 'Save'),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
