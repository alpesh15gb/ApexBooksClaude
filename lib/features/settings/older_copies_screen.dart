import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/backup.dart';
import '../../data/providers.dart';
import '../../data/safety_copies.dart';
import '../../data/sync/sync_api.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';

/// "3 documents, 1 party and 2 items". Empty when there are none.
String countsLabel({int documents = 0, int parties = 0, int items = 0, bool always = false}) {
  final parts = [
    if (documents > 0 || always) '$documents ${documents == 1 ? 'document' : 'documents'}',
    if (parties > 0 || always) '$parties ${parties == 1 ? 'party' : 'parties'}',
    if (items > 0 || always) '$items ${items == 1 ? 'item' : 'items'}',
  ];
  if (parts.length < 2) return parts.join();
  return '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
}

String summaryLabel(BackupSummary s) =>
    countsLabel(documents: s.txns, parties: s.parties, items: s.items, always: true);

/// Whether replacing the open company's books reaches other devices too.
bool replacesEverywhere(WidgetRef ref) {
  final companies = ref.read(companyManagerProvider);
  return companies != null && (ref.read(syncServiceProvider)?.isOnServer(companies.current) ?? false);
}

/// What to tell the user before their books are replaced: whether it reaches
/// other devices, and whether they can go back.
String replaceWarning(WidgetRef ref) => [
      if (replacesEverywhere(ref))
        'These books are in your account, so they are replaced on all your devices.',
      if (ref.read(companyManagerProvider) != null)
        'A copy of the books as they are now is kept on this device, under Older copies, so you can go back.'
      else
        'This cannot be undone.',
    ].join(' ');

/// Keeps a copy of the open books before [reason] replaces them. Throws when
/// that fails, so nothing is replaced without a way back.
Future<void> keepSafetyCopy(WidgetRef ref, String reason) async {
  final copies = ref.read(companyManagerProvider)?.safetyCopies();
  if (copies == null) return;
  try {
    await copies.keep(ref.read(databaseProvider), reason);
  } catch (e) {
    debugPrint('Safety copy failed: $e');
    throw const FormatException("Couldn't keep a copy of your books first, so nothing was changed. "
        'Free up some space on this device and try again.');
  }
}

typedef _Copy = ({
  DateTime at,
  String title,
  String subtitle,
  IconData icon,
  Future<String> Function() read,
});

/// Older copies of the open company's books: the ones kept on this device
/// before a restore or an import, and the ones in the account.
class OlderCopiesScreen extends ConsumerStatefulWidget {
  const OlderCopiesScreen({super.key});

  @override
  ConsumerState<OlderCopiesScreen> createState() => _OlderCopiesScreenState();
}

class _OlderCopiesScreenState extends ConsumerState<OlderCopiesScreen> {
  List<_Copy>? _here;
  List<_Copy>? _inAccount;
  String? _accountError;
  bool _busy = false;

