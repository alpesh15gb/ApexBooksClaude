import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/shell.dart' show AppLogo;
import '../../core/gstin.dart';
import '../../core/indian_states.dart';
import '../../data/business.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../pdf/invoice_pdf.dart';
import '../../ui/ui.dart';
import '../../widgets/pickers.dart';
import '../nav.dart';
import '../settings/backup_screen.dart';
import '../settings/vyapar_import_screen.dart';

const businessTypes = ['Retail', 'Wholesale', 'Distributor', 'Manufacturer', 'Services', 'Other'];

const _businessTypeIcons = {
  'Retail': Icons.storefront_rounded,
  'Wholesale': Icons.warehouse_rounded,
  'Distributor': Icons.local_shipping_rounded,
  'Manufacturer': Icons.precision_manufacturing_rounded,
  'Services': Icons.handshake_rounded,
  'Other': Icons.category_rounded,
};

/// UPI IDs look like name@bank.
final upiPattern = RegExp(r'^[A-Za-z0-9.\-_]{2,256}@[A-Za-z][A-Za-z0-9.\-]{1,63}$');

/// Indian IFSC: 4 letters, a zero, 6 letters or digits.
final ifscPattern = RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$');

String? validateUpi(String? v) {
  final s = v?.trim() ?? '';
  if (s.isEmpty) return null;
  return upiPattern.hasMatch(s) ? null : 'Enter a UPI ID like yourname@bank';
}

/// A phone number for the business: 10 digits, with or without 0 or +91.
String? validatePhone(String? v) {
  if ((v ?? '').trim().isEmpty) return null;
  var d = v!.replaceAll(RegExp(r'\D'), '');
  if (d.length == 12 && d.startsWith('91')) d = d.substring(2);
  if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
  return RegExp(r'^[1-9]\d{9}$').hasMatch(d) ? null : 'Enter a 10-digit phone number';
}

String? validateIfsc(String? v) {
  final s = v?.trim().toUpperCase() ?? '';
  if (s.isEmpty) return null;
  return ifscPattern.hasMatch(s) ? null : 'IFSC has 11 characters, like HDFC0001234';
}

class _Step {
  const _Step(this.title, this.caption, this.icon);
  final String title;
  final String caption;
  final IconData icon;
}

const _steps = [
  _Step('Your business', 'Name, GST and state', Icons.storefront_rounded),
  _Step('Get paid faster', 'Numbering, UPI and bank', Icons.qr_code_2_rounded),
  _Step('Ready to bill', 'Create your first invoice', Icons.rocket_launch_rounded),
];

const _valuePoints = [
  (Icons.bolt_rounded, 'Invoice in seconds', 'Pick a party, add items, done. GST is worked out for you.'),
  (Icons.forum_rounded, 'Get paid on WhatsApp', 'Send invoices and reminders with a UPI link in one tap.'),
  (Icons.insights_rounded, 'Know your numbers', 'Sales, dues, stock and GST returns at a glance.'),
];

/// Work in progress on the setup flow. Kept outside the widget so that
/// resizing a desktop window (which can rebuild the screen from scratch)
/// does not lose what the user typed.
class OnboardingDraft {
  int step = 0;
  final Map<String, String> fields = {};
  String stateCode = '';
  String pan = '';
  String businessType = '';
  bool showUpi = true;
  bool bankOpen = false;
  int creditDays = 0;
}

final onboardingDraftProvider = Provider<OnboardingDraft>((ref) => OnboardingDraft());

