import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/books_diff.dart';
import '../../data/sync/sync_service.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../settings/older_copies_screen.dart' show countsLabel;

/// Shows what this device and the other one have, and lets the user choose
/// which books to keep. Asks once more before anything is replaced.
Future<void> showConflict(BuildContext context, SyncService sync) async {
  final here = await showDialog<bool>(context: context, builder: (_) => _ConflictDialog(sync: sync));
  if (here == null || !context.mounted) return;
  final clash = sync.conflict;
  if (clash == null) return;
  final lost = here ? clash.diff.there : clash.diff.here;
  final own = countsLabel(documents: lost.ownDocuments, parties: lost.ownParties, items: lost.ownItems);
  final ok = await confirmDialog(
    context,
    title: here ? "Keep this device's books?" : "Use the other device's books?",
    message: [
      here
          ? "This device's books replace the ones on all your other devices."
          : "The other device's books replace the ones on this device.",
      if (own.isNotEmpty) '$own on ${here ? 'the other device' : 'this device'} will no longer be in your books.',
      'The books you replace are saved in your account. You can go back to them from '
          'Settings, Backup & restore, Older copies.',
    ].join(' '),
    confirm: here ? "Keep this device's" : "Use the other device's",
  );
  if (!ok) return;
  await (here ? sync.keepThisDevice() : sync.useServerBooks());
}

class _ConflictDialog extends StatelessWidget {
  const _ConflictDialog({required this.sync});
  final SyncService sync;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: sync,
        builder: (context, _) {
          final clash = sync.conflict;
          final close = TextButton(onPressed: () => Navigator.pop(context), child: const Text('Decide later'));
          if (clash == null) {
            return AlertDialog(
              content: Text(sync.state == SyncState.syncing ? 'Checking the books again…' : 'This is settled now.'),
              actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
            );
          }
          final other = clash.updatedBy.isEmpty ? 'The other device' : 'The other device (${clash.updatedBy})';
          final same = !clash.diff.here.hasOwn && !clash.diff.there.hasOwn;
          return AlertDialog(
            key: const Key('conflict-dialog'),
            insetPadding: const EdgeInsets.all(Space.lg),
            title: const Text('Two devices changed these books'),
            content: SizedBox(
              width: 620,
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  Text(same
                      ? 'The documents, parties and items are the same on both. Only settings or other '
                          'details differ. Choose which books to keep.'
                      : "The two can't be joined, so choose which books to keep. If you need something from the "
                          'other copy, note it down first and enter it again after.'),
                  const SizedBox(height: Space.lg),
                  LayoutBuilder(builder: (context, c) {
                    final a = _Side(
                      title: 'This device',
                      icon: Icons.devices_rounded,
                      side: clash.diff.here,
                      action: "Keep this device's",
                      actionKey: const Key('conflict-keep-here'),
                      onKeep: () => Navigator.pop(context, true),
                    );
                    final b = _Side(
                      title: other,
                      icon: Icons.cloud_rounded,
                      side: clash.diff.there,
                      action: "Use the other device's",
                      actionKey: const Key('conflict-use-other'),
                      onKeep: () => Navigator.pop(context, false),
                    );
                    return c.maxWidth < 480
                        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            a,
                            const SizedBox(height: Space.md),
                            b,
                          ])
                        : IntrinsicHeight(
                            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              Expanded(child: a),
                              const SizedBox(width: Space.md),
                              Expanded(child: b),
                            ]),
                          );
                  }),
                ]),
              ),
            ),
            actions: [close],
          );
        },
      );
}

class _Side extends StatelessWidget {
  const _Side({
    required this.title,
    required this.icon,
    required this.side,
    required this.action,
    required this.actionKey,
    required this.onKeep,
  });
  final String title;
  final IconData icon;
  final BooksSide side;
  final String action;
  final Key actionKey;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final muted = context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant);
    final own = countsLabel(documents: side.ownDocuments, parties: side.ownParties, items: side.ownItems);
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: context.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(icon, size: 20, color: context.cs.primary),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(title, style: context.tt.titleSmall)),
        ]),
        const SizedBox(height: Space.xs),
        Text(countsLabel(documents: side.documents, parties: side.parties, items: side.items, always: true),
            style: muted),
        const SizedBox(height: Space.sm),
        Text(own.isEmpty ? 'Nothing that the other one lacks.' : 'New or changed only here: $own.',
            style: context.tt.bodyMedium),
        for (final t in side.newest)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${typeOf(t).shortLabel} ${docNumber(t)}${isDeleted(t) ? ' (deleted)' : ''}',
                      style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  Text([if (t.partyName.isNotEmpty) t.partyName, dateFmt(t.date)].join(' · '), style: muted),
                ]),
              ),
              const SizedBox(width: Space.sm),
              Text(inr(t.total), style: context.tt.bodyMedium?.copyWith(fontFeatures: tabular)),
            ]),
          ),
        if (side.ownDocuments > side.newest.length)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Text('and ${side.ownDocuments - side.newest.length} more', style: muted),
          ),
        const SizedBox(height: Space.md),
        OutlinedButton(key: actionKey, onPressed: onKeep, child: Text(action, textAlign: TextAlign.center)),
      ]),
    );
  }
}
