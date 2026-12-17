import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../nav.dart';
import '../sales/sales_logic.dart';

export '../../ui/doc_style.dart';

/// Colour of a document status badge.
Color statusColor(DocStatus s) => switch (s) {
      DocStatus.paid => AppColors.positive,
      DocStatus.partial => AppColors.sky,
      DocStatus.unpaid => AppColors.warning,
      DocStatus.overdue => AppColors.negative,
      DocStatus.open => AppColors.brand,
      DocStatus.converted => AppColors.positive,
      DocStatus.cancelled => AppColors.muted,
      DocStatus.done => AppColors.accent,
    };

/// Small coloured badge for a document's status.
class DocStatusBadge extends StatelessWidget {
  const DocStatusBadge(this.status, {super.key});
  final DocStatus status;

  @override
  Widget build(BuildContext context) => Badge2(status.label, color: statusColor(status));
}

/// Title for a document row: the party, the accounts of a transfer, or the
/// category of an expense.
String txnTitle(Txn txn, BooksSnapshot snapshot) {
  final type = typeOf(txn);
  if (txn.partyName.isNotEmpty) return txn.partyName;
  if (type == TxnType.transfer) {
    return '${snapshot.accountById[txn.accountId]?.name ?? ''} → ${snapshot.accountById[txn.toAccountId]?.name ?? ''}';
  }
  if (txn.category.isNotEmpty) return txn.category;
  return type.hasItems ? 'Cash sale' : type.label;
}

/// One document in a list: type icon, party, number and date, amount, and
/// what is still due or its status.
class TxnTile extends StatelessWidget {
  const TxnTile({
    super.key,
    required this.txn,
    required this.snapshot,
    this.showType = true,
    this.selected = false,
    this.onTap,
  });

  final Txn txn;
  final BooksSnapshot snapshot;
  final bool showType;

  /// Highlights the row (the document open in the side preview).
  final bool selected;

  /// Defaults to opening the document.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final type = typeOf(txn);
    final due = snapshot.dueOf(txn);
    final status = docStatus(txn, due);
    final number = docNumber(txn);
    final cancelled = txn.status == 'cancelled';
    final subtitle = [
      if (showType) type.shortLabel,
      if (number.isNotEmpty) number,
      dateFmt(txn.date),
    ].join(' · ');
    final showDue = hasDue(type) && due > 0.009 && txn.status == 'active' && due < txn.total - 0.009;
    final row = ListRow(
      onTap: onTap ?? () => openTxn(context, txn),
      leading: IconBadge(iconFor(type), color: cancelled ? AppColors.muted : colorFor(type), size: 42),
      title: txnTitle(txn, snapshot),
      subtitle: subtitle,
      trailing: Text(
        inr(txn.total),
        style: context.tt.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          fontFeatures: tabular,
          fontSize: 14.5,
          color: cancelled ? context.cs.onSurfaceVariant : null,
          decoration: cancelled ? TextDecoration.lineThrough : null,
        ),
      ),
      trailingSub: showDue
          ? Text('${inr(due)} due',
              style: context.tt.labelSmall?.copyWith(
                  color: status == DocStatus.overdue ? AppColors.negative : AppColors.warning,
                  fontFeatures: tabular))
          : (status == DocStatus.done ? null : DocStatusBadge(status)),
    );
    if (!selected) return row;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.cs.primary.withValues(alpha: context.isDark ? 0.16 : 0.07),
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      child: row,
    );
  }
}

/// Colour family of a document status on phones (see the status colour
/// table in docs/MOBILE.md).
StatusTone docTone(DocStatus s) => switch (s) {
      DocStatus.paid => StatusTone.success,
      DocStatus.partial => StatusTone.warning,
      DocStatus.unpaid => StatusTone.info,
      DocStatus.overdue => StatusTone.danger,
      DocStatus.open => StatusTone.info,
      DocStatus.converted => StatusTone.neutral,
      DocStatus.cancelled => StatusTone.neutral,
      DocStatus.done => StatusTone.neutral,
    };

/// Phone status label for a document, or null when it has none worth
/// showing (payments and expenses are simply recorded).
StatusChip? docChip(DocStatus s) => s == DocStatus.done ? null : StatusChip(s.label, tone: docTone(s));

/// One document in a phone list: party (or account / category) in bold with
/// the amount, then number · date with the status chip.
class PhoneTxnRow extends StatelessWidget {
  const PhoneTxnRow({
    super.key,
    required this.txn,
    required this.snapshot,
    this.showType = false,
    this.onTap,
    this.onLongPress,
  });

  final Txn txn;
  final BooksSnapshot snapshot;
  final bool showType;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final type = typeOf(txn);
    final status = docStatus(txn, snapshot.dueOf(txn));
    final number = docNumber(txn);
    final cancelled = txn.status == 'cancelled';
    return PhoneListRow(
      title: txnTitle(txn, snapshot),
      subtitle: [
        if (showType) type.shortLabel,
        if (number.isNotEmpty) number,
        dateFmt(txn.date),
      ].join(' · '),
      amount: inr(txn.total),
      amountColor: cancelled ? context.cs.onSurfaceVariant : null,
      status: docChip(status),
      leading: showType
          ? IconBadge(iconFor(type), color: cancelled ? AppColors.muted : colorFor(type), size: 38)
          : null,
      onTap: onTap ?? () => openTxn(context, txn),
      onLongPress: onLongPress,
    );
  }
}
