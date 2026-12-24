import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/backup.dart';
import '../../data/import/legacy_apex_import.dart';
import '../../data/providers.dart';
import '../../data/sync/sync_service.dart';
import '../../pdf/pdf_actions.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/responsive.dart';
import '../nav.dart';
import 'older_copies_screen.dart';
import 'vyapar_import_screen.dart';

/// Makes a backup file and hands it to the user. Records the time when the
/// user saved or shared it. Returns true on success.
Future<bool> runBackup(BuildContext context, WidgetRef ref) async {
  try {
    final now = DateTime.now();
    final json = await exportBackup(ref.read(databaseProvider));
    final companies = ref.read(companyManagerProvider);
    final name = (companies?.companies.length ?? 1) > 1 ? companies!.current.displayName : '';
    final ok = await shareTextFile(backupFileName(now, company: name), json, mime: 'application/json');
    if (ok) await ref.read(deviceSettingsProvider.notifier).set(lastBackupKey, now.toIso8601String());
    if (context.mounted) showSnack(context, ok ? 'Backup saved' : 'Backup cancelled');
    return ok;
  } catch (e) {
    debugPrint('Backup failed: $e');
    if (context.mounted) {
      showSnack(context, "Couldn't save the backup. Check that this device can open a save dialog, then try again.");
    }
    return false;
  }
}

/// Picks a backup file, shows what is in it, asks before replacing
/// everything, then restores. Returns true when data was replaced.
Future<bool> runRestore(BuildContext context, WidgetRef ref, {bool firstRun = false}) async {
  try {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Choose an ApexBooks backup',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (files.isEmpty || !context.mounted) return false;
    final bytes = await files.first.readAsBytes();
    final json = utf8.decode(bytes, allowMalformed: true);
    if (isLegacyApexBackup(json)) {
      // A company exported from the old ApexBooks: bring it in with the
      // importer, which shows what it found and checks the figures.
      if (context.mounted) {
        push(context, VyaparImportScreen(
          firstRun: firstRun,
          source: ImportSource.oldApexBooks,
          initialBytes: bytes,
          initialName: files.first.name,
        ));
      }
      return false;
    }
    final s = inspectBackup(json);
    if (!context.mounted) return false;
    final ok = await confirmDialog(
      context,
      title: firstRun ? 'Restore this backup?' : 'Replace all data?',
      message: 'The backup has ${s.parties} parties, ${s.items} items and ${s.txns} transactions.'
          '${firstRun ? '' : ' ${_replaceScope(ref)} ${replaceWarning(ref)}'}',
      confirm: firstRun ? 'Restore' : 'Replace',
      destructive: !firstRun,
    );
    if (!ok) return false;
    await keepSafetyCopy(ref, 'Before restoring a backup');
    await restoreBackup(ref.read(databaseProvider), json);
    if (context.mounted) showSnack(context, 'Backup restored');
    return true;
  } on FormatException catch (e) {
    if (context.mounted) showSnack(context, e.message);
  } catch (e) {
    debugPrint('Restore failed: $e');
    if (context.mounted) {
      showSnack(context, "Couldn't restore that file. Make sure it's an ApexBooks backup and try again.");
    }
  }
  return false;
}

/// What a restore replaces: only the open company when there are several.
String _replaceScope(WidgetRef ref) {
  final companies = ref.read(companyManagerProvider);
  if (companies == null || companies.companies.length < 2) {
    return 'Everything currently in ApexBooks on this device will be replaced.';
  }
  return "Everything in ${companies.current.displayName} will be replaced. Your other companies won't change.";
}

