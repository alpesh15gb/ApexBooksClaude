import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/gst.dart';
import '../../../ui/ui.dart';
import '../doc_draft.dart';

/// One line of a document on phones: name, quantity × price, discount and
/// GST, the line amount and a quantity stepper. Tap opens the line editor
/// ([showLineEditor]); swipe left removes it when [onRemove] is set. With no
/// [onTap], [onQty] or [onRemove] the card is read-only, as on a detail screen.
class LineItemCard extends StatelessWidget {
  const LineItemCard({
    super.key,
    required this.line,
    required this.interState,
    this.onTap,
    this.onQty,
    this.onRemove,
  });

  final LineDraft line;
  final bool interState;
  /// Opens the line editor; null makes the card read-only (no ripple).
  final VoidCallback? onTap;

  /// Quantity stepper; hidden when null.
  final ValueChanged<double>? onQty;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = line.calc(interState);
    final muted = context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant, fontSize: 13);
    final card = Material(
      color: context.panel,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kPhonePad, 12, kPhonePad, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text(line.name.isEmpty ? 'Unnamed line' : line.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.titleSmall?.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: Space.sm),
              Text(inr(c.total),
                  style: context.tt.titleSmall
                      ?.copyWith(fontSize: 15, fontWeight: FontWeight.w800, fontFeatures: tabular)),
            ]),
            if (line.description.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(line.description.trim(), maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
              ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Text(
                  [
                    '${qtyFmt(line.qty)}${line.unit.isEmpty ? '' : ' ${line.unit}'} × ${inr(line.rate)}',
                    if (line.discountPercent > 0) '${numInput(round2(line.discountPercent))}% off',
                    line.taxRate > 0 ? 'GST ${rateLabel(line.taxRate)}' : 'No GST',
                  ].join(' · '),
                  maxLines: 2,
                  style: muted,
                ),
              ),
              if (onQty != null) ...[
                const SizedBox(width: Space.sm),
                QtyStepper(
                  label: qtyFmt(line.qty),
                  onMinus: line.qty > 1 ? () => onQty!(line.qty - 1) : null,
                  onPlus: () => onQty!(line.qty + 1),
                ),
              ],
            ]),
          ]),
        ),
      ),
    );
    if (onRemove == null) return card;
    return Dismissible(
      key: ObjectKey(line),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onRemove!(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: Space.xl),
        color: AppColors.negative.withValues(alpha: 0.14),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.delete_outline_rounded, color: AppColors.negative),
          SizedBox(width: Space.xs),
          Text('Remove', style: TextStyle(color: AppColors.negative, fontWeight: FontWeight.w700)),
        ]),
      ),
      child: card,
    );
  }
}