/// First-run setup: business basics, optional payment details, then a
/// finish screen that leads straight into the first invoice.
///
/// Nothing is saved until the last step, so the app stays on this flow
/// until the user finishes it.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.account});

  /// Sign in, for people who already have their books in an account. Shown
  /// in its own row above the first step.
  final Widget? account;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _form = GlobalKey<FormState>();
  final _c = {
    for (final k in ['name', 'gstin', 'phone', 'prefix', 'upiId', 'bankName', 'accountNo', 'ifsc', 'accountHolder'])
      k: TextEditingController(),
  };
  final _nameFocus = FocusNode();
  late final OnboardingDraft _d = ref.read(onboardingDraftProvider);
  int _direction = 1;
  bool _stateMissing = false;
  bool _saving = false;

  int get _step => _d.step;
  set _step(int v) => _d.step = v;
  String get _stateCode => _d.stateCode;
  set _stateCode(String v) => _d.stateCode = v;
  String get _pan => _d.pan;
  set _pan(String v) => _d.pan = v;
  String get _businessType => _d.businessType;
  set _businessType(String v) => _d.businessType = v;
  bool get _showUpi => _d.showUpi;
  set _showUpi(bool v) => _d.showUpi = v;
  bool get _bankOpen => _d.bankOpen;
  set _bankOpen(bool v) => _d.bankOpen = v;

  @override
  void initState() {
    super.initState();
    _d.fields.putIfAbsent('prefix', () => '${TxnType.saleInvoice.defaultPrefix}-');
    for (final e in _c.entries) {
      e.value.text = _d.fields[e.key] ?? '';
      e.value.addListener(() {
        _d.fields[e.key] = e.value.text;
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    _nameFocus.dispose();
    super.dispose();
  }

  String t(String k) => _c[k]!.text.trim();

  bool get _gstinValid => Gstin.isValid(t('gstin'));

  void _onGstinChanged(String v) {
    final g = Gstin.normalize(v);
    if (g.length >= 2) {
      final code = Gstin.stateCodeOf(g);
      if (code != null && stateByCode(code) != null) setState(() => _stateCode = code);
    }
    if (g.length >= 12) _pan = Gstin.panOf(g) ?? '';
  }

  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _direction = step > _step ? 1 : -1;
      _step = step;
    });
  }

  void _next() {
    if (_step == 0) {
      setState(() => _stateMissing = _stateCode.isEmpty);
      if (!_form.currentState!.validate() || _stateCode.isEmpty) return;
    }
    if (_step == 1 && !_form.currentState!.validate()) return;
    _go(_step + 1);
  }

  void _skipPayments() {
    for (final k in ['upiId', 'bankName', 'accountNo', 'ifsc', 'accountHolder']) {
      _c[k]!.clear();
    }
    _go(2);
  }

  BusinessProfile get _profile => BusinessProfile(
    name: t('name'),
    gstin: Gstin.normalize(t('gstin')),
    stateCode: _stateCode,
    phone: t('phone'),
    pan: _pan,
    businessType: _businessType,
    upiId: t('upiId'),
    bankName: t('bankName'),
    accountNo: t('accountNo'),
    ifsc: t('ifsc').toUpperCase(),
    accountHolder: t('accountHolder').isEmpty ? t('name') : t('accountHolder'),
    showUpiQr: _showUpi,
    showBankDetails: t('accountNo').isNotEmpty,
  );

  Future<void> _finish({required bool firstInvoice}) async {
    if (_saving) return;
    setState(() => _saving = true);
    // The navigator outlives this screen: once the profile is saved the
    // app swaps this flow for the main shell underneath it.
    final navContext = Navigator.of(context).context;
    final prefix = t('prefix');
    await ref.read(settingsRepoProvider).setMany({
      ..._profile.toMap(),
      if (prefix.isNotEmpty && prefix != TxnType.saleInvoice.defaultPrefix)
        'prefix.${TxnType.saleInvoice.name}': prefix,
      invoiceTemplateKey: InvoiceTemplate.ruled.name,
      if (_d.creditDays > 0) 'app.creditDays': '${_d.creditDays}',
    });
    if (firstInvoice && navContext.mounted) openNewTxn(navContext, TxnType.saleInvoice);
  }

  Future<void> _restore() async {
    await runRestore(context, ref, firstRun: true);
  }

  void _vyapar() => push(context, const VyaparImportScreen(firstRun: true));

  void _oldApex() =>
      push(context, const VyaparImportScreen(firstRun: true, source: ImportSource.oldApexBooks));

  // ---------------------------------------------------------------- layout

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _step > 0) _go(_step - 1);
      },
      child: Scaffold(body: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 840;
          final content = Form(
            key: _form,
            child: AnimatedSwitcher(
              duration: Motion.medium,
              switchInCurve: Motion.emphasized,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, anim) {
                final incoming = child.key == ValueKey(_step);
                final dx = (incoming ? 0.06 : -0.06) * _direction;
                return FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween(begin: Offset(dx, 0), end: Offset.zero).animate(anim),
                    child: child,
                  ),
                );
              },
              child: KeyedSubtree(key: ValueKey(_step), child: _stepBody(wide)),
            ),
          );
          if (wide) {
            return Row(
              children: [
                SizedBox(
                  width: (c.maxWidth * 0.42).clamp(380.0, 540.0),
                  child: _BrandPanel(step: _step),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: Space.xxl, vertical: Space.xxxl),
                            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 540), child: content),
                          ),
                        ),
                      ),
                      Padding(
                          padding: const EdgeInsets.fromLTRB(Space.xxl, 0, Space.xxl, Space.xl),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 540),
                              child: _actions(wide),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          }
          return SafeArea(
            child: Column(
              children: [
                if (_step > 0) _PhoneProgress(step: _step, onBack: () => _go(_step - 1)),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.xl),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_step == 0) ...[const _PhoneWelcome(), const SizedBox(height: Space.xl)],
                        content,
                      ],
                    ),
                  ),
                ),
                StickyActionBar(child: _actions(wide)),
              ],
            ),
          );
        },
      )),
    );
  }

  Widget _actions(bool wide) {
    if (_step == 2) {
      final first = GradientButton(
        label: 'Create your first invoice',
        icon: Icons.receipt_long_rounded,
        expand: !wide,
        onPressed: _saving ? null : () => _finish(firstInvoice: true),
      );
      final home = OutlinedButton(
        onPressed: _saving ? null : () => _finish(firstInvoice: false),
        child: const Text('Go to dashboard'),
      );
      if (!wide) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: Space.sm), home],
        );
      }
      // Wraps onto a second line where the column is narrow.
      return Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          TextButton(onPressed: _saving ? null : () => _go(1), child: const Text('Back')),
          home,
          first,
        ],
      );
    }
    if (_step == 0) {
      return Row(
        children: [
          if (wide) ...[
            TextButton.icon(
              onPressed: _restore,
              icon: const Icon(Icons.settings_backup_restore_rounded, size: 18),
              label: const Text('Restore a backup'),
            ),
            const Spacer(),
          ],
          Expanded(
            flex: wide ? 0 : 1,
            child: GradientButton(
              label: 'Continue',
              icon: Icons.arrow_forward_rounded,
              expand: !wide,
              onPressed: _next,
            ),
          ),
        ],
      );
    }
    if (!wide) {
      return Row(
        children: [
          TextButton(onPressed: _skipPayments, child: const Text('Skip for now')),
          const SizedBox(width: Space.sm),
          Expanded(
            child: GradientButton(label: 'Continue', icon: Icons.arrow_forward_rounded, expand: true, onPressed: _next),
          ),
        ],
      );
    }
    return Row(
      children: [
        TextButton.icon(
          onPressed: () => _go(0),
          icon: const Icon(Icons.arrow_back_rounded, size: 18),
          label: const Text('Back'),
        ),
        const Spacer(),
        TextButton(onPressed: _skipPayments, child: const Text('Skip for now')),
        const SizedBox(width: Space.sm),
        GradientButton(label: 'Continue', icon: Icons.arrow_forward_rounded, onPressed: _next),
      ],
    );
  }

  Widget _stepBody(bool wide) => switch (_step) {
    0 => _basics(wide),
    1 => _payments(),
    _ => _done(),
  };

  Widget _heading(String title, String subtitle, {int? stepNo}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (stepNo != null)
        Padding(
          padding: const EdgeInsets.only(bottom: Space.sm),
          child: Badge2('Step $stepNo of 3', color: context.cs.primary),
        ),
      Text(title, style: context.tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4)),
      const SizedBox(height: Space.xs),
      Text(subtitle, style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
      const SizedBox(height: Space.xl),
    ],
  );

  // ----------------------------------------------------------------- step 1

  Widget _basics(bool wide) {
    final state = stateByCode(_stateCode);
    final gstin = Gstin.normalize(t('gstin'));
    final gstHelp = gstin.isEmpty
        ? 'Optional. Your state fills in from a valid GSTIN'
        : _gstinValid
        ? 'Valid GSTIN${state == null ? '' : ' for ${state.name}'}'
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.account != null) ...[
          Align(alignment: Alignment.centerRight, child: widget.account),
          const SizedBox(height: Space.md),
        ],
        _heading(
          'Set up your business',
          'Takes under a minute. These details print on your invoices.',
          stepNo: wide ? 1 : null,
        ),
        TextFormField(
          controller: _c['name'],
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          focusNode: _nameFocus,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Business name *', prefixIcon: Icon(Icons.storefront_outlined)),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter your business name' : null,
        ),
        const SizedBox(height: Space.md),
        TextFormField(
          controller: _c['gstin'],
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.next,
          maxLength: 15,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]'))],
          decoration: InputDecoration(
            labelText: 'GSTIN',
            prefixIcon: const Icon(Icons.verified_outlined),
            helperText: gstHelp,
            helperStyle: _gstinValid ? TextStyle(color: AppColors.positive, fontWeight: FontWeight.w600) : null,
            counterText: '',
            suffixIcon: AnimatedSwitcher(
              duration: Motion.fast,
              child: _gstinValid
                  ? const Icon(Icons.check_circle_rounded, color: AppColors.positive, key: ValueKey('ok'))
                  : const SizedBox.shrink(key: ValueKey('none')),
            ),
          ),
          onChanged: _onGstinChanged,
          validator: (v) => Gstin.validate(v),
        ),
        const SizedBox(height: Space.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: PickerField(
                label: 'State *',
                icon: Icons.place_outlined,
                valueText: state?.name,
                errorText: _stateMissing && _stateCode.isEmpty ? 'Select your state' : null,
                onTap: () async {
                  final s = await pickState(context, current: _stateCode);
                  if (s != null) setState(() => _stateCode = s.code);
                },
              ),
            ),
            if (wide) ...[const SizedBox(width: Space.md), Expanded(child: _phoneField())],
          ],
        ),
        if (!wide) ...[const SizedBox(height: Space.md), _phoneField()],
        const SizedBox(height: Space.xl),
        Text('What do you do?', style: context.tt.titleSmall),
        const SizedBox(height: Space.sm),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final b in businessTypes)
              ChoiceChip(
                avatar: Icon(_businessTypeIcons[b], size: 18),
                label: Text(b),
                selected: _businessType == b,
                showCheckmark: false,
                onSelected: (_) => setState(() => _businessType = _businessType == b ? '' : b),
              ),
          ],
        ),
        if (!wide) ...[
          const SizedBox(height: Space.xl),
          Center(
            child: TextButton.icon(
              onPressed: _restore,
              icon: const Icon(Icons.settings_backup_restore_rounded, size: 18),
              label: const Text('Already use ApexBooks? Restore a backup'),
            ),
          ),
        ],
        SizedBox(height: wide ? Space.xl : 0),
        Center(
          child: TextButton.icon(
            onPressed: _vyapar,
            icon: const Icon(Icons.move_down_rounded, size: 18),
            label: const Text('Moving from Vyapar? Import your data'),
          ),
        ),
        Center(
          child: TextButton.icon(
            onPressed: _oldApex,
            icon: const Icon(Icons.cloud_download_outlined, size: 18),
            label: const Text('Used the old ApexBooks? Import its export'),
          ),
        ),
      ],
    );
  }

  Widget _phoneField() => TextFormField(
    controller: _c['phone'],
    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
    validator: validatePhone,
    keyboardType: TextInputType.phone,
    textInputAction: TextInputAction.done,
    onFieldSubmitted: (_) => _next(),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
    decoration: const InputDecoration(labelText: 'Mobile number', prefixIcon: Icon(Icons.phone_outlined)),
  );

  // ----------------------------------------------------------------- step 2

  Widget _payments() {
    final prefix = t('prefix');
    final fy = DateTime.now();
    final fyShort =
        '${(fy.month >= 4 ? fy.year : fy.year - 1) % 100}-${((fy.month >= 4 ? fy.year : fy.year - 1) + 1) % 100}';
    final suggestions = ['INV-', 'INV/$fyShort/', '${_initials(t('name'))}/'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('Get paid faster', 'Add how customers pay you. Everything here is optional.', stepNo: 2),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _panelTitle(Icons.tag_rounded, 'Invoice numbering', AppColors.violet),
              const SizedBox(height: Space.md),
              TextFormField(
                controller: _c['prefix'],
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Invoice prefix'),
              ),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.xs,
                children: [
                  for (final s in suggestions.toSet())
                    ActionPill(label: s, onPressed: () => _c['prefix']!.text = s),
                ],
              ),
              const SizedBox(height: Space.md),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: Space.sm,
                runSpacing: Space.xs,
                children: [
                  Icon(Icons.receipt_long_rounded, size: 18, color: context.cs.onSurfaceVariant),
                  Text('Your first invoice will be', style: context.tt.bodySmall),
                  Badge2('${prefix}1', color: AppColors.violet),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _panelTitle(Icons.qr_code_2_rounded, 'UPI', AppColors.accent),
              const SizedBox(height: Space.md),
              TextFormField(
                controller: _c['upiId'],
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'UPI ID', hintText: 'yourname@okhdfcbank'),
                validator: validateUpi,
              ),
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Print a UPI QR on invoices'),
                  subtitle: const Text('Customers scan and pay the exact amount'),
                  value: _showUpi,
                  onChanged: (v) => setState(() => _showUpi = v),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _panelTitle(Icons.event_available_rounded, 'Time customers get to pay', AppColors.warning),
              const SizedBox(height: Space.md),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.xs,
                children: [
                  for (final d in const [0, 7, 15, 30])
                    ChoiceChip(
                      key: Key('credit-$d'),
                      label: Text(d == 0 ? 'No due date' : '$d days'),
                      selected: _d.creditDays == d,
                      onSelected: (_) => setState(() => _d.creditDays = d),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: () => setState(() => _bankOpen = !_bankOpen),
                child: Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Row(
                    children: [
                      Expanded(child: _panelTitle(Icons.account_balance_rounded, 'Bank account', AppColors.sky)),
                      AnimatedRotation(
                        turns: _bankOpen ? 0.5 : 0,
                        duration: Motion.medium,
                        child: const Icon(Icons.expand_more_rounded),
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedCrossFade(
                duration: Motion.medium,
                sizeCurve: Motion.emphasized,
                crossFadeState: _bankOpen ? CrossFadeState.showSecond : CrossFadeState.showFirst,
                firstChild: const SizedBox(width: double.infinity),
                secondChild: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
                  child: Column(
                    children: [
                      TextFormField(
                        controller: _c['accountNo'],
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: const InputDecoration(labelText: 'Account number'),
                      ),
                      const SizedBox(height: Space.md),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _c['ifsc'],
                              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                              textCapitalization: TextCapitalization.characters,
                              maxLength: 11,
                              decoration: const InputDecoration(labelText: 'IFSC', counterText: ''),
                              validator: validateIfsc,
                            ),
                          ),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: TextFormField(
                              controller: _c['bankName'],
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(labelText: 'Bank name'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.md),
                      TextFormField(
                        controller: _c['accountHolder'],
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: 'Account holder',
                          hintText: t('name').isEmpty ? null : t('name'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _panelTitle(IconData icon, String title, Color color) => Row(
    children: [
      IconBadge(icon, color: color, size: 34),
      const SizedBox(width: Space.md),
      Flexible(child: Text(title, style: context.tt.titleMedium)),
    ],
  );

  static String _initials(String name) {
    final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return 'INV';
    return words.take(3).map((w) => w[0].toUpperCase()).join();
  }

  // ----------------------------------------------------------------- step 3

  Widget _done() {
    final p = _profile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.lg),
        const Center(child: _SuccessMark()),
        const SizedBox(height: Space.xl),
        Text(
          'You\'re all set${p.name.isEmpty ? '' : ', ${p.name}'}!',
          textAlign: TextAlign.center,
          style: context.tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4),
        ),
        const SizedBox(height: Space.sm),
        Text(
          'Your books are ready. Most businesses send their first invoice in under a minute.',
          textAlign: TextAlign.center,
          style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant),
        ),
        const SizedBox(height: Space.xl),
        Panel(
          child: Column(
            children: [
              _summary(Icons.storefront_rounded, 'Business', p.name),
              _summary(
                Icons.verified_rounded,
                'GST',
                p.isGstRegistered ? p.gstin : 'Not registered',
                done: p.isGstRegistered,
              ),
              _summary(Icons.place_rounded, 'State', stateName(p.stateCode)),
              _summary(
                Icons.qr_code_2_rounded,
                'UPI',
                p.upiId.isEmpty ? 'Add later in Settings' : p.upiId,
                done: p.upiId.isNotEmpty,
              ),
              _summary(
                Icons.account_balance_rounded,
                'Bank',
                p.hasBankDetails ? p.accountNo : 'Add later in Settings',
                done: p.hasBankDetails,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summary(IconData icon, String label, String value, {bool done = true}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Icon(icon, size: 18, color: done ? AppColors.positive : context.cs.onSurfaceVariant),
        const SizedBox(width: Space.md),
        SizedBox(width: 72, child: Text(label, style: context.tt.bodySmall)),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.tt.bodyMedium?.copyWith(
              fontWeight: done ? FontWeight.w600 : FontWeight.w400,
              color: done ? context.cs.onSurface : context.cs.onSurfaceVariant,
            ),
          ),
        ),
      ],
    ),
  );
}

// ------------------------------------------------------------------ pieces

/// Left half of the desktop layout: brand, promise and step tracker.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel({required this.step});
  final int step;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(gradient: AppGradients.brand),
    child: Stack(
      children: [
        Positioned.fill(child: CustomPaint(painter: _GlowPainter())),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(Space.xxl + 8),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const AppLogo(size: 40),
                      const SizedBox(width: Space.md),
                      Text(
                        'ApexBooks',
                        style: context.tt.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    'GST billing that feels effortless.',
                    style: context.tt.headlineMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: Space.xl),
                  for (final (i, v) in _valuePoints.indexed)
                    FadeSlideIn(
                      index: i,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: Space.lg),
                        child: _ValuePoint(icon: v.$1, title: v.$2, text: v.$3),
                      ),
                    ),
                  const Spacer(),
                  for (final (i, s) in _steps.indexed) _StepRow(step: s, index: i, current: step),
                  const SizedBox(height: Space.xl),
                  Row(
                    children: [
                      Icon(Icons.lock_outline_rounded, size: 16, color: Colors.white.withValues(alpha: 0.7)),
                      const SizedBox(width: Space.sm),
                      Text(
                        'Your data stays on this device.',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 13),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _ValuePoint extends StatelessWidget {
  const _ValuePoint({required this.icon, required this.title, required this.text, this.compact = false});
  final IconData icon;
  final String title;
  final String text;
  final bool compact;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: compact ? 32 : 40,
        height: compact ? 32 : 40,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
        ),
        child: Icon(icon, color: Colors.white, size: compact ? 18 : 22),
      ),
      const SizedBox(width: Space.md),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: compact ? 13.5 : 15),
            ),
            const SizedBox(height: 2),
            Text(
              text,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.78),
                fontSize: compact ? 12 : 13.5,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.index, required this.current});
  final _Step step;
  final int index;
  final int current;

  @override
  Widget build(BuildContext context) {
    final done = index < current;
    final active = index == current;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Row(
        children: [
          AnimatedContainer(
            duration: Motion.medium,
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done || active ? Colors.white : Colors.white.withValues(alpha: 0.12),
              border: Border.all(color: Colors.white.withValues(alpha: active || done ? 1 : 0.3)),
            ),
            child: Center(
              child: done
                  ? const Icon(Icons.check_rounded, size: 16, color: AppColors.brand)
                  : Text(
                      '${index + 1}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: active ? AppColors.brand : Colors.white.withValues(alpha: 0.8),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.title,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: active || done ? 1 : 0.7),
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
                Text(step.caption, style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 60);
    p.color = AppColors.accent.withValues(alpha: 0.35);
    canvas.drawCircle(Offset(size.width * 0.95, size.height * 0.18), size.width * 0.35, p);
    p.color = AppColors.pink.withValues(alpha: 0.22);
    canvas.drawCircle(Offset(size.width * 0.05, size.height * 0.9), size.width * 0.4, p);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.08);
    canvas.drawCircle(Offset(size.width * 0.85, size.height * 0.62), size.width * 0.5, ring);
    canvas.drawCircle(Offset(size.width * 0.85, size.height * 0.62), size.width * 0.32, ring);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Top of the phone layout on the first step: brand and the three promises.
class _PhoneWelcome extends StatelessWidget {
  const _PhoneWelcome();

  @override
  Widget build(BuildContext context) => FadeSlideIn(
    child: HeroCard(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppLogo(size: 36),
              const SizedBox(width: Space.md),
              Flexible(
                child: Text(
                  'Welcome to ApexBooks',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          for (final v in _valuePoints)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: _ValuePoint(icon: v.$1, title: v.$2, text: v.$3, compact: true),
            ),
        ],
      ),
    ),
  );
}

/// Phone header on steps 2 and 3: back arrow and a progress bar.
class _PhoneProgress extends StatelessWidget {
  const _PhoneProgress({required this.step, required this.onBack});
  final int step;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.lg, 0),
    child: Row(
      children: [
        IconButton(onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded), tooltip: 'Back'),
        Expanded(
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: (step + 1) / _steps.length),
            duration: Motion.slow,
            curve: Motion.emphasized,
            builder: (_, v, _) => ProgressBar(value: v, height: 6),
          ),
        ),
        const SizedBox(width: Space.md),
        Text('${step + 1} of ${_steps.length}', style: context.tt.labelMedium),
      ],
    ),
  );
}

/// Check mark that pops in with a ring, for the finish screen.
class _SuccessMark extends StatelessWidget {
  const _SuccessMark();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 700),
    curve: Curves.elasticOut,
    builder: (context, v, child) => Transform.scale(scale: 0.6 + 0.4 * v, child: child),
    child: SizedBox.square(
      dimension: 112,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.positive.withValues(alpha: 0.10)),
          ),
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: AppGradients.tint(AppColors.positive),
              boxShadow: Elevations.glow(AppColors.positive),
            ),
            child: const Icon(Icons.check_rounded, color: Colors.white, size: 44),
          ),
        ],
      ),
    ),
  );
}
