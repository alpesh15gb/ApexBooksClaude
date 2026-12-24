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

/// Sales that charged GST. For a business without a GSTIN these need a look,
/// because only a registered business may collect GST.
List<Txn> taxedWithoutGstin(BooksSnapshot? s) => [
      for (final t in s?.txns ?? const <Txn>[])
        if (t.status == 'active' &&
            const [TxnType.saleInvoice, TxnType.saleReturn, TxnType.estimate].contains(typeOf(t)) &&
            t.cgst + t.sgst + t.igst > 0)
          t,
    ];

class TaxedDocsScreen extends ConsumerWidget {
  const TaxedDocsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Sales with GST')),
        body: AsyncBody(
          value: ref.watch(snapshotProvider),
          builder: (s) {
            final docs = taxedWithoutGstin(s);
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: ListView.builder(
                  itemCount: docs.length + 1,
                  itemBuilder: (context, i) {
                    if (i == 0) {
                      return Padding(
                        padding: const EdgeInsets.all(Space.lg),
                        child: Text(
                          'Only a business registered for GST may charge it. These were made with GST and still '
                          'print that way, because that is what the customer received. Ask your accountant '
                          'whether to correct them. If you are registered, add your GSTIN in the business profile.',
                          style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant),
                        ),
                      );
                    }
                    final t = docs[i - 1];
                    return ListRow(
                      leading: IconBadge(iconFor(typeOf(t)), color: colorFor(typeOf(t)), size: 38),
                      title: t.partyName.isEmpty ? typeOf(t).cashName : t.partyName,
                      subtitle: 'GST ${inr(t.cgst + t.sgst + t.igst)} · ${docNumber(t)} · ${dateFmt(t.date)}',
                      trailing: inr(t.total),
                      onTap: () => openTxn(context, t),
                    );
                  },
                ),
              ),
            );
          },
        ),
      );
}
