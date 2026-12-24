import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../nav.dart';

/// On an invoice or bill: the payments and notes that settled it. On a
/// payment or note: what it settled and what is left as an advance. Shows
/// nothing when there is nothing to tell.
class SettledBySection extends ConsumerWidget {
  const SettledBySection({super.key, required this.txn, required this.snapshot});
  final Txn txn;
  final BooksSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = typeOf(txn);
    if (!isActive(txn) || txn.partyId == null) return const SizedBox.shrink();
    final from = snapshot.settledBy(txn.id), to = snapshot.settles(txn.id);
    final isDoc = type == TxnType.saleInvoice || type == TxnType.purchaseBill || type == TxnType.expense;
    final used = to.fold<double>(0, (a, l) => a + l.amount);
    // Part of a payment can also have gone back as a refund; the party's
    // unused credit says how much is really still there.
    final free = (snapshot.settled.unused[txn.partyId] ?? 0).abs();
    final left = isDoc ? 0.0 : [round2(partyDelta(txn).abs() - used), free].reduce((a, b) => a < b ? a : b);
    if (from.isEmpty && to.isEmpty && left < 0.01) return const SizedBox.shrink();

    // An invoice is paid by others; everything else pays others. A bill can
    // do both when it is set off against an invoice.
    final setOff = type == TxnType.purchaseBill && to.any((l) => l.chosen);
    final rows = [
      for (final l in from) (l.sourceId, l.amount),
      for (final l in to) (l.docId, l.amount),
    ];
    final phone = isPhone(context);
    final children = <Widget>[
      for (final (id, amount) in rows) _row(context, id, amount),
      if (left > 0.009) _line(context, 'Left as advance', null, left, null),
      if (setOff)
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: phone ? Space.sm : 0),
            child: TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(0, kTapTarget)),
              onPressed: () => ref.read(txnRepoProvider).undoSetOff([txn.id]),
              icon: const Icon(Icons.undo_rounded, size: 18),
              label: const Text('Undo the set-off'),
            ),
          ),
        ),
    ];
    final title = isDoc ? 'Payments' : 'Settles';
    if (phone) return FormSection(title: title, children: children);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.lg),
      child: Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: Space.sm),
          ...children,
        ]),
      ),
    );
  }

  Widget _row(BuildContext context, int? id, double amount) {
    if (id == null) return _line(context, 'Opening balance', null, amount, null);
    final other = snapshot.txnById[id];
    if (other == null) return const SizedBox.shrink();
    final number = docNumber(other);
    return _line(context, '${typeOf(other).shortLabel}${number.isEmpty ? '' : ' $number'}', dateFmt(other.date),
        amount, () => openTxn(context, other));
  }

  Widget _line(BuildContext context, String title, String? date, double amount, VoidCallback? onTap) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kTapTarget),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: isPhone(context) ? kPhonePad : 0, vertical: 6),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium),
                    if (date != null) Text(date, style: context.tt.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              Text(inr(amount), style: context.tt.titleSmall?.copyWith(fontFeatures: tabular)),
              if (onTap != null)
                Icon(Icons.chevron_right_rounded, size: 20, color: context.cs.onSurfaceVariant),
            ]),
          ),
        ),
      );
}
