import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/command_palette.dart' show shortcutLabel;
import '../../core/gstin.dart';
import '../../core/indian_states.dart';
import '../../data/business.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/responsive.dart';
import '../parties/money_kit.dart' show accountCaption;
import 'onboarding_screen.dart';

export 'onboarding_screen.dart' show businessTypes, OnboardingScreen;

/// Business profile: the first-run flow when [onboarding] is true, the
/// profile editor (from Settings) otherwise.
class BusinessFormScreen extends ConsumerStatefulWidget {
  const BusinessFormScreen({super.key, this.account, this.initial, this.onboarding = false});

  final BusinessProfile? initial;
  final bool onboarding;

  /// Sign in button for the first setup step.
  final Widget? account;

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
  String _baseline = '';

  String _signature() => [
        for (final c in _c.values) c.text,
        _stateCode, _businessType, _showUpi, _showBank,
      ].join('|');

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
    _baseline = _signature();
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
      if (code != null && code != _stateCode && stateByCode(code) != null) setState(() => _stateCode = code);
    }
    if (g.length >= 12 && _c['pan']!.text.isEmpty) {
      _c['pan']!.text = Gstin.panOf(g) ?? '';
    }
    setState(() {});
  }

  /// Fills the bank fields from an account already set up in Cash & Bank.
  Future<void> _useBankAccount(List<Account> accounts) async {
    final a = accounts.length == 1
        ? accounts.single
        : await showChoiceSheet<Account>(
            context,
            title: 'Account to print on invoices',
            selected: accounts.where((a) => a.accountNumber == _c['accountNo']!.text).firstOrNull,
            options: [for (final a in accounts) ChoiceOption(a, a.name, subtitle: accountCaption(a))],
          );
    if (a == null || !mounted) return;
    setState(() {
      _c['accountNo']!.text = a.accountNumber;
      _c['ifsc']!.text = a.ifsc;
      _c['bankName']!.text = a.bankName;
      if (_c['accountHolder']!.text.trim().isEmpty) _c['accountHolder']!.text = _c['name']!.text.trim();
      if (_c['upiId']!.text.trim().isEmpty) _c['upiId']!.text = a.upiId;
      _showBank = true;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _stateMissing = _stateCode.isEmpty);
    if (!_form.currentState!.validate() || _stateCode.isEmpty) {
      showSnack(context, 'Check the highlighted fields');
      return;
    }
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
    try {
      await ref.read(settingsRepoProvider).saveBusiness(profile);
    } catch (e) {
      debugPrint('Saving the profile failed: $e');
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, "Couldn't save your profile. Please try again.");
      return;
    }
    // _saving stays on: the screen is closing.
    if (!mounted) return;
    Navigator.pop(context);
    showSnack(context, 'Business profile saved');
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onboarding) return OnboardingScreen(account: widget.account);
    final wide = isWide(context);
    // Accounts in Cash & Bank that have details to print.
    final bankAccounts = [
      for (final a in ref.watch(snapshotProvider).value?.accounts ?? const <Account>[])
        if (a.kind != 'cash' && a.accountNumber.isNotEmpty) a,
    ];
    final gstinValid = Gstin.isValid(_c['gstin']!.text);
    Widget pair(Widget a, Widget b) => wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: Space.md),
              Expanded(child: b),
            ],
          )
        : Column(
            children: [
              a,
              const SizedBox(height: Space.md),
              b,
            ],
          );

    final business = _Section(
      icon: Icons.storefront_rounded,
      color: AppColors.brand,
      title: 'Business',
      subtitle: 'Printed at the top of every invoice',
      children: [
        TextFormField(
          controller: _c['name'],
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Business name *'),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter your business name' : null,
        ),
        pair(
          TextFormField(
            controller: _c['gstin'],
            autovalidateMode: AutovalidateMode.onUserInteractionIfError,
            textCapitalization: TextCapitalization.characters,
            maxLength: 15,
            decoration: InputDecoration(
              labelText: 'GSTIN',
              helperText: gstinValid ? 'Valid GSTIN' : 'State and PAN fill in from a valid GSTIN',
              helperStyle: gstinValid ? const TextStyle(color: AppColors.positive, fontWeight: FontWeight.w600) : null,
              counterText: '',
            ),
            onChanged: _onGstinChanged,
            validator: (v) => Gstin.validate(v),
          ),
          PickerField(
            label: 'State *',
            valueText: stateByCode(_stateCode)?.label,
            errorText: _stateMissing ? 'Select your state' : null,
            onTap: () async {
              final s = await pickState(context, current: _stateCode);
              if (s != null) setState(() => _stateCode = s.code);
            },
          ),
        ),
        pair(
          TextFormField(
            controller: _c['phone'],
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Phone', prefixIcon: Icon(Icons.phone_outlined)),
          ),
          TextFormField(
            controller: _c['email'],
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline_rounded)),
          ),
        ),
        TextFormField(
          controller: _c['pan'],
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'PAN'),
        ),
        TextFormField(
          controller: _c['address'],
          maxLines: 3,
          minLines: 2,
          decoration: const InputDecoration(labelText: 'Business address'),
        ),
        Text('Business type', style: context.tt.labelLarge),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.xs,
          children: [
            for (final t in businessTypes)
              ChoiceChip(
                label: Text(t),
                selected: _businessType == t,
                showCheckmark: false,
                onSelected: (_) => setState(() => _businessType = t),
              ),
          ],
        ),
      ],
    );

    final paid = _Section(
      icon: Icons.qr_code_2_rounded,
      color: AppColors.accent,
      title: 'Getting paid',
      subtitle: 'Shown on invoices so customers can pay you',
      children: [
        TextFormField(
          controller: _c['upiId'],
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'UPI ID', hintText: 'yourname@bank'),
          validator: validateUpi,
        ),
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Print UPI QR code on invoices'),
            value: _showUpi,
            onChanged: (v) => setState(() => _showUpi = v),
          ),
        ),
        if (bankAccounts.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: ActionPill(
              key: const Key('use-bank-account'),
              icon: Icons.account_balance_rounded,
              label: 'Use an account from Cash & Bank',
              onPressed: () => _useBankAccount(bankAccounts),
            ),
          ),
        pair(
          TextFormField(
            controller: _c['accountNo'],
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'Account number'),
          ),
          TextFormField(
            controller: _c['ifsc'],
            autovalidateMode: AutovalidateMode.onUserInteractionIfError,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'IFSC'),
            validator: validateIfsc,
          ),
        ),
        pair(
          TextFormField(
            controller: _c['bankName'],
            decoration: const InputDecoration(labelText: 'Bank name'),
          ),
          TextFormField(
            controller: _c['accountHolder'],
            decoration: const InputDecoration(labelText: 'Account holder'),
          ),
        ),
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Print bank details on invoices'),
            value: _showBank,
            onChanged: (v) => setState(() => _showBank = v),
          ),
        ),
      ],
    );

    final invoice = _Section(
      icon: Icons.draw_rounded,
      color: AppColors.violet,
      title: 'Terms and signature',
      subtitle: 'Printed at the bottom of invoices',
      children: [
        TextFormField(
          controller: _c['terms'],
          maxLines: 4,
          minLines: 2,
          decoration: const InputDecoration(labelText: 'Default terms and conditions'),
        ),
        TextFormField(
          controller: _c['signatory'],
          decoration: const InputDecoration(labelText: 'Authorised signatory name'),
        ),
      ],
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
      },
      child: Form(
        key: _form,
        child: UnsavedGuard(
          isDirty: () => !_saving && _signature() != _baseline,
          child: AppPage(
          title: 'Business profile',
          subtitle: 'How your business appears to customers',
          maxWidth: 1040,
          bottomBar: StickyActionBar(
            child: Row(
              children: [
                if (wide) Expanded(child: Text('${shortcutLabel('S')} to save', style: context.tt.bodySmall)) else const Spacer(),
                GradientButton(
                  label: _saving ? 'Saving' : 'Save changes',
                  icon: Icons.check_rounded,
                  onPressed: _saving ? null : _save,
                ),
              ],
            ),
          ),
          children: [
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 6, child: business),
                  const SizedBox(width: Space.lg),
                  Expanded(
                    flex: 5,
                    child: Column(
                      children: [
                        paid,
                        const SizedBox(height: Space.lg),
                        invoice,
                      ],
                    ),
                  ),
                ],
              )
            else ...[
              business,
              const SizedBox(height: Space.lg),
              paid,
              const SizedBox(height: Space.lg),
              invoice,
            ],
          ],
        ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.children,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.all(Space.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconBadge(icon, color: color, size: 38),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.tt.titleMedium),
                  Text(subtitle, style: context.tt.bodySmall),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        for (final (i, c) in children.indexed) ...[if (i > 0) const SizedBox(height: Space.md), c],
      ],
    ),
  );
}
