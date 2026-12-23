import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ui/ui.dart';
import '../../widgets/common.dart';

/// Photos and PDFs of a supplier's bill, kept next to the purchase document.
///
/// Files live in the app support folder under `purchase_bills/<txnId>/`, so
/// no database change is needed: the folder of a document is its list of
/// attachments. Not available on the web (no local files there).
class BillAttachments {
  BillAttachments._();

  static bool get supported => !kIsWeb;

  /// Overridden in tests to point at a temporary folder.
  static Future<Directory> Function() rootDir = () async =>
      Directory(p.join((await getApplicationSupportDirectory()).path, 'purchase_bills'));

  static const allowedExtensions = ['jpg', 'jpeg', 'png', 'webp', 'heic', 'pdf'];

  static Future<Directory> _dir(int txnId) async => Directory(p.join((await rootDir()).path, '$txnId'));

  /// Attached files of document [txnId], oldest first.
  static Future<List<File>> list(int txnId) async {
    if (!supported) return const [];
    final d = await _dir(txnId);
    if (!await d.exists()) return const [];
    final files = await d.list().where((e) => e is File).cast<File>().toList();
    files.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    return files;
  }

  /// Copies [bytes] in as a new attachment named after [name].
  static Future<File> add(int txnId, String name, List<int> bytes) async {
    final d = await _dir(txnId);
    await d.create(recursive: true);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final clean = safeName(name);
    final f = File(p.join(d.path, '${stamp}_$clean'));
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  /// Removes every attachment of document [txnId], for when it is deleted.
  static Future<void> clear(int txnId) async {
    if (!supported) return;
    try {
      final d = await _dir(txnId);
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {
      // Attachments are a convenience; a leftover folder is harmless.
    }
  }

  static Future<void> remove(File f) async {
    if (await f.exists()) await f.delete();
    final dir = f.parent;
    if (await dir.exists() && await dir.list().isEmpty) await dir.delete();
  }

  /// Display name without the timestamp prefix added by [add].
  static String displayName(File f) {
    final b = p.basename(f.path);
    final m = RegExp(r'^\d+_(.+)$').firstMatch(b);
    return m?.group(1) ?? b;
  }

  static bool isImage(File f) =>
      const ['.jpg', '.jpeg', '.png', '.webp'].contains(p.extension(f.path).toLowerCase());

  /// Keeps letters, digits, dot, dash and underscore.
  static String safeName(String name) {
    final base = p.basename(name).replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    return base.isEmpty ? 'bill' : base;
  }

  /// Lets the user pick photos or PDFs and attaches them. Returns how many
  /// files were added.
  static Future<int> pickAndAdd(int txnId) async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Attach supplier bill',
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
    );
    var n = 0;
    for (final f in files) {
      await add(txnId, f.name, await f.readAsBytes());
      n++;
    }
    return n;
  }

  /// Lets the user pick photos ([images]) or documents without attaching
  /// them yet; a form attaches them once the document is saved.
  static Future<List<PendingFile>> pick({required bool images}) async {
    final files = await FilePicker.pickFiles(
      dialogTitle: images ? 'Add image' : 'Add document',
      type: FileType.custom,
      allowedExtensions: images ? const ['jpg', 'jpeg', 'png', 'webp', 'heic'] : const ['pdf'],
    );
    return [for (final f in files) PendingFile(f.name, await f.readAsBytes())];
  }

  /// Opens a file with the system viewer, or the share sheet on phones.
  static Future<void> open(File f) async {
    if (Platform.isAndroid || Platform.isIOS) {
      await SharePlus.instance.share(ShareParams(files: [XFile(f.path)]));
      return;
    }
    await launchUrl(Uri.file(f.path));
  }
}

/// A file picked in a form, attached when the document is saved.
class PendingFile {
  PendingFile(this.name, this.bytes);
  final String name;
  final List<int> bytes;
}

/// Refreshes attachment lists after a form attached or removed files.
void refreshAttachments(WidgetRef ref) => ref.read(_attachmentTick.notifier).bump();

