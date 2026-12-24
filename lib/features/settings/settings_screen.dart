import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/indian_states.dart';
import '../../data/app_lock.dart';
import '../../data/backup.dart';
import '../../data/business.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/responsive.dart';
import '../../data/sync/sync_service.dart';
import '../account/account_menu.dart';
import '../account/sign_in_screen.dart';
import '../companies/company_switcher.dart';
import '../nav.dart';
import '../sales/doc_preview_screen.dart';
import '../transactions/recycle_bin_screen.dart';
import '../transactions/taxed_docs_screen.dart';
import '../onboarding/business_form_screen.dart';
import '../sharing/messages.dart';
import 'app_lock_screen.dart';
import 'backup_screen.dart';
import 'invoice_templates.dart';
import 'vyapar_import_screen.dart';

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

/// The number each numbered document type gets next.
final nextNumbersProvider = FutureProvider<Map<TxnType, int>>((ref) async {
  ref.watch(dbVersionProvider);
  final repo = ref.watch(txnRepoProvider);
  final prefs = await ref.watch(prefsProvider.future);
  return {for (final t in numberedTypes) t: await repo.nextNumber(t, prefix: prefs.prefixFor(t))};
});

/// Largest signature image accepted, in bytes.
const maxSignatureBytes = 400 * 1024;

/// How complete the profile is: (filled, total) over the details customers see.
(int, int) profileCompleteness(BusinessProfile b) {
  final checks = [
    b.name.isNotEmpty,
    b.stateCode.isNotEmpty,
    b.gstin.isNotEmpty,
    b.phone.isNotEmpty,
    b.address.isNotEmpty,
    b.upiId.isNotEmpty,
    b.hasBankDetails,
  ];
  return (checks.where((c) => c).length, checks.length);
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(prefsProvider);
    final business = ref.watch(businessProvider).value ?? const BusinessProfile();
    final settings = ref.watch(settingsMapProvider).value ?? const <String, String>{};
    return AsyncBody(
      value: prefs,
      loading: const Scaffold(body: SkeletonList()),
      builder: (p) => _SettingsBody(prefs: p, business: business, settings: settings),
    );
  }
}

class _SettingsBody extends ConsumerWidget {
  const _SettingsBody({required this.prefs, required this.business, required this.settings});
  final AppPrefs prefs;
  final BusinessProfile business;
  final Map<String, String> settings;

  Future<void> _set(WidgetRef ref, String key, String value) => ref.read(settingsRepoProvider).set(key, value);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = business;
    final wide = isWide(context);
    final phone = isPhone(context);
    final template = InvoiceTemplate.fromSettings(settings);
    final last = lastBackupAt(settings);
    final backup = backupStatus(last, DateTime.now(),
        synced: ref.watch(syncServiceProvider)?.state == SyncState.synced);
    final companies = ref.watch(companyManagerProvider);
    final lock = ref.watch(appLockProvider);
    final signature = (settings[signatureImageKey] ?? '').isEmpty ? null : settings[signatureImageKey];
    final logo = (settings[logoImageKey] ?? '').isEmpty ? null : settings[logoImageKey];

