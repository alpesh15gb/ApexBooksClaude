import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/gst.dart';
import '../../../ui/ui.dart';
import '../doc_draft.dart';
import 'line_grid.dart' show ReorderHandle;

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
    this.gst = true,
    this.handle,
  });

  /// Off for a business that isn't registered: says nothing about tax.
  final bool gst;

  /// Drag handle shown before the name.
  final Widget? handle;


  final LineDraft line;
  final bool interState;
  /// Opens the line editor; null makes the card read-only (no ripple).
  final VoidCallback? onTap;

  /// Quantity stepper; hidden when null.
  final ValueChanged<double>? onQty;
  final VoidCallback? onRemove;

  Widget _withHandle(Widget body) =>
      handle == null ? body : Row(children: [handle!, Expanded(child: body)]);

  @override
  Widget build(BuildContext context) {
    final c = line.calc(interState);
    final muted = context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant, fontSize: 13);
    final card = Material(
      color: context.panel,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(handle == null ? kPhonePad : 0, 12, kPhonePad, 12),
          child: _withHandle(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
                child: Text.rich(
                  TextSpan(text: [
                    '${qtyFmt(line.qty)}${line.unit.isEmpty ? '' : ' ${line.unit}'} × ${inr(line.rate)}',
                    if (line.discountPercent > 0) '${numInput(round2(line.discountPercent))}% off',
                    if (line.taxRate > 0) 'GST ${rateLabel(line.taxRate)}',
                  ].join(' · '), children: [
                    if (gst && line.taxRate <= 0) ...[
                      const TextSpan(text: ' · '),
                      const TextSpan(
                          text: 'No GST',
                          style: TextStyle(color: AppColors.warning, fontWeight: FontWeight.w700)),
                    ],
                  ]),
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
          ])),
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

/// The lines of a document on phones, which can be dragged into another
/// order by their handles.
class PhoneLines extends StatelessWidget {
  const PhoneLines({
    super.key,
    required this.lines,
    required this.interState,
    required this.onTap,
    required this.onQty,
    required this.onRemove,
    required this.onMove,
    this.gst = true,
  });

  final List<LineDraft> lines;
  final bool interState;
  final bool gst;
  final ValueChanged<LineDraft> onTap;
  final void Function(LineDraft line, double qty) onQty;
  final ValueChanged<LineDraft> onRemove;
  final void Function(int from, int to) onMove;

  @override
  Widget build(BuildContext context) => ReorderableListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        itemCount: lines.length,
        onReorderItem: onMove,
        itemBuilder: (context, i) {
          final l = lines[i];
          return Column(
            key: ObjectKey(l),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (i > 0) Divider(height: 1, thickness: 0.8, indent: kPhonePad, color: context.line),
              LineItemCard(
                line: l,
                interState: interState,
                gst: gst,
                handle: lines.length < 2
                    ? null
                    : ReorderHandle(index: i, count: lines.length, onMove: (to) => onMove(i, to)),
                onTap: () => onTap(l),
                onQty: (q) => onQty(l, q),
                onRemove: () => onRemove(l),
              ),
            ],
          );
        },
      );
}