  bool get _synced => replacesEverywhere(ref);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final copies = ref.read(companyManagerProvider)?.safetyCopies();
    final here = [for (final c in await copies?.list() ?? const <SafetyCopy>[]) _local(copies!, c)];
    if (!mounted) return;
    setState(() {
      _here = here;
      _accountError = null;
    });
    if (!_synced) return;
    final sync = ref.read(syncServiceProvider)!;
    try {
      final now = sync.linkFor(sync.manager.current.id)?.version;
      final all = await sync.olderCopies();
      if (!mounted) return;
      setState(() => _inAccount = [
            for (final c in all)
              // The books as they are in the account now aren't an older copy.
              if (c.replaced || c.version != now)
                (
                  at: c.at,
                  title: c.replaced ? 'Set aside when two devices had changes' : 'Saved to your account',
                  subtitle: c.device.isEmpty ? _when(c.at) : '${_when(c.at)} · from ${c.device}',
                  icon: c.replaced ? Icons.call_split_rounded : Icons.cloud_done_rounded,
                  read: () => sync.readOlderCopy(c),
                ),
          ]);
    } on OfflineException {
      if (mounted) setState(() => _accountError = "You're offline, so the copies in your account can't be shown.");
    } on ApiException catch (e) {
      if (mounted) setState(() => _accountError = e.message);
    } catch (e) {
      debugPrint('Older copies: $e');
      if (mounted) setState(() => _accountError = "Couldn't get the copies in your account. Try again later.");
    }
  }

  _Copy _local(SafetyCopies copies, SafetyCopy c) => (
        at: c.at,
        title: c.reason,
        subtitle: '${_when(c.at)} · ${summaryLabel(c.summary)}',
        icon: Icons.history_rounded,
        read: () => copies.read(c),
      );

  static String _when(DateTime at) => DateFormat('dd MMM yyyy, h:mm a').format(at);

  Future<void> _restore(_Copy copy) async {
    setState(() => _busy = true);
    try {
      final json = await copy.read();
      final s = inspectBackup(json);
      if (!mounted) return;
      final ok = await confirmDialog(
        context,
        title: 'Go back to this copy?',
        message: 'The copy from ${_when(copy.at)} has ${summaryLabel(s)}. '
            'It replaces the books you have now. ${replaceWarning(ref)}',
        confirm: 'Go back to it',
      );
      if (!ok || !mounted) return;
      await keepSafetyCopy(ref, 'Before going back to an older copy');
      await restoreBackup(ref.read(databaseProvider), json);
      await _load();
      if (mounted) showSnack(context, 'Your books are back to ${_when(copy.at)}');
    } on FormatException catch (e) {
      if (mounted) showSnack(context, e.message);
    } on OfflineException {
      if (mounted) showSnack(context, "Couldn't reach the server. Try again when you're online.");
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      debugPrint('Restoring an older copy failed: $e');
      if (mounted) showSnack(context, "Couldn't open that copy. Nothing was changed.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final here = _here, inAccount = _inAccount;
    Widget note(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(Space.md, Space.xs, Space.md, Space.md),
          child: Text(text, style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
        );
    Widget group(String title, List<Widget> children) => Padding(
          padding: const EdgeInsets.only(bottom: Space.lg),
          child: Panel(
            padding: const EdgeInsets.all(Space.sm),
            child: Material(type: MaterialType.transparency, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, Space.xs),
                child: Text(title, style: context.tt.titleMedium),
              ),
              ...children,
            ])),
          ),
        );
    List<Widget> rows(List<_Copy> copies) => [
          for (final c in copies)
            // Not a ListRow: these lines wrap, so the counts stay readable
            // on a small phone.
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Space.md),
              leading: IconBadge(c.icon, color: AppColors.brand, size: 40),
              title: Text(c.title, style: context.tt.titleSmall),
              subtitle: Text(c.subtitle),
              trailing: Icon(Icons.settings_backup_restore_rounded, color: context.cs.onSurfaceVariant),
              onTap: _busy ? null : () => _restore(c),
            ),
        ];

    return AppPage(
      title: 'Older copies',
      subtitle: 'Go back to how your books were',
      maxWidth: 720,
      children: [
        if (_busy) const Padding(padding: EdgeInsets.only(bottom: Space.md), child: LinearProgressIndicator()),
        group('On this device', [
          if (here == null)
            const Padding(padding: EdgeInsets.all(Space.md), child: LinearProgressIndicator())
          else if (here.isEmpty)
            note('Nothing yet. A copy is kept here before a restore or an import replaces your books. '
                'The last three stay.')
          else
            ...rows(here),
        ]),
        if (_synced)
          group('In your account', [
            if (_accountError != null) ...[
              note(_accountError!),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(onPressed: _load, child: const Text('Try again')),
              ),
            ] else if (inAccount == null)
              const Padding(padding: EdgeInsets.all(Space.md), child: LinearProgressIndicator())
            else if (inAccount.isEmpty)
              note('Nothing yet. Every time your books sync, the version before is kept for a while.')
            else
              ...rows(inAccount),
          ]),
      ],
    );
  }
}
