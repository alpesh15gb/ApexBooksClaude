import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../core/theme.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import 'item_form_screen.dart';

final _itemHistoryProvider = FutureProvider.family<
    ({List<(Txn, TxnLine)> lines, List<StockAdjustment> adjustments}), int>((ref, itemId) async {
  ref.watch(dbVersionProvider);
  final db = ref.watch(databaseProvider);
  final lines = await (db.select(db.txnLines)..where((l) => l.itemId.equals(itemId))).get();
  final txns = await ref.watch(txnRepoProvider).all();
  final byId = {for (final t in txns) t.id: t};
  final pairs = [
    for (final l in lines)
      if (byId[l.txnId] != null) (byId[l.txnId]!, l),
  ]..sort((a, b) => b.$1.date.compareTo(a.$1.date));
  return (lines: pairs, adjustments: await ref.watch(itemRepoProvider).adjustments(itemId));
});

class ItemDetailScreen extends ConsumerWidget {
  const ItemDetailScreen({super.key, required this.itemId});
  final int itemId;

  Future<void> _adjust(BuildContext context, WidgetRef ref, Item item) async {
    final qty = TextEditingController();
    final note = TextEditingController();
    var add = true;
    var date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Adjust stock'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Add')),
                  ButtonSegment(value: false, label: Text('Reduce')),
                ],
                selected: {add},
                onSelectionChanged: (s) => set(() => add = s.first),
              ),
              const SizedBox(height: 12),
              AmountField(controller: qty, label: 'Quantity (${item.unit})', prefix: null, autofocus: true),
              const SizedBox(height: 12),
              DateField(label: 'Date', value: date, onChanged: (d) => set(() => date = d ?? date)),
              const SizedBox(height: 12),
              TextField(controller: note, decoration: const InputDecoration(labelText: 'Reason (optional)')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    final q = parseAmount(qty.text);
    if (ok == true && q > 0) {
      await ref.read(itemRepoProvider).adjustStock(item.id, add ? q : -q, date, note.text.trim());
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final history = ref.watch(_itemHistoryProvider(itemId));
    return AsyncBody(
      value: snap,
      builder: (s) {
        final item = s.itemById[itemId];
        if (item == null) return const Scaffold(body: Center(child: Text('Item not found')));
        final stock = s.stock[item.id] ?? 0;
        final isService = item.itemType == 'service';
        return Scaffold(
          appBar: AppBar(
            title: Text(item.name),
            actions: [
              IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => push(context, ItemFormScreen(item: item))),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v != 'delete') return;
                  final ok = await confirmDialog(context,
                      title: 'Delete item?',
                      message: 'Items used on documents are hidden instead of deleted, so old invoices stay intact.');
                  if (!ok) return;
                  await ref.read(itemRepoProvider).delete(item.id);
                  if (context.mounted) Navigator.pop(context);
                },
                itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('Delete'))],
              ),
            ],
          ),
          floatingActionButton: isService
              ? null
              : FloatingActionButton.extended(
                  heroTag: 'adjust',
                  onPressed: () => _adjust(context, ref, item),
                  icon: const Icon(Icons.tune),
                  label: const Text('Adjust stock'),
                ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      if (!isService)
                        Row(
                          children: [
                            const Expanded(child: Text('Stock in hand')),
                            Text('${qtyFmt(stock)} ${item.unit}',
                                style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: stock < 0 ? AppColors.negative : null)),
                          ],
                        ),
                      if (!isService) KeyValueRow('Stock value (at purchase price)', inr(stock * item.purchasePrice)),
                      KeyValueRow('Sale price', '${inr(item.salePrice)} ${item.salePriceInclTax ? '(incl. tax)' : '(excl. tax)'}'),
                      KeyValueRow('Purchase price', '${inr(item.purchasePrice)} ${item.purchasePriceInclTax ? '(incl. tax)' : '(excl. tax)'}'),
                      if (item.mrp > 0) KeyValueRow('MRP', inr(item.mrp)),
                      KeyValueRow('GST rate', rateLabel(item.taxRate)),
                      if (item.hsn.isNotEmpty) KeyValueRow(isService ? 'SAC' : 'HSN', item.hsn),
                      if (item.code.isNotEmpty) KeyValueRow('Item code', item.code),
                      if (item.category.isNotEmpty) KeyValueRow('Category', item.category),
                      if (!isService && item.lowStockAlert > 0)
                        KeyValueRow('Low stock alert', '${qtyFmt(item.lowStockAlert)} ${item.unit}'),
                    ],
                  ),
                ),
              ),
              const SectionTitle('History'),
              AsyncBody(
                value: history,
                builder: (h) {
                  final rows = <Widget>[];
                  if (!isService && item.openingStock != 0) {
                    rows.add(ListTile(
                      dense: true,
                      title: const Text('Opening stock'),
                      subtitle: Text(dateFmt(item.createdAt)),
                      trailing: Text('+${qtyFmt(item.openingStock)}'),
                    ));
                  }
                  for (final a in h.adjustments) {
                    rows.add(ListTile(
                      dense: true,
                      title: Text('Stock adjustment${a.note.isEmpty ? '' : ' · ${a.note}'}'),
                      subtitle: Text(dateFmt(a.date)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${a.qty > 0 ? '+' : ''}${qtyFmt(a.qty)}'),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () => ref.read(itemRepoProvider).deleteAdjustment(a.id),
                          ),
                        ],
                      ),
                    ));
                  }
                  for (final (t, l) in h.lines) {
                    final type = typeOf(t);
                    final sign = type.stockSign;
                    rows.add(ListTile(
                      dense: true,
                      onTap: () => openTxn(context, t),
                      title: Text('${type.shortLabel} ${docNumber(t)} · ${t.partyName.isEmpty ? 'Cash' : t.partyName}'),
                      subtitle: Text('${dateFmt(t.date)} · ${inr(l.rate)} each${t.status != 'active' ? ' · ${t.status}' : ''}'),
                      trailing: Text(
                        sign == 0 ? qtyFmt(l.qty) : '${sign > 0 ? '+' : '-'}${qtyFmt(l.qty)}',
                        style: TextStyle(
                            color: sign > 0 ? AppColors.positive : sign < 0 ? AppColors.negative : null,
                            fontWeight: FontWeight.w600),
                      ),
                    ));
                  }
                  if (rows.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No movements yet.'),
                    );
                  }
                  return Card(child: Column(children: rows));
                },
              ),
              const SizedBox(height: 80),
            ],
          ),
        );
      },
    );
  }
}
