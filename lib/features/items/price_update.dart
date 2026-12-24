import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/repos.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';

/// Asks whether to take over the prices of a purchase bill just saved,
/// when they differ from the items' own: "Soap: ₹100 to ₹120". The sale
/// price can be changed there too. Does nothing when no price changed.
Future<void> offerPriceUpdates(BuildContext context, WidgetRef ref, int billId) async {
  final items = ref.read(itemRepoProvider);
  final changes = await ref.read(txnRepoProvider).purchasePriceChanges(billId);
  if (changes.isEmpty || !context.mounted) return;
  final picked = await showDialog<List<ItemsCompanion>>(
    context: context,
    builder: (_) => _PriceUpdateDialog(changes),
  );
  if (picked == null || picked.isEmpty) return;
  try {
    await items.saveAll(picked);
  } catch (e) {
    if (context.mounted) showSnack(context, 'The bill is saved, but the prices could not be updated: $e');
  }
}

class _PriceUpdateDialog extends ConsumerStatefulWidget {
  const _PriceUpdateDialog(this.changes);
  final List<PriceChange> changes;

  @override
  ConsumerState<_PriceUpdateDialog> createState() => _PriceUpdateDialogState();
}

class _PriceUpdateDialogState extends ConsumerState<_PriceUpdateDialog> {
  late final _on = [for (final _ in widget.changes) true];
  late final _sale = [
    for (final c in widget.changes) TextEditingController(text: numInput(c.item.salePrice)),
  ];

  @override
  void dispose() {
    for (final c in _sale) {
      c.dispose();
    }
    super.dispose();
  }

  void _update() => Navigator.pop(context, [
        for (final (i, c) in widget.changes.indexed)
          if (_on[i])
            ItemsCompanion(
              id: Value(c.item.id),
              purchasePrice: Value(c.price),
              salePrice: _sale[i].text == numInput(c.item.salePrice)
                  ? const Value.absent()
                  : Value(parseAmount(_sale[i].text)),
            ),
      ]);

  @override
  Widget build(BuildContext context) {
    final one = widget.changes.length == 1;
    final gst = ref.watch(businessProvider).value?.isGstRegistered ?? true;
    String basis(bool incl) => !gst ? '' : (incl ? ' with GST' : ' without GST');
    return AlertDialog(
      title: Text(one ? 'Update purchase price?' : 'Update purchase prices?'),
      scrollable: true,
      content: SizedBox(
        width: 400,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
              one
                  ? 'This bill has a different price for an item. Past profit stays as it was.'
                  : 'This bill has different prices for these items. Past profit stays as it was.',
              style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
          for (final (i, c) in widget.changes.indexed) ...[
            const SizedBox(height: Space.md),
            InkWell(
              onTap: one ? null : () => setState(() => _on[i] = !_on[i]),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: one ? 0 : kTapTarget),
                child: Row(children: [
                  if (!one) Checkbox(value: _on[i], onChanged: (v) => setState(() => _on[i] = v ?? false)),
                  Expanded(
                    child: Text(
                      '${c.item.name}: ${inr(c.item.purchasePrice)} to ${inr(c.price)}'
                      '${basis(c.item.purchasePriceInclTax)}',
                      style: context.tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ]),
              ),
            ),
            if (_on[i]) ...[
              const SizedBox(height: Space.sm),
              AmountField(
                key: Key('new-sale-price-$i'),
                controller: _sale[i],
                label: 'Sale price${basis(c.item.salePriceInclTax)}',
              ),
            ],
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Not now')),
        FilledButton(
          key: const Key('update-prices'),
          onPressed: _on.contains(true) ? _update : null,
          child: const Text('Update'),
        ),
      ],
    );
  }
}
