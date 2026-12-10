import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import '../../ui/doc_style.dart';
export '../../ui/doc_style.dart';




class TxnTile extends StatelessWidget {
  const TxnTile({super.key, required this.txn, required this.snapshot, this.showType = true});

  final Txn txn;
  final BooksSnapshot snapshot;
  final bool showType;

  @override
  Widget build(BuildContext context) {
    final type = typeOf(txn);
    final cs = Theme.of(context).colorScheme;
    final title = txn.partyName.isNotEmpty
        ? txn.partyName
        : type == TxnType.transfer
            ? '${snapshot.accountById[txn.accountId]?.name ?? ''} → ${snapshot.accountById[txn.toAccountId]?.name ?? ''}'
            : (txn.category.isNotEmpty ? txn.category : (type.hasItems ? 'Cash sale' : type.label));
    final number = docNumber(txn);
    final subtitle = [
      if (showType) type.shortLabel,
      if (number.isNotEmpty) number,
      dateFmt(txn.date),
    ].join(' · ');
    Widget? badge;
    if (txn.status == 'cancelled') {
      badge = const StatusPill(label: 'Cancelled', color: Colors.grey);
    } else if (txn.status == 'converted') {
      badge = const StatusPill(label: 'Converted', color: AppColors.positive);
    } else if (type == TxnType.saleInvoice || type == TxnType.purchaseBill) {
      final due = snapshot.dueOf(txn);
      badge = StatusPill.pay(payStatus(txn, due));
    } else if (type.isDraftLike) {
      badge = const StatusPill(label: 'Open', color: AppColors.brand);
    }
    final due = snapshot.dueOf(txn);
    return ListTile(
      onTap: () => openTxn(context, txn),
      leading: TileIcon(iconFor(type), color: colorFor(type)),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(inr(txn.total),
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  decoration: txn.status == 'cancelled' ? TextDecoration.lineThrough : null)),
          const SizedBox(height: 2),
          if ((type == TxnType.saleInvoice || type == TxnType.purchaseBill) &&
              due > 0.009 &&
              txn.status == 'active')
            Text('Due ${inr(due)}', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant))
          else
            ?badge,
        ],
      ),
    );
  }
}
