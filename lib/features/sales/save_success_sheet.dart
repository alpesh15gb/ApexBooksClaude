import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/providers.dart';
import '../../data/repos.dart';
import '../../data/txn_type.dart';
import '../../pdf/pdf_actions.dart' show shareVerb;
import '../../ui/ui.dart';
import '../../widgets/responsive.dart';
import '../transactions/txn_form_screen.dart';
import 'doc_actions.dart';
import 'sales_logic.dart';

/// Shown right after a document is saved: a check-mark animation, the
/// amount, and the next things people usually do.
Future<void> showSaveSuccessSheet(BuildContext context, WidgetRef ref, TxnWithLines doc) {
  final wide = MediaQuery.sizeOf(context).width >= 840;
  final sheet = _SavedSheet(doc: doc);
  if (wide) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(Space.xl),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: sheet),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => sheet,
  );
}

class _SavedSheet extends ConsumerWidget {
  const _SavedSheet({required this.doc});
  final TxnWithLines doc;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = doc.txn;
    final type = doc.type;
    final due = ref.watch(snapshotProvider).value?.dueOf(t) ?? (t.total - t.paid);
    final canPay = hasDue(type) && t.partyId != null && due > 0.009;
    // The sheet's own navigator context, so actions open on the screen below.
    final host = context;
    void close() => Navigator.of(host).pop();

    Widget action(IconData icon, String label, Color color, VoidCallback onTap) => Expanded(
          child: Pressable(
            onTap: onTap,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(Radii.md),
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.sm),
                  child: Column(children: [
                    IconBadge(icon, color: color, size: 48),
                    const SizedBox(height: 6),
                    Text(label, textAlign: TextAlign.center, style: context.tt.labelMedium),
                  ]),
                ),
              ),
            ),
          ),
        );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const _CheckMark(),
          const SizedBox(height: Space.lg),
          Text('${type.shortLabel} ${docNumber(t)} saved',
              textAlign: TextAlign.center, style: context.tt.titleLarge),
          const SizedBox(height: 4),
          Text(
            [
              t.partyName.isEmpty ? 'Cash sale' : t.partyName,
              inr(t.total),
              if (hasDue(type)) due > 0.009 ? '${inr(due)} due' : 'paid in full',
            ].join(' · '),
            textAlign: TextAlign.center,
            style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant),
          ),
          const SizedBox(height: Space.xl),
          Row(children: [
            if (type.hasItems)
              action(Icons.chat_rounded, 'WhatsApp', AppColors.accent,
                  () => guarded(host, () => whatsAppDoc(host, ref, doc))),
            action(Icons.picture_as_pdf_rounded, shareVerb == 'Save' ? 'Save PDF' : 'PDF', AppColors.negative,
                () => guarded(host, () => shareDocPdf(ref, doc))),
            action(Icons.print_rounded, 'Print', AppColors.sky, () => guarded(host, () => printDoc(ref, doc))),
            if (canPay)
              action(Icons.payments_rounded, type == TxnType.purchaseBill ? 'Pay' : 'Payment', AppColors.positive,
                  () {
                close();
                recordPaymentFor(host, doc, due);
              }),
          ]),
          const SizedBox(height: Space.xl),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: close,
                child: const Text('Done'),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: GradientButton(
                icon: Icons.add_rounded,
                label: 'New ${type.shortLabel.toLowerCase()}',
                onPressed: () {
                  final nav = Navigator.of(host);
                  nav.pop();
                  // Replace the detail screen with a fresh form.
                  nav.pushReplacement(MaterialPageRoute<void>(
                      builder: (_) => WideFrame(child: TxnFormScreen(type: type))));
                },
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// Green circle that pops in with a check mark drawn stroke by stroke.
class _CheckMark extends StatelessWidget {
  const _CheckMark();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: FadeSlideIn.enabled ? 0 : 1, end: 1),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) {
          final scale = Curves.elasticOut.transform((v * 1.4).clamp(0.0, 1.0)) * 0.25 + 0.75 * math.min(1, v * 2);
          return Transform.scale(
            scale: scale,
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: AppGradients.tint(AppColors.positive),
                boxShadow: Elevations.glow(AppColors.positive),
              ),
              child: CustomPaint(painter: _CheckPainter(((v - 0.35) / 0.65).clamp(0.0, 1.0))),
            ),
          );
        },
      );
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.progress);
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final p1 = Offset(size.width * 0.28, size.height * 0.52);
    final p2 = Offset(size.width * 0.44, size.height * 0.67);
    final p3 = Offset(size.width * 0.73, size.height * 0.36);
    final path = Path()..moveTo(p1.dx, p1.dy);
    final first = (p2 - p1).distance;
    final second = (p3 - p2).distance;
    final drawn = progress * (first + second);
    if (drawn <= first) {
      final q = Offset.lerp(p1, p2, drawn / first)!;
      path.lineTo(q.dx, q.dy);
    } else {
      path.lineTo(p2.dx, p2.dy);
      final q = Offset.lerp(p2, p3, (drawn - first) / second)!;
      path.lineTo(q.dx, q.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.progress != progress;
}
