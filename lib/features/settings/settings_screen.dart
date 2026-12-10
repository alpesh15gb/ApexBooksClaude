import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/indian_states.dart';
import '../../data/business.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import '../onboarding/business_form_screen.dart';
import 'backup_screen.dart';

/// Document types whose numbering the user can change.
const numberedTypes = [
  TxnType.saleInvoice,
  TxnType.estimate,
  TxnType.deliveryChallan,
  TxnType.saleReturn,
  TxnType.paymentIn,
  TxnType.purchaseOrder,
  TxnType.purchaseReturn,
  TxnType.paymentOut,
  TxnType.expense,
  TxnType.otherIncome,
];

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _set(WidgetRef ref, String key, String value) => ref.read(settingsRepoProvider).set(key, value);

  Future<void> _editPrefix(BuildContext context, WidgetRef ref, TxnType t, String current) async {
    final c = TextEditingController(text: current);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${t.label} prefix'),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(helperText: 'Printed before the number, e.g. INV-25/'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    if (value != null) await _set(ref, 'prefix.${t.name}', value);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final business = ref.watch(businessProvider);
    final prefs = ref.watch(prefsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: AsyncBody(
        value: prefs,
        builder: (p) {
          final b = business.value ?? const BusinessProfile();
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              const SectionTitle('Business'),
              ListTile(
                leading: InitialsAvatar(b.name.isEmpty ? 'A' : b.name),
                title: Text(b.name.isEmpty ? 'Business profile' : b.name),
                subtitle: Text([if (b.gstin.isNotEmpty) 'GSTIN ${b.gstin}' else 'Not GST registered', stateName(b.stateCode)]
                    .where((s) => s.isNotEmpty)
                    .join(' · ')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => push(context, BusinessFormScreen(initial: b)),
              ),
              const SectionTitle('Invoices'),
              SwitchListTile(
                title: const Text('Round off totals'),
                subtitle: const Text('Rounds document totals to the nearest rupee'),
                value: p.roundOff,
                onChanged: (v) => _set(ref, 'app.roundOff', v ? '1' : '0'),
              ),
              SwitchListTile(
                title: const Text('Show UPI QR on invoices'),
                subtitle: Text(b.upiId.isEmpty ? 'Add a UPI ID in the business profile first' : b.upiId),
                value: b.showUpiQr && b.upiId.isNotEmpty,
                onChanged: b.upiId.isEmpty ? null : (v) => _set(ref, 'business.showUpiQr', v ? '1' : '0'),
              ),
              SwitchListTile(
                title: const Text('Show bank details on invoices'),
                subtitle: Text(b.hasBankDetails ? '${b.bankName} ${b.accountNo}'.trim() : 'Add bank details in the business profile first'),
                value: b.showBankDetails && b.hasBankDetails,
                onChanged: !b.hasBankDetails ? null : (v) => _set(ref, 'business.showBankDetails', v ? '1' : '0'),
              ),
              ExpansionTile(
                title: const Text('Document number prefixes'),
                subtitle: const Text('Change how numbers start for each document type'),
                children: [
                  for (final t in numberedTypes)
                    ListTile(
                      dense: true,
                      title: Text(t.label),
                      trailing: Text(p.prefixFor(t), style: const TextStyle(fontWeight: FontWeight.w600)),
                      onTap: () => _editPrefix(context, ref, t, p.prefixFor(t)),
                    ),
                ],
              ),
              const SectionTitle('Stock'),
              SwitchListTile(
                title: const Text('Low stock warning'),
                subtitle: const Text('Warn on the dashboard and while billing when stock is low'),
                value: p.lowStockWarning,
                onChanged: (v) => _set(ref, 'app.lowStockWarning', v ? '1' : '0'),
              ),
              const SectionTitle('Appearance'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'system', label: Text('System'), icon: Icon(Icons.brightness_auto)),
                    ButtonSegment(value: 'light', label: Text('Light'), icon: Icon(Icons.light_mode_outlined)),
                    ButtonSegment(value: 'dark', label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined)),
                  ],
                  selected: {p.themeMode},
                  onSelectionChanged: (s) => _set(ref, 'app.theme', s.first),
                ),
              ),
              const SectionTitle('Data'),
              ListTile(
                leading: const Icon(Icons.backup_outlined),
                title: const Text('Backup & restore'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => push(context, const BackupScreen()),
              ),
              const AboutListTile(
                icon: Icon(Icons.info_outline),
                applicationName: 'ApexBooks',
                applicationVersion: '1.0.0',
                aboutBoxChildren: [
                  Text('GST billing, inventory and accounting for Indian businesses. All data stays on this device.'),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