/// Bumped after an attachment is added or removed, so lists refresh.
class _AttachmentTick extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final _attachmentTick = NotifierProvider<_AttachmentTick, int>(_AttachmentTick.new);

/// Attachments of one document.
final billAttachmentsProvider = FutureProvider.family<List<File>, int>((ref, txnId) {
  ref.watch(_attachmentTick);
  return BillAttachments.list(txnId);
});

/// Attaches files to [txnId] through the file picker and refreshes lists.
Future<void> attachBill(BuildContext context, WidgetRef ref, int txnId) async {
  if (!BillAttachments.supported) {
    showSnack(context, 'Attaching bills needs the phone or desktop app');
    return;
  }
  try {
    final n = await BillAttachments.pickAndAdd(txnId);
    ref.read(_attachmentTick.notifier).bump();
    if (n > 0 && context.mounted) showSnack(context, n == 1 ? 'Bill attached' : '$n files attached');
  } catch (e) {
    if (context.mounted) showSnack(context, 'Could not attach the file: $e');
  }
}

/// Panel listing a purchase's attached bill photos and PDFs, with
/// thumbnails, open, remove and an "Attach bill" button.
///
/// Area 2 owns this widget; the document detail screen can embed it for
/// purchase bills (see the PR notes).
class BillAttachmentsPanel extends ConsumerWidget {
  const BillAttachmentsPanel({super.key, required this.txnId, this.compact = false, this.title = 'Supplier bill'});
  final int txnId;
  final bool compact;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!BillAttachments.supported) return const SizedBox.shrink();
    final files = ref.watch(billAttachmentsProvider(txnId)).value ?? const <File>[];
    return Panel(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const IconBadge(Icons.attach_file_rounded, color: AppColors.violet, size: 32),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.tt.titleSmall),
              Text(
                files.isEmpty
                    ? 'Keep a photo or PDF of the bill. Files stay on this device only'
                    : '${files.length} file${files.length == 1 ? '' : 's'} attached, kept on this device only',
                style: context.tt.bodySmall,
              ),
            ]),
          ),
          FilledButton.tonalIcon(
            onPressed: () => attachBill(context, ref, txnId),
            icon: const Icon(Icons.add_a_photo_outlined, size: 18),
            label: Text(files.isEmpty ? 'Attach' : 'Add'),
          ),
        ]),
        if (files.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          SizedBox(
            height: compact ? 84 : 104,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: files.length,
              separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
              itemBuilder: (_, i) => _Thumb(
                file: files[i],
                size: compact ? 84 : 104,
                onRemove: () async {
                  final ok = await confirmDialog(context,
                      title: 'Remove attachment?',
                      message: 'The file is deleted from this device. The purchase entry stays.',
                      confirm: 'Remove');
                  if (!ok) return;
                  await BillAttachments.remove(files[i]);
                  ref.read(_attachmentTick.notifier).bump();
                },
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.file, required this.size, required this.onRemove});
  final File file;
  final double size;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final img = BillAttachments.isImage(file);
    return Tooltip(
      message: BillAttachments.displayName(file),
      child: Pressable(
        onTap: () => BillAttachments.open(file),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: context.cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(Radii.md),
            border: Border.all(color: context.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(fit: StackFit.expand, children: [
            if (img)
              Image.file(file, fit: BoxFit.cover, cacheWidth: (size * 2).round(),
                  errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined))
            else
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.picture_as_pdf_rounded, color: AppColors.negative, size: 30),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(BillAttachments.displayName(file),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: context.tt.labelSmall),
                ),
              ]),
            Positioned(
              top: 4,
              right: 4,
              child: Material(
                color: Colors.black.withValues(alpha: 0.45),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onRemove,
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close_rounded, size: 14, color: Colors.white),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Says where attached files are kept, on the phone forms.
class DeviceOnlyNote extends StatelessWidget {
  const DeviceOnlyNote({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.md),
        child: Text('Files stay on this device. They are not in backups or on your other devices.',
            style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
      );
}
