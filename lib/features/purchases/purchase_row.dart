import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import 'bill_attachments.dart';
import 'purchase_logic.dart';

/// Status badge of a purchase-side document, or null when none applies.
Widget? purchaseBadge(Txn t, double due) {
  final type = typeOf(t);
  if (t.status == 'cancelled') return const Badge2('Cancelled', color: AppColors.muted);
  if (t.status == 'converted') return const Badge2('Converted', color: AppColors.positive);
  if (canBeOwed(t)) return StatusPill.pay(payStatus(t, due));
  if (type == TxnType.purchaseOrder) return const Badge2('Open', color: AppColors.accent);
  return null;
}

/// Title shown for a document in purchase lists.
String purchaseTitle(Txn t) {
  if (t.partyName.isNotEmpty) return t.partyName;
  if (t.category.isNotEmpty) return t.category;
  return typeOf(t).label;
}

/// One document in the purchases hub. Swipe right on a bill with money
/// owed to record a payment; swipe left to attach the supplier's bill.
class PurchaseRow extends ConsumerWidget {
  const PurchaseRow({
    super.key,
    required this.txn,
    required this.snapshot,
    this.selected = false,
    this.onTap,
  });

  final Txn txn;
  final BooksSnapshot snapshot;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = typeOf(txn);
    final due = snapshot.dueOf(txn);
    final active = txn.status == 'active';
    final canPay = canBeOwed(txn) && active && due > 0.009 && txn.partyId != null;
    final canAttach = takesBill(txn) && BillAttachments.supported;
    final files = canAttach ? (ref.watch(billAttachmentsProvider(txn.id)).value?.length ?? 0) : 0;
    final number = docNumber(txn);
    final sub = [
      if (type == TxnType.expense && txn.partyName.isNotEmpty && txn.category.isNotEmpty) txn.category,
      if (number.isNotEmpty) number,
      if (txn.refNo.isNotEmpty && txn.number != 0) 'Bill ${txn.refNo}',
      if ((type == TxnType.expense || type == TxnType.paymentOut) && !isUnpaidExpense(txn) && txn.paymentMode.isNotEmpty) txn.paymentMode,
    ].join(' · ');
    final badge = purchaseBadge(txn, due);

    Widget row = AnimatedContainer(
      duration: Motion.fast,
      decoration: BoxDecoration(
        color: selected ? context.cs.primary.withValues(alpha: context.isDark ? 0.16 : 0.07) : null,
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      child: ListRow(
        onTap: onTap ?? () => openTxn(context, txn),
        leading: IconBadge(iconFor(type), color: colorFor(type), size: 40),
        title: purchaseTitle(txn),
        subtitle: sub.isEmpty ? null : sub,
        badge: files > 0
            ? Icon(Icons.attach_file_rounded, size: 15, color: context.cs.onSurfaceVariant)
            : null,
        trailing: Text(
          inr(txn.total),
          style: context.tt.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: tabular,
            fontSize: 14.5,
            decoration: active ? null : TextDecoration.lineThrough,
            color: active ? null : context.cs.onSurfaceVariant,
          ),
        ),
        trailingSub: canBeOwed(txn) && active && due > 0.009 && due < txn.total - 0.009
            ? Text('Due ${inr(due)}', style: context.tt.bodySmall?.copyWith(color: AppColors.warning))
            : badge,
      ),
    );

    if (!canPay && !canAttach) return row;
    return Dismissible(
      key: ValueKey('purchase-${txn.id}'),
      direction: canPay
          ? (canAttach ? DismissDirection.horizontal : DismissDirection.startToEnd)
          : DismissDirection.endToStart,
      background: _SwipeBg(
          icon: Icons.north_east_rounded,
          label: 'Record payment',
          color: AppColors.positive,
          alignLeft: true),
      secondaryBackground: _SwipeBg(
          icon: Icons.add_a_photo_outlined, label: 'Attach bill', color: AppColors.violet, alignLeft: false),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd) {
          openNewTxn(context, TxnType.paymentOut, partyId: txn.partyId);
        } else {
          await attachBill(context, ref, txn.id);
        }
        return false;
      },
      child: row,
    );
  }
}

class _SwipeBg extends StatelessWidget {
  const _SwipeBg({required this.icon, required this.label, required this.color, required this.alignLeft});
  final IconData icon;
  final String label;
  final Color color;
  final bool alignLeft;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: alignLeft ? Alignment.centerLeft : Alignment.centerRight,
            end: alignLeft ? Alignment.centerRight : Alignment.centerLeft,
            colors: [color.withValues(alpha: 0.9), color.withValues(alpha: 0.0)],
          ),
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        padding: const EdgeInsets.symmetric(horizontal: Space.xl),
        alignment: alignLeft ? Alignment.centerLeft : Alignment.centerRight,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: Colors.white, size: 20),
          const SizedBox(width: Space.sm),
          Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        ]),
      );
}
