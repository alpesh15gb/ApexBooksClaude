import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/form_drafts.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import 'txn_form_screen.dart';

/// "You have an unsaved sale": documents that were being typed when the app
/// was closed or the page was refreshed, with a button to carry on.
/// Shows nothing when there are none.
class UnsavedDocs extends ConsumerWidget {
  const UnsavedDocs({super.key, this.type, this.onContinue, this.padding = EdgeInsets.zero});

  /// Only documents of this type; all when null.
  final TxnType? type;

  /// Opens a draft; pushes the form when null.
  final ValueChanged<FormDraft>? onContinue;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(waitingDraftsProvider).value ?? const [];
    final drafts = [for (final d in all) if (type == null || d.type == type) d].take(3).toList();
    if (drafts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Panel(
        color: AppColors.warning.withValues(alpha: 0.08),
        padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xs),
        child: Column(children: [for (final d in drafts) _row(context, ref, d)]),
      ),
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, FormDraft d) {
    final n = d.lineCount;
    final detail = [
      if (d.party.isNotEmpty) d.party,
      if (n > 0) '$n ${n == 1 ? 'item' : 'items'}',
      TimeOfDay.fromDateTime(d.at).format(context),
    ].join(' · ');
    return Row(children: [
      const Icon(Icons.edit_note_rounded, color: AppColors.warning),
      const SizedBox(width: Space.sm),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Unsaved ${formTitle(d.type).toLowerCase()}',
                style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
            Text(detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
          ]),
        ),
      ),
      TextButton(
        key: ValueKey('continue-${d.type.name}'),
        onPressed: () => onContinue == null
            ? push(context, TxnFormScreen(type: d.type, draftId: d.id))
            : onContinue!(d),
        child: const Text('Continue'),
      ),
      IconButton(
        tooltip: 'Discard this unsaved ${formTitle(d.type).toLowerCase()}',
        icon: const Icon(Icons.close_rounded, size: 20),
        onPressed: () async {
          final ok = await confirmDialog(context,
              title: 'Discard it?', message: 'What you typed in it is lost.', confirm: 'Discard');
          if (!ok) return;
          await ref.read(formDraftsProvider)?.clear(d.id);
          ref.read(draftVersionProvider.notifier).bump();
        },
      ),
    ]);
  }
}
