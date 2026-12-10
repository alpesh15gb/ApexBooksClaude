import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../data/backup.dart';
import '../../data/providers.dart';
import '../../pdf/pdf_actions.dart';
import '../../widgets/common.dart';

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final json = await exportBackup(ref.read(databaseProvider));
      final now = DateTime.now();
      final stamp = '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      await shareTextFile('ApexBooks_backup_$stamp.json', json, mime: 'application/json');
    } catch (e) {
      if (mounted) showSnack(context, 'Backup failed: $e');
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
    if (files.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final json = String.fromCharCodes(await files.first.readAsBytes());
      final s = inspectBackup(json);
      if (!mounted) return;
      final ok = await confirmDialog(
        context,
        title: 'Replace all data?',
        message: 'The backup has ${s.parties} parties, ${s.items} items and ${s.txns} transactions. '
            'Everything currently in ApexBooks on this device will be replaced. This cannot be undone.',
        confirm: 'Replace',
      );
      if (!ok) return;
      await restoreBackup(ref.read(databaseProvider), json);
      if (mounted) showSnack(context, 'Backup restored');
    } on FormatException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      if (mounted) showSnack(context, 'Restore failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Backup & restore')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_busy) const LinearProgressIndicator(),
            Text(
              'Your books are stored only on this device. Make a backup regularly and keep the file somewhere safe, '
              'like your email or cloud drive.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Card(
              child: ListTile(
                leading: const TileIcon(Icons.cloud_upload_outlined, color: AppColors.brand),
                title: const Text('Create backup'),
                subtitle: const Text('Saves all parties, items, transactions and settings as one file'),
                onTap: _busy ? null : _export,
              ),
            ),
            Card(
              child: ListTile(
                leading: const TileIcon(Icons.restore, color: AppColors.warning),
                title: const Text('Restore from backup'),
                subtitle: const Text('Replaces the data on this device with a backup file'),
                onTap: _busy ? null : _restore,
              ),
            ),
          ],
        ),
      );
}