    final invoices = _Group(
      title: 'Invoices',
      icon: Icons.receipt_long_rounded,
      color: AppColors.brand,
      children: [
        // Phones: the format is one row that opens the picker in a sheet, so
        // the switches below stay within reach.
        if (phone) ...[
          _TileRow(
            key: const Key('print-format'),
            icon: Icons.description_rounded,
            title: 'Print format',
            subtitle: '${template.label} · for every document you print or share',
            onTap: () => _showFormats(context, ref, b.name),
          ),
          Padding(
            padding: const EdgeInsets.only(left: Space.xxl + Space.sm),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('preview-formats'),
                onPressed: () => push(context, const DocPreviewScreen()),
                icon: const Icon(Icons.visibility_rounded),
                label: const Text('Preview with your details'),
              ),
            ),
          ),
        ] else
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.md),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Print format', style: context.tt.labelLarge),
            const SizedBox(height: 2),
            Text('${template.label}: ${template.description}. Used for invoices, estimates, challans, '
                'bills and every other document you print or share.', style: context.tt.bodySmall),
            const SizedBox(height: Space.md),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: InvoiceTemplatePicker(
                selected: template,
                businessName: b.name,
                onChanged: (t) => _set(ref, invoiceTemplateKey, t.name),
              ),
            ),
            const SizedBox(height: Space.sm),
            TextButton.icon(
              key: const Key('preview-formats'),
              onPressed: () => push(context, const DocPreviewScreen()),
              icon: const Icon(Icons.visibility_rounded),
              label: const Text('Preview with your details'),
            ),
          ]),
        ),
        _SwitchRow(
          icon: Icons.exposure_rounded,
          title: 'Round off totals',
          subtitle: 'Rounds document totals to the nearest rupee',
          value: prefs.roundOff,
          onChanged: (v) => _set(ref, 'app.roundOff', v ? '1' : '0'),
        ),
        _SwitchRow(
          icon: Icons.qr_code_2_rounded,
          title: 'UPI QR on invoices',
          subtitle: b.upiId.isEmpty ? 'Add a UPI ID in your profile first' : b.upiId,
          value: b.showUpiQr && b.upiId.isNotEmpty,
          onChanged: b.upiId.isEmpty ? null : (v) => _set(ref, 'business.showUpiQr', v ? '1' : '0'),
        ),
        _SwitchRow(
          icon: Icons.account_balance_rounded,
          title: 'Bank details on invoices',
          subtitle: b.hasBankDetails ? '${b.bankName} ${b.accountNo}'.trim() : 'Add bank details in your profile first',
          value: b.showBankDetails && b.hasBankDetails,
          onChanged: !b.hasBankDetails ? null : (v) => _set(ref, 'business.showBankDetails', v ? '1' : '0'),
        ),
        _TileRow(
          key: const Key('credit-days'),
          icon: Icons.event_available_rounded,
          title: 'Time to pay',
          subtitle: creditDaysLabel(prefs.creditDays),
          onTap: () async {
            final v = await showChoiceSheet<int>(context,
                title: 'Time customers get to pay',
                selected: prefs.creditDays,
                options: [
                  for (final d in {...creditDayChoices, prefs.creditDays})
                    ChoiceOption(d, creditDaysLabel(d)),
                ]);
            if (v != null) await _set(ref, 'app.creditDays', '$v');
          },
        ),
        if (!b.isGstRegistered)
          _TileRow(
            key: const Key('add-gstin'),
            icon: Icons.verified_outlined,
            title: "I've registered for GST",
            subtitle: 'Add your GSTIN to charge GST. Until then it stays off your documents',
            onTap: () => push(context, BusinessFormScreen(initial: b)),
          ),
        if (!b.isGstRegistered && taxedWithoutGstin(ref.watch(snapshotProvider).value).isNotEmpty)
          _TileRow(
            key: const Key('taxed-docs'),
            icon: Icons.report_outlined,
            iconColor: AppColors.warning,
            title: 'Sales that charged GST',
            subtitle: 'Made without a GSTIN: ${taxedWithoutGstin(ref.watch(snapshotProvider).value).length}. '
                'Tap to check them',
            onTap: () => push(context, const TaxedDocsScreen()),
          ),
        _TileRow(
          icon: Icons.tag_rounded,
          title: 'Document numbering',
          subtitle: 'Next invoice: ${prefs.prefixFor(TxnType.saleInvoice)}'
              '${ref.watch(nextNumbersProvider).value?[TxnType.saleInvoice] ?? 1}',
          onTap: () => _showPrefixes(context, ref),
        ),
        _TileRow(
          icon: Icons.image_rounded,
          title: 'Logo',
          subtitle: logo == null ? 'Add your business logo for printed documents' : 'Printed at the top of every format',
          trailing: logo == null ? null : _SignaturePreview(logo),
          onTap: () => _imageMenu(context, ref, _logoImage, logo != null),
        ),
        _TileRow(
          icon: Icons.draw_rounded,
          title: 'Signature',
          subtitle: signature == null ? 'Add an image of your signature for invoices' : 'Printed above the signatory name',
          trailing: signature == null ? null : _SignaturePreview(signature),
          onTap: () => _imageMenu(context, ref, _signatureImage, signature != null),
        ),
      ],
    );

    final sharing = _Group(
      title: 'WhatsApp sharing',
      icon: Icons.forum_rounded,
      color: AppColors.positive,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.md),
          child: _MessagePreview(
            message: documentMessage(
              b.name.isEmpty ? b.copyWith(name: 'Your Business') : b,
              type: TxnType.saleInvoice,
              number: '${prefs.prefixFor(TxnType.saleInvoice)}42',
              date: DateTime.now(),
              total: 11800,
              balanceDue: 11800,
              dueDate: DateTime.now().add(const Duration(days: 15)),
              partyName: 'Ravi',
              footer: shareFooter(settings),
            ),
          ),
        ),
        _TileRow(
          icon: Icons.edit_note_rounded,
          title: 'Closing line',
          subtitle: shareFooter(settings).isEmpty ? 'None' : shareFooter(settings),
          onTap: () => _editFooter(context, ref, shareFooter(settings)),
        ),
        _SwitchRow(
          icon: Icons.picture_as_pdf_rounded,
          title: 'Attach the PDF',
          subtitle: 'Share the invoice file along with the message',
          value: shareAttachPdf(settings),
          onChanged: (v) => _set(ref, shareAttachPdfKey, v ? '1' : '0'),
        ),
      ],
    );

    final appearance = _Group(
      title: 'Appearance',
      icon: Icons.palette_rounded,
      color: AppColors.pink,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.lg),
          child: Row(children: [
            for (final (i, m) in const [
              ('system', 'System', Icons.brightness_auto_rounded),
              ('light', 'Light', Icons.light_mode_rounded),
              ('dark', 'Dark', Icons.dark_mode_rounded),
            ].indexed) ...[
              if (i > 0) const SizedBox(width: Space.md),
              Expanded(
                child: _ThemeCard(
                  mode: m.$1,
                  label: m.$2,
                  icon: m.$3,
                  selected: prefs.themeMode == m.$1,
                  onTap: () => ref.read(deviceSettingsProvider.notifier).set(themeKey, m.$1),
                ),
              ),
            ],
          ]),
        ),
      ],
    );

    final stock = _Group(
      title: 'Stock',
      icon: Icons.inventory_2_rounded,
      color: AppColors.accent,
      children: [
        _SwitchRow(
          icon: Icons.notification_important_rounded,
          title: 'Low stock warning',
          subtitle: 'Warn on the dashboard and while billing',
          value: prefs.lowStockWarning,
          onChanged: (v) => _set(ref, 'app.lowStockWarning', v ? '1' : '0'),
        ),
      ],
    );

    final data = _Group(
      title: 'Data',
      icon: Icons.storage_rounded,
      color: AppColors.sky,
      children: [
        _TileRow(
          key: const Key('settings-bin'),
          icon: Icons.restore_from_trash_rounded,
          title: 'Recycle bin',
          subtitle: switch (ref.watch(snapshotProvider).value?.deleted.length ?? 0) {
            0 => 'Empty. Documents you delete come here first',
            1 => '1 deleted document',
            final n => '$n deleted documents',
          },
          onTap: () => push(context, const RecycleBinScreen()),
        ),
        if (lock != null)
          ListenableBuilder(
            listenable: lock,
            builder: (context, _) => _TileRow(
              key: const Key('settings-lock'),
              icon: Icons.lock_outline_rounded,
              title: 'App lock',
              subtitle: lock.enabled ? 'On. A PIN is asked before your books show' : 'Off. Set a PIN to hide your books',
              onTap: () => push(context, const AppLockScreen()),
            ),
          ),
        if (companies != null)
          ListenableBuilder(
            listenable: companies,
            builder: (context, _) => _TileRow(
              icon: Icons.business_rounded,
              iconColor: AppColors.brand,
              title: 'Companies',
              subtitle: '${companyCount(companies.companies.length)} · switch or add another business',
              onTap: () => showCompanySwitcher(context, ref),
            ),
          ),
        if (companies != null)
          ListenableBuilder(
            listenable: companies,
            builder: (context, _) => _TileRow(
              key: const Key('settings-delete-company'),
              icon: Icons.delete_outline_rounded,
              iconColor: AppColors.negative,
              title: 'Delete ${companies.current.displayName}',
              subtitle: companies.companies.length > 1
                  ? 'Erases this company\'s books. Asks you to confirm first'
                  : "Your only company can't be deleted",
              onTap: () => deleteCompanyFlow(context, companies, ref.read(syncServiceProvider), companies.current.id),
            ),
          ),
        _TileRow(
          icon: backup.icon,
          iconColor: backup.color,
          title: backup.title,
          subtitle: 'Back up and restore your books',
          onTap: () => push(context, const BackupScreen()),
          trailing: TextButton(onPressed: () => runBackup(context, ref), child: const Text('Back up')),
        ),
        _TileRow(
          icon: Icons.move_down_rounded,
          iconColor: AppColors.brand,
          title: 'Import from Vyapar',
          subtitle: 'Bring your business over from a Vyapar backup',
          onTap: () => push(context, const VyaparImportScreen()),
        ),
        _TileRow(
          icon: Icons.cloud_download_outlined,
          iconColor: AppColors.brand,
          title: 'Import from the old ApexBooks',
          subtitle: 'Bring a company over from its .json data export',
          onTap: () => push(context, const VyaparImportScreen(source: ImportSource.oldApexBooks)),
        ),
      ],
    );

    final sync = ref.watch(syncServiceProvider);
    final account = sync == null
        ? null
        : ListenableBuilder(
            listenable: Listenable.merge([sync, ?companies]),
            builder: (context, _) => _Group(
              title: 'Account and sync',
              icon: Icons.cloud_rounded,
              color: AppColors.brand,
              children: [
                if (!sync.signedIn)
                  _TileRow(
                    key: const Key('settings-sign-in'),
                    icon: Icons.login_rounded,
                    iconColor: AppColors.brand,
                    title: 'Sign in',
                    subtitle: syncSummary(sync),
                    onTap: () => openSignIn(context),
                    trailing: FilledButton(onPressed: () => openSignIn(context), child: const Text('Sign in')),
                  )
                else ...[
                  _TileRow(
                    key: const Key('settings-account'),
                    icon: switch (sync.state) {
                      SyncState.synced => Icons.cloud_done_rounded,
                      SyncState.syncing => Icons.sync_rounded,
                      SyncState.offline => Icons.cloud_off_rounded,
                      SyncState.localOnly => Icons.phone_android_rounded,
                      _ => Icons.sync_problem_rounded,
                    },
                    iconColor: switch (sync.state) {
                      SyncState.synced => AppColors.positive,
                      SyncState.syncing || SyncState.localOnly => AppColors.brand,
                      _ => AppColors.warning,
                    },
                    title: sync.email ?? 'Signed in',
                    subtitle: syncSummary(sync),
                    trailing: sync.state == SyncState.localOnly
                        ? null
                        : TextButton(onPressed: () => sync.syncNow(refreshList: true), child: const Text('Sync now')),
                  ),
                  if (sync.uploadable.isNotEmpty)
                    _TileRow(
                      key: const Key('settings-upload'),
                      icon: Icons.cloud_upload_rounded,
                      iconColor: AppColors.brand,
                      title: 'Add this device\'s books to your account',
                      subtitle: sync.uploadable.map((c) => c.displayName).join(', '),
                      trailing: TextButton(onPressed: () => sync.upload(sync.uploadable), child: const Text('Add')),
                    ),
                  _TileRow(
                    key: const Key('settings-change-password'),
                    icon: Icons.password_rounded,
                    title: 'Change password',
                    subtitle: 'Other browsers and devices are signed out',
                    onTap: () => showChangePassword(context, sync),
                  ),
                  _TileRow(
                    key: const Key('settings-sign-out'),
                    icon: Icons.logout_rounded,
                    title: 'Sign out',
                    subtitle: 'Your books stay on this device and stop syncing until you sign in again',
                    onTap: () async {
                      final ok = await confirmDialog(context,
                          title: 'Sign out?',
                          message: 'Your books stay on this device. Changes made here won\'t reach your other devices until you sign in again.',
                          confirm: 'Sign out',
                          destructive: false);
                      if (ok) await sync.signOut();
                    },
                  ),
                ],
              ],
            ),
          );

    final about = _Group(
      title: 'About',
      icon: Icons.info_rounded,
      color: AppColors.inkSoft,
      children: [
        const _TileRow(
          icon: Icons.verified_rounded,
          title: 'ApexBooks 1.0.0',
          subtitle: 'GST billing, inventory and accounting for Indian businesses',
        ),
        const _TileRow(
          icon: Icons.lock_rounded,
          title: 'Private by design',
          subtitle: 'Your books stay on this device. When you sign in, they are also kept on your ApexBooks server.',
        ),
        _TileRow(
          icon: Icons.description_rounded,
          title: 'Open source licences',
          onTap: () => showLicensePage(context: context, applicationName: 'ApexBooks', applicationVersion: '1.0.0'),
        ),
      ],
    );

    final hero = phone
        ? _ProfileRow(business: b, onEdit: () => push(context, BusinessFormScreen(initial: b)))
        : _ProfileHero(business: b, onEdit: () => push(context, BusinessFormScreen(initial: b)));
    final left = [invoices, sharing];
    final right = [?account, appearance, stock, data, about];
    Widget column(List<Widget> groups, int offset) => Column(children: [
          for (final (i, g) in groups.indexed) ...[
            if (i > 0) const SizedBox(height: Space.lg),
            FadeSlideIn(index: i + offset, child: g),
          ],
        ]);

    return AppPage(
      title: 'Settings',
      subtitle: phone ? null : 'Make ApexBooks yours',
      maxWidth: 1080,
      children: [
        FadeSlideIn(child: hero),
        const SizedBox(height: Space.lg),
        if (wide)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 11, child: column(left, 1)),
            const SizedBox(width: Space.lg),
            Expanded(flex: 9, child: column(right, 3)),
          ])
        else
          column([...left, ...right], 1),
      ],
    );
  }

  // ---------------------------------------------------------------- dialogs

  Future<void> _showFormats(BuildContext context, WidgetRef ref, String businessName) => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (ctx) => Consumer(builder: (ctx, ref, _) {
          final t = InvoiceTemplate.fromSettings(ref.watch(settingsMapProvider).value ?? settings);
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.xl),
              children: [
                Text('Print format', style: ctx.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text('${t.label}: ${t.description}.', style: ctx.tt.bodySmall),
                const SizedBox(height: Space.md),
                InvoiceTemplatePicker(
                  selected: t,
                  businessName: businessName,
                  onChanged: (v) => _set(ref, invoiceTemplateKey, v.name),
                ),
              ],
            ),
          );
        }),
      );

  Future<void> _showPrefixes(BuildContext context, WidgetRef ref) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 560),
        builder: (ctx) => Consumer(builder: (ctx, ref, _) {
          final p = ref.watch(prefsProvider).value ?? prefs;
          final next = ref.watch(nextNumbersProvider).value ?? const <TxnType, int>{};
          return SafeArea(
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: Space.lg), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.md),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Document numbering', style: ctx.tt.titleLarge),
                  const SizedBox(height: 2),
                  Text('The prefix prints before the number. Numbers carry on from your last document unless you start again from 1.',
                      style: ctx.tt.bodySmall),
                ]),
              ),
              for (final t in numberedTypes)
                ListRow(
                  dense: true,
                  leading: IconBadge(iconFor(t), color: colorFor(t), size: 34),
                  title: t.label,
                  subtitle: 'Next: ${p.prefixFor(t)}${next[t] ?? 1}',
                  trailing: Icon(Icons.edit_rounded, size: 18, color: ctx.cs.onSurfaceVariant),
                  onTap: () => _editPrefix(ctx, ref, t, p.prefixFor(t)),
                ),
            ]),
          );
        }),
      );

  Future<void> _editPrefix(BuildContext context, WidgetRef ref, TxnType t, String current) async {
    final value = await _textDialog(context,
        title: '${t.label} prefix',
        initial: current,
        helper: 'Printed before the number, e.g. INV-25/',
        caps: true);
    if (value == null || value == current) return;
    final repo = ref.read(txnRepoProvider);
    final next = await repo.nextNumber(t, prefix: value);
    await _set(ref, 'prefix.${t.name}', value);
    // A new prefix usually starts a new year or series.
    if (next <= 1 || !context.mounted) return;
    final restart = await confirmDialog(context,
        title: 'Start again from 1?',
        message: 'The next ${t.shortLabel.toLowerCase()} can be ${value}1, or carry on as $value$next. '
            'Most businesses start again from 1 each financial year.',
        confirm: 'Start from ${value}1',
        cancel: 'Carry on',
        destructive: false);
    if (restart) await repo.restartNumbering(t, value);
  }

  Future<void> _editFooter(BuildContext context, WidgetRef ref, String current) async {
    final value = await _textDialog(context,
        title: 'Closing line', initial: current, helper: 'Added at the end of every WhatsApp message');
    if (value != null) await _set(ref, shareFooterKey, value);
  }

  Future<String?> _textDialog(BuildContext context,
      {required String title, required String initial, String? helper, bool caps = false}) async {
    final c = TextEditingController(text: initial);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: caps ? TextCapitalization.characters : TextCapitalization.sentences,
          decoration: InputDecoration(helperText: helper),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    return value;
  }

  Future<void> _imageMenu(BuildContext context, WidgetRef ref, _StoredImage kind, bool hasOne) async {
    if (!hasOne) return _pickImage(context, ref, kind);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.image_rounded),
            title: const Text('Choose a new image'),
            onTap: () => Navigator.pop(ctx, 'pick'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline_rounded, color: AppColors.negative),
            title: Text('Remove ${kind.name}'),
            onTap: () => Navigator.pop(ctx, 'remove'),
          ),
        ]),
      ),
    );
    if (!context.mounted) return;
    if (choice == 'pick') await _pickImage(context, ref, kind);
    if (choice == 'remove') {
      await _set(ref, kind.key, '');
    }
  }

  Future<void> _pickImage(BuildContext context, WidgetRef ref, _StoredImage kind) async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Choose a ${kind.name} image',
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg'],
    );
    if (files.isEmpty) return;
    final bytes = await files.first.readAsBytes();
    if (!context.mounted) return;
    if (bytes.length > maxSignatureBytes) {
      showSnack(context, kind.tooBig);
      return;
    }
    await _set(ref, kind.key, base64Encode(bytes));
    if (context.mounted) showSnack(context, '${kind.name[0].toUpperCase()}${kind.name.substring(1)} added');
  }
}

