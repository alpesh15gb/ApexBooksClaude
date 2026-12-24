import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/backup.dart';
import '../data/companies.dart';
import '../data/db.dart';
import '../data/providers.dart';
import '../data/sync/sync_api.dart';
import '../features/companies/company_switcher.dart';
import '../features/settings/older_copies_screen.dart' show summaryLabel;
import '../pdf/pdf_actions.dart';
import '../ui/ui.dart';
import '../widgets/common.dart';

/// Shown instead of the app when the open company's books can't be opened.
/// Nothing here changes the damaged file: books from a backup or from the
/// account go into a new one.
class RecoveryScreen extends ConsumerStatefulWidget {
  const RecoveryScreen({super.key, required this.error});
  final Object error;

  @override
  ConsumerState<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends ConsumerState<RecoveryScreen> {
  bool _busy = false;

  CompanyManager get _manager => ref.read(companyManagerProvider)!;

  Future<void> _run(Future<void> Function() job, String failed) async {
    setState(() => _busy = true);
    try {
      await job();
    } on FormatException catch (e) {
      if (mounted) showSnack(context, e.message);
    } on OfflineException {
      if (mounted) showSnack(context, "Couldn't reach the ApexBooks server. Try again when you're online.");
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      debugPrint('Recovery: $e');
      if (mounted) showSnack(context, failed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Choose an ApexBooks backup',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (files.isEmpty) return;
    final json = utf8.decode(await files.first.readAsBytes(), allowMalformed: true);
    final s = inspectBackup(json);
    if (!mounted) return;
    final synced = ref.read(syncServiceProvider)?.isOnServer(_manager.current) ?? false;
    final ok = await confirmDialog(
      context,
      title: 'Restore this backup?',
      message: 'The backup has ${summaryLabel(s)}. The file that cannot be opened stays on this device, unchanged.'
          '${synced ? ' These books are in your account, so the backup replaces them on all your devices.' : ''}',
      confirm: 'Restore',
      destructive: synced,
    );
    if (ok) await _manager.replaceUnreadable(json);
  }

  Future<void> _export() async {
    final file = File(await AppDatabase.filePath(_manager.current.dbName));
    if (!await file.exists()) throw const FormatException('There is no file for these books on this device.');
    final ok = await deliverFile(
        await file.readAsBytes(), '${_manager.current.dbName}.sqlite', 'application/octet-stream');
    if (ok && mounted) showSnack(context, 'File saved');
  }

  @override
  Widget build(BuildContext context) {
    final companies = ref.watch(companyManagerProvider);
    final sync = ref.watch(syncServiceProvider);
    final fetch = sync?.canFetchBooks ?? false;
    Widget button(String key, IconData icon, String label, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(top: Space.sm),
          child: OutlinedButton.icon(
            key: Key(key),
            onPressed: _busy ? null : onTap,
            icon: Icon(icon),
            label: Text(label),
          ),
        );
    return Scaffold(
      key: const Key('recovery'),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Center(child: IconBadge(Icons.heart_broken_rounded, color: AppColors.warning, size: 64)),
                const SizedBox(height: Space.lg),
                Text(
                  companies != null && companies.companies.length > 1
                      ? "The books of ${companies.current.displayName} can't be opened"
                      : "Your books can't be opened",
                  textAlign: TextAlign.center,
                  style: context.tt.titleLarge,
                ),
                const SizedBox(height: Space.sm),
                Text(
                  'Nothing has been deleted. Try again first, and restart the device if that does not help. '
                  '${fetch ? 'After that, get your books from your account.' : 'After that, restore your last backup.'}',
                  textAlign: TextAlign.center,
                  style: context.tt.bodyMedium,
                ),
                const SizedBox(height: Space.lg),
                if (_busy) const LinearProgressIndicator(),
                FilledButton.icon(
                  key: const Key('recovery-retry'),
                  onPressed: _busy
                      ? null
                      : () => companies == null
                          ? ref.invalidate(settingsMapProvider)
                          : _run(companies.reopen, "The books still can't be opened."),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
                if (companies != null) ...[
                  if (fetch)
                    button('recovery-fetch', Icons.cloud_download_rounded, 'Get my books from my account',
                        () => _run(sync!.fetchBooks, "Couldn't get your books. Please try again.")),
                  button('recovery-restore', Icons.settings_backup_restore_rounded, 'Restore a backup',
                      () => _run(_restore, "Couldn't restore that file. Make sure it's an ApexBooks backup.")),
                  if (!kIsWeb)
                    button('recovery-export', Icons.save_alt_rounded, 'Save a copy of the file',
                        () => _run(_export, "Couldn't copy the file.")),
                  if (companies.companies.length > 1)
                    button('recovery-switch', Icons.swap_horiz_rounded, 'Open another company',
                        () => showCompanySwitcher(context, ref)),
                ],
                const SizedBox(height: Space.lg),
                ExpansionTile(
                  title: Text('Details for support', style: context.tt.bodyMedium),
                  childrenPadding: const EdgeInsets.all(Space.md),
                  children: [SelectableText('${widget.error}', style: context.tt.bodySmall)],
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
