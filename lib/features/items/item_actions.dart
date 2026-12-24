import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';

/// Shows [message] with an Undo button.
void showUndo(ScaffoldMessengerState messenger, String message, Future<void> Function() undo) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    persist: false,
    content: Text(message),
    action: SnackBarAction(label: 'Undo', onPressed: undo),
  ));

/// Asks, then deletes [item], or hides it when it is on documents. The
/// message afterwards can undo either. Returns whether it was deleted.
Future<bool> deleteItem(BuildContext context, WidgetRef ref, Item item) async {
  final ok = await confirmDialog(context,
      title: 'Delete item?',
      message: 'Items used on documents are hidden instead of deleted, so old invoices stay intact.');
  if (!ok || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  final repo = ref.read(itemRepoProvider);
  // Deleting the item takes its adjustments along.
  final adjustments = await repo.adjustments(item.id);
  final removed = await repo.delete(item.id);
  showUndo(
    messenger,
    removed ? '${item.name} deleted' : '${item.name} hidden. Find it under Hidden in Items.',
    () => removed ? repo.undoDelete(item, adjustments) : repo.setActive(item.id, true),
  );
  return true;
}

/// Brings a hidden item back into lists and pickers.
Future<void> showItemAgain(BuildContext context, WidgetRef ref, Item item) async {
  final messenger = ScaffoldMessenger.of(context);
  final repo = ref.read(itemRepoProvider);
  await repo.setActive(item.id, true);
  showUndo(messenger, '${item.name} is back in your items', () => repo.setActive(item.id, false));
}