/// A picture kept in settings and printed on documents.
typedef _StoredImage = ({String key, String name, String tooBig});

const _StoredImage _signatureImage = (
  key: signatureImageKey,
  name: 'signature',
  tooBig: 'Choose an image under 400 KB. A cropped photo of your signature works best.',
);

const _StoredImage _logoImage = (
  key: logoImageKey,
  name: 'logo',
  tooBig: 'Choose an image under 400 KB. A PNG of your logo works best.',
);

// ------------------------------------------------------------------ pieces

class _ProfileHero extends StatelessWidget {
  const _ProfileHero({required this.business, required this.onEdit});
  final BusinessProfile business;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final b = business;
    final (done, total) = profileCompleteness(b);
    final initials = b.name.trim().isEmpty
        ? 'A'
        : b.name.trim().split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();
    return HeroCard(
      onTap: onEdit,
      child: Row(children: [
        Container(
          width: 64,
          height: 64,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(Radii.lg),
            border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
          ),
          child: Text(initials, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
        ),
        const SizedBox(width: Space.lg),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b.name.isEmpty ? 'Your business' : b.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              [
                b.isGstRegistered ? 'GSTIN ${b.gstin}' : 'Not GST registered',
                stateName(b.stateCode),
              ].where((s) => s.isNotEmpty).join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.white.withValues(alpha: 0.8)),
            ),
            const SizedBox(height: Space.md),
            Text(done == total ? 'Profile complete' : 'Profile $done of $total complete',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12)),
            const SizedBox(height: Space.xs),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Radii.pill),
                child: ExcludeSemantics(child: LinearProgressIndicator(
                  value: done / total,
                  minHeight: 6,
                  color: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: 0.2),
                )),
              ),
            ),
          ]),
        ),
        const SizedBox(width: Space.md),
        if (MediaQuery.sizeOf(context).width < 600)
          IconButton.outlined(
            tooltip: 'Edit business profile',
            style: IconButton.styleFrom(
              foregroundColor: Colors.white,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
            ),
            onPressed: onEdit,
            icon: const Icon(Icons.edit_rounded, size: 18),
          )
        else
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
            ),
            onPressed: onEdit,
            icon: const Icon(Icons.edit_rounded, size: 16),
            label: const Text('Edit'),
          ),
      ]),
    );
  }
}