/// Colour, icon and words for a backup state.
({Color color, IconData icon, String title, String message}) backupStatus(DateTime? last, DateTime now, {bool synced = false}) =>
    synced && backupHealth(last, now) != BackupHealth.fresh
    ? (
        color: AppColors.positive,
        icon: Icons.cloud_done_rounded,
        title: 'Kept in your account',
        message: 'Your books are saved to your account after every change. '
            'A backup file is an extra copy you hold yourself.',
      )
    : switch (backupHealth(last, now)) {
      BackupHealth.never => (
          color: AppColors.warning,
          icon: Icons.shield_outlined,
          title: 'No backup yet',
          message: 'Your books live only on this device. Make your first backup and keep it somewhere safe.',
        ),
      BackupHealth.fresh => (
          color: AppColors.positive,
          icon: Icons.verified_user_rounded,
          title: 'Backed up ${relativeDay(last!, now)}',
          message: 'You are protected. A weekly backup keeps it that way.',
        ),
      BackupHealth.due => (
          color: AppColors.warning,
          icon: Icons.history_rounded,
          title: 'Last backup ${relativeDay(last!, now)}',
          message: 'Anything you added since then is not in a backup yet.',
        ),
      BackupHealth.overdue => (
          color: AppColors.negative,
          icon: Icons.gpp_maybe_rounded,
          title: 'Last backup ${relativeDay(last!, now)}',
          message: 'A lot has changed since. Back up now so nothing is lost if this device is.',
        ),
    };

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;

  Future<void> _guard(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsMapProvider).value ?? const {};
    final snap = ref.watch(snapshotProvider).value;
    final now = DateTime.now();
    final last = lastBackupAt(settings);
    final st = backupStatus(last, now, synced: ref.watch(syncServiceProvider)?.state == SyncState.synced);
    final wide = isWide(context);

    final status = FadeSlideIn(
      child: Panel(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconBadge(st.icon, color: st.color, size: 52, filled: true),
            const SizedBox(width: Space.lg),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(st.title, style: context.tt.titleLarge),
                const SizedBox(height: 4),
                Text(st.message, style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
              ]),
            ),
          ]),
          if (last != null) ...[
            const SizedBox(height: Space.md),
            Badge2('Last backup ${dateFmt(last)}', color: st.color, icon: Icons.schedule_rounded),
          ],
          const SizedBox(height: Space.xl),
          if (_busy) const Padding(padding: EdgeInsets.only(bottom: Space.md), child: LinearProgressIndicator()),
          GradientButton(
            label: 'Back up now',
            icon: Icons.cloud_upload_rounded,
            expand: true,
            onPressed: _busy ? null : () => _guard(() async => runBackup(context, ref)),
          ),
        ]),
      ),
    );

    final included = FadeSlideIn(
      index: 1,
      child: Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('What a backup holds', style: context.tt.titleMedium),
          const SizedBox(height: Space.md),
          AutoGrid(minItemWidth: 120, children: [
            _Count(Icons.people_alt_rounded, 'Parties', snap?.allParties.length, AppColors.brand),
            _Count(Icons.inventory_2_rounded, 'Items', snap?.allItems.length, AppColors.accent),
            _Count(Icons.receipt_long_rounded, 'Documents', snap?.txns.length, AppColors.violet),
            _Count(Icons.account_balance_wallet_rounded, 'Accounts', snap?.accounts.length, AppColors.sky),
          ]),
          const SizedBox(height: Space.md),
          Text('Plus your business profile, numbering and settings, in one file.', style: context.tt.bodySmall),
        ]),
      ),
    );

    final restore = FadeSlideIn(
      index: 2,
      child: Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const IconBadge(Icons.settings_backup_restore_rounded, color: AppColors.warning),
            const SizedBox(width: Space.md),
            Expanded(child: Text('Restore from a backup', style: context.tt.titleMedium)),
          ]),
          const SizedBox(height: Space.md),
          Container(
            padding: const EdgeInsets.all(Space.md),
            decoration: BoxDecoration(
              color: AppColors.negative.withValues(alpha: context.isDark ? 0.14 : 0.07),
              borderRadius: BorderRadius.circular(Radii.md),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.warning_amber_rounded, color: AppColors.negative, size: 20),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'Restoring replaces everything in these books with the backup. ${replaceWarning(ref)}',
                  style: context.tt.bodySmall?.copyWith(color: context.cs.onSurface),
                ),
              ),
            ]),
          ),
          const SizedBox(height: Space.lg),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _guard(() async => runRestore(context, ref)),
            icon: const Icon(Icons.folder_open_rounded),
            label: const Text('Choose backup file'),
          ),
        ]),
      ),
    );

    final older = ref.watch(companyManagerProvider) == null
        ? null
        : FadeSlideIn(
            index: 3,
            child: Panel(
              key: const Key('older-copies'),
              onTap: () => push(context, const OlderCopiesScreen()),
              child: Row(children: [
                const IconBadge(Icons.history_rounded, color: AppColors.brand),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Older copies', style: context.tt.titleMedium),
                    const SizedBox(height: 2),
                    Text('Go back to how your books were before a restore, an import or a sync.',
                        style: context.tt.bodySmall),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: context.cs.onSurfaceVariant),
              ]),
            ),
          );

    final vyapar = FadeSlideIn(
      index: 3,
      child: Panel(
        onTap: () => push(context, const VyaparImportScreen()),
        child: Row(children: [
          const IconBadge(Icons.move_down_rounded, color: AppColors.brand),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Import from Vyapar', style: context.tt.titleMedium),
              const SizedBox(height: 2),
              Text('Bring parties, items, invoices and payments over from a Vyapar backup.',
                  style: context.tt.bodySmall),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: context.cs.onSurfaceVariant),
        ]),
      ),
    );

    final oldApex = FadeSlideIn(
      index: 4,
      child: Panel(
        onTap: () => push(context, const VyaparImportScreen(source: ImportSource.oldApexBooks)),
        child: Row(children: [
          const IconBadge(Icons.cloud_download_outlined, color: AppColors.brand),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Import from the old ApexBooks', style: context.tt.titleMedium),
              const SizedBox(height: 2),
              Text('Bring a company over from its .json data export, with balances checked.',
                  style: context.tt.bodySmall),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: context.cs.onSurfaceVariant),
        ]),
      ),
    );

    final tips = FadeSlideIn(
      index: 5,
      child: Panel(
        elevated: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Good habits', style: context.tt.titleMedium),
          const SizedBox(height: Space.sm),
          for (final (icon, text) in [
            (Icons.event_repeat_rounded, 'Back up at least once a week, and before changing phones.'),
            (Icons.mail_outline_rounded, 'Keep the file in your email or cloud drive, not only on this device.'),
            (Icons.lock_outline_rounded, 'The file holds your full books. Share it only with people you trust.'),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, size: 18, color: context.cs.primary),
                const SizedBox(width: Space.md),
                Expanded(child: Text(text, style: context.tt.bodyMedium)),
              ]),
            ),
        ]),
      ),
    );

    return AppPage(
      title: 'Backup & restore',
      subtitle: 'Keep a copy of your books safe, or bring them in',
      maxWidth: 980,
      children: [
        if (wide)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Column(children: [status, const SizedBox(height: Space.lg), included])),
            const SizedBox(width: Space.lg),
            Expanded(
                child: Column(children: [
              restore,
              const SizedBox(height: Space.lg),
              if (older != null) ...[older, const SizedBox(height: Space.lg)],
              vyapar,
              const SizedBox(height: Space.lg),
              oldApex,
              const SizedBox(height: Space.lg),
              tips,
            ])),
          ])
        else ...[
          status,
          const SizedBox(height: Space.lg),
          included,
          const SizedBox(height: Space.lg),
          restore,
          const SizedBox(height: Space.lg),
          if (older != null) ...[older, const SizedBox(height: Space.lg)],
          vyapar,
          const SizedBox(height: Space.lg),
          oldApex,
          const SizedBox(height: Space.lg),
          tips,
        ],
      ],
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.icon, this.label, this.value, this.color);
  final IconData icon;
  final String label;
  final int? value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: color.withValues(alpha: context.isDark ? 0.14 : 0.06),
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        child: Row(children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value?.toString() ?? '-', style: context.tt.titleSmall?.copyWith(fontFeatures: tabular)),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
            ]),
          ),
        ]),
      );
}
