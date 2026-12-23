import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/books.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import '../sales/doc_actions.dart';

/// Deleted documents. They count for nothing, keep their number and lines,
/// and stay until restored or deleted for good.
class RecycleBinScreen extends ConsumerWidget {
  const RecycleBinScreen({super.key});

  Future<void> _empty(BuildContext context, WidgetRef ref, List<Txn> docs) async {
    final n = docs.length == 1 ? '1 document' : '${docs.length} documents';
    final ok = await confirmDialog(context,
        title: 'Empty the recycle bin?',
        message: '$n will be deleted for good, with their attached files. This can\'t be undone.',
        confirm: 'Delete $n');
    if (!ok) return;
    await eraseDocs(ref, docs);
    if (context.mounted) showSnack(context, 'Recycle bin emptied');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recycle bin'),
        actions: [
          if (snap.value?.deleted.isNotEmpty ?? false)
            TextButton(
              key: const Key('empty-bin'),
              onPressed: () => _empty(context, ref, snap.requireValue.deleted),
              child: const Text('Empty bin'),
            ),
          const SizedBox(width: Space.sm),
        ],
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          if (s.deleted.isEmpty) {
            return const EmptyIllustration(
              icon: Icons.delete_outline_rounded,
              title: 'Nothing here',
              message: 'Documents you delete come here first, so you can bring them back.',
            );
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: Space.xxxl),
                itemCount: s.deleted.length + 1,
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.md),
                      child: Text(
                        'These don\'t count in balances, stock or reports. They stay here until you restore them or empty the bin.',
                        style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant),
                      ),
                    );
                  }
                  final t = s.deleted[i - 1];
                  final type = typeOf(t);
                  final number = docNumber(t);
                  final name = t.partyName.isNotEmpty
                      ? t.partyName
                      : t.category.isNotEmpty
                          ? t.category
                          : type.label;
                  return ListRow(
                    key: Key('bin-${t.id}'),
                    leading: IconBadge(iconFor(type), color: colorFor(type), size: 38),
                    title: name,
                    subtitle: [
                      number.isEmpty ? type.shortLabel : '${type.shortLabel} $number',
                      inr(t.total),
                      'deleted ${dateFmt(t.updatedAt)}',
                    ].join(' · '),
                    trailing: TextButton(
                      key: Key('restore-${t.id}'),
                      onPressed: () => guarded(context, () => restoreDoc(context, ref, t)),
                      child: const Text('Restore'),
                    ),
                    onTap: () => openTxn(context, t),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