/// Phones: the business as one compact row with how complete the profile is.
class _ProfileRow extends StatelessWidget {
  const _ProfileRow({required this.business, required this.onEdit});
  final BusinessProfile business;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final b = business;
    final (done, total) = profileCompleteness(b);
    return Panel(
      key: const Key('settings-profile'),
      onTap: onEdit,
      padding: const EdgeInsets.fromLTRB(kPhonePad, Space.md, Space.sm, Space.md),
      child: Row(children: [
        InitialsAvatar(b.name.trim().isEmpty ? 'A' : b.name, radius: 24),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b.name.isEmpty ? 'Your business' : b.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            Text(b.isGstRegistered ? 'GSTIN ${b.gstin}' : 'Not GST registered',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
            const SizedBox(height: Space.sm),
            Row(children: [
              SizedBox(
                width: 56,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.pill),
                  child: ExcludeSemantics(child: LinearProgressIndicator(value: done / total, minHeight: 5)),
                ),
              ),
              const SizedBox(width: Space.sm),
              Flexible(
                child: Text(done == total ? 'Profile complete' : 'Profile $done of $total complete',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
              ),
            ]),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(Space.xs),
          child: Icon(Icons.chevron_right_rounded, color: context.cs.onSurfaceVariant),
        ),
      ]),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.icon, required this.color, required this.children});
  final String title;
  final IconData icon;
  final Color color;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Panel(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.xs),
            child: Row(children: [
              IconBadge(icon, color: color, size: 30, filled: true),
              const SizedBox(width: Space.md),
              Text(title, style: context.tt.titleMedium),
            ]),
          ),
          ...children,
          const SizedBox(height: Space.sm),
        ]),
      );
}

