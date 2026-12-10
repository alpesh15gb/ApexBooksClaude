import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/indian_states.dart';
import '../../core/theme.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../pdf/pdf_actions.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import '../transactions/txn_tile.dart';
import 'party_form_screen.dart';

class PartyDetailScreen extends ConsumerWidget {
  const PartyDetailScreen({super.key, required this.partyId});
  final int partyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      builder: (s) {
        final p = s.partyById[partyId];
        if (p == null) {
          return const Scaffold(body: Center(child: Text('Party not found')));
        }
        return _PartyDetail(party: p, snapshot: s);
      },
    );
  }
}

class _PartyDetail extends ConsumerWidget {
  const _PartyDetail({required this.party, required this.snapshot});
  final Party party;
  final BooksSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = snapshot;
    final p = party;
    final bal = s.partyBalance[p.id] ?? 0;
    final txns = s.txns.where((t) => t.partyId == p.id).toList();
    final ledger = partyLedger(p, s.txns);
    final isSupplier = p.partyType == 'supplier';
    final cs = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(p.name),
          actions: [
            IconButton(
              tooltip: '$shareVerb statement',
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: () async {
                final business = await ref.read(businessProvider.future);
                await sharePartyStatement(business, p, ledger);
              },
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'edit') {
                  push(context, PartyFormScreen(party: p));
                } else if (v == 'delete') {
                  final ok = await confirmDialog(context,
                      title: 'Delete party?',
                      message: txns.isEmpty
                          ? 'This removes ${p.name}.'
                          : '${p.name} has transactions, so it will be hidden from lists instead of deleted.');
                  if (!ok) return;
                  await ref.read(partyRepoProvider).delete(p.id);
                  if (context.mounted) Navigator.pop(context);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Transactions'), Tab(text: 'Ledger')]),
        ),
        body: Column(
          children: [
            Container(
              width: double.infinity,
              color: cs.surface,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      InitialsAvatar(p.name, radius: 24),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (p.phone.isNotEmpty) Text(p.phone),
                            if (p.gstin.isNotEmpty)
                              Text('GSTIN ${p.gstin}', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                            if (p.stateCode.isNotEmpty)
                              Text(stateName(p.stateCode), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                          ],
                        ),
                      ),
                      BalanceText(bal, showLabel: true, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ],
                  ),
                  if (p.creditLimit > 0 && bal > p.creditLimit) ...[
                    const SizedBox(height: 8),
                    Text('Over credit limit of ${inr(p.creditLimit)}',
                        style: const TextStyle(color: AppColors.negative, fontSize: 12)),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: Icon(isSupplier ? Icons.shopping_cart_outlined : Icons.receipt_long),
                          label: Text(isSupplier ? 'New Purchase' : 'New Sale'),
                          onPressed: () => openNewTxn(
                              context, isSupplier ? TxnType.purchaseBill : TxnType.saleInvoice,
                              partyId: p.id),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          icon: Icon(bal < 0 ? Icons.north_east : Icons.south_west),
                          label: Text(bal < 0 || isSupplier ? 'Payment Out' : 'Payment In'),
                          onPressed: () => openNewTxn(
                              context, bal < 0 || isSupplier ? TxnType.paymentOut : TxnType.paymentIn,
                              partyId: p.id),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: TabBarView(
                children: [
                  txns.isEmpty
                      ? const EmptyState(icon: Icons.receipt_long, title: 'No transactions with this party yet')
                      : ListView.separated(
                          itemCount: txns.length,
                          separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
                          itemBuilder: (_, i) => TxnTile(txn: txns[i], snapshot: s),
                        ),
                  LedgerTable(entries: ledger),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Debit / credit / balance table used for party and account statements.
class LedgerTable extends StatelessWidget {
  const LedgerTable({super.key, required this.entries, this.debitLabel = 'Debit', this.creditLabel = 'Credit'});
  final List<LedgerEntry> entries;
  final String debitLabel;
  final String creditLabel;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const head = TextStyle(fontWeight: FontWeight.w700, fontSize: 12);
    return Column(
      children: [
        Container(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              const Expanded(flex: 4, child: Text('Particulars', style: head)),
              Expanded(flex: 2, child: Text(debitLabel, textAlign: TextAlign.right, style: head)),
              Expanded(flex: 2, child: Text(creditLabel, textAlign: TextAlign.right, style: head)),
              const Expanded(flex: 3, child: Text('Balance', textAlign: TextAlign.right, style: head)),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            itemCount: entries.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final e = entries[i];
              return InkWell(
                onTap: e.txn == null ? null : () => openTxn(context, e.txn!),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.label, style: const TextStyle(fontSize: 13)),
                            Text(dateShort(e.date), style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      Expanded(
                          flex: 2,
                          child: Text(e.debit == 0 ? '' : inrPlain(e.debit),
                              textAlign: TextAlign.right, style: const TextStyle(fontSize: 13))),
                      Expanded(
                          flex: 2,
                          child: Text(e.credit == 0 ? '' : inrPlain(e.credit),
                              textAlign: TextAlign.right, style: const TextStyle(fontSize: 13))),
                      Expanded(
                        flex: 3,
                        child: Text(
                          '${inrPlain(e.balance.abs())} ${e.balance >= 0 ? 'Dr' : 'Cr'}',
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