class _TileRow extends StatelessWidget {
  const _TileRow({super.key, required this.icon, required this.title, this.subtitle, this.onTap, this.trailing, this.iconColor});
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
          child: Row(children: [
            Icon(icon, size: 20, color: iconColor ?? context.cs.onSurfaceVariant),
            const SizedBox(width: Space.lg),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                if (subtitle != null)
                  Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
              ]),
            ),
            if (trailing != null) ...[const SizedBox(width: Space.sm), trailing!],
            if (onTap != null && trailing == null)
              Icon(Icons.chevron_right_rounded, color: context.cs.onSurfaceVariant),
          ]),
        ),
      );
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow(
      {required this.icon, required this.title, required this.subtitle, required this.value, required this.onChanged});
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  // One node per row for screen readers. Without it a switched-off-for-now
  // row passes its "disabled" state up to the whole page.
  Widget build(BuildContext context) => MergeSemantics(
        child: _TileRow(
          icon: icon,
          title: title,
          subtitle: subtitle,
          onTap: onChanged == null ? null : () => onChanged!(!value),
          trailing: Switch(value: value, onChanged: onChanged),
        ),
      );
}

class _SignaturePreview extends StatelessWidget {
  const _SignaturePreview(this.data);
  final String data;

  @override
  Widget build(BuildContext context) {
    try {
      return Container(
        width: 72,
        height: 36,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(Radii.sm),
          border: Border.all(color: context.line),
        ),
        child: Image.memory(base64Decode(data), fit: BoxFit.contain),
      );
    } catch (_) {
      return const Icon(Icons.broken_image_outlined);
    }
  }
}

/// A WhatsApp-style chat bubble showing what customers receive.
class _MessagePreview extends StatelessWidget {
  const _MessagePreview({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final bubble = Color.lerp(AppColors.positive, dark ? AppColors.surfaceDark : Colors.white, dark ? 0.55 : 0.86)!;
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: dark ? AppColors.surfaceDark2 : AppColors.canvasLight,
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('What customers see', style: context.tt.labelMedium),
        const SizedBox(height: Space.sm),
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 360),
            padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, Space.sm),
            decoration: BoxDecoration(
              color: bubble,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(Radii.md),
                topRight: Radius.circular(Radii.md),
                bottomLeft: Radius.circular(Radii.md),
                bottomRight: Radius.circular(4),
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(message.replaceAll(RegExp(r'upi://\S+'), '[UPI payment link]'),
                  style: context.tt.bodySmall?.copyWith(color: context.cs.onSurface, height: 1.4)),
              const SizedBox(height: 2),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Text('now', style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
                const SizedBox(width: 4),
                const Icon(Icons.done_all_rounded, size: 14, color: AppColors.sky),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// A miniature of the app in one theme, used as the theme picker.
class _ThemeCard extends StatelessWidget {
  const _ThemeCard(
      {required this.mode, required this.label, required this.icon, required this.selected, required this.onTap});
  final String mode;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  Widget _mini(bool dark) {
    final bg = dark ? AppColors.canvasDark : AppColors.canvasLight;
    final panel = dark ? AppColors.surfaceDark2 : Colors.white;
    final line = dark ? AppColors.lineDark : AppColors.lineLight;
    return Container(
      color: bg,
      padding: const EdgeInsets.all(6),
      child: Row(children: [
        Container(width: 10, decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 4),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              height: 14,
              decoration: BoxDecoration(gradient: AppGradients.brand, borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: panel,
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: line, width: 0.5),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        excludeSemantics: true,
        label: '$label theme',
        child: Pressable(
          onTap: onTap,
          child: Column(children: [
            AnimatedContainer(
              duration: Motion.medium,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Radii.md),
                border: Border.all(color: selected ? context.cs.primary : context.line, width: selected ? 2 : 1),
                boxShadow: selected ? Elevations.glow(context.cs.primary) : null,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Radii.sm),
                child: AspectRatio(
                  aspectRatio: 1.35,
                  child: mode == 'system'
                      ? Row(children: [
                          Expanded(child: ClipRect(child: _mini(false))),
                          Expanded(child: ClipRect(child: _mini(true))),
                        ])
                      : _mini(mode == 'dark'),
                ),
              ),
            ),
            const SizedBox(height: Space.sm),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 16, color: selected ? context.cs.primary : context.cs.onSurfaceVariant),
              const SizedBox(width: 4),
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        context.tt.labelLarge?.copyWith(color: selected ? context.cs.primary : context.cs.onSurface)),
              ),
            ]),
          ]),
        ),
      );
}
