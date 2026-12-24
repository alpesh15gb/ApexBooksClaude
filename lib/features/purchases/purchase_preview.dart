import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../nav.dart';
import '../transactions/txn_form_screen.dart';
import 'bill_attachments.dart';
import 'purchase_logic.dart';
import 'purchase_row.dart';

/// Right-hand preview of the selected document on wide windows: the key
/// figure, supplier, lines, tax and the next actions, without leaving the
/// list.
class PurchasePreview extends ConsumerWidget {
  const PurchasePreview({super.key, required this.txn, required this.snapshot, this.onClose});
  final Txn txn;
  final BooksSnapshot snapshot;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = typeOf(txn);
    final due = snapshot.dueOf(txn);
    final active = txn.status == 'active';
    final detail = ref.watch(txnDetailProvider(txn.id)).value;
    final party = txn.partyId == null ? null : snapshot.partyById[txn.partyId];
    final account = snapshot.accountById[txn.accountId];
    final tax = txn.cgst + txn.sgst + txn.igst;
    final color = colorFor(type);
    final badge = purchaseBadge(txn, due);
    final canPay = canBeOwed(txn) && active && due > 0.009 && txn.partyId != null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.xxxl),
      children: [
        Row(children: [
          Expanded(child: Text('Preview', style: context.tt.labelLarge?.copyWith(color: context.cs.onSurfaceVariant))),
          if (onClose != null)
            IconButton(
              tooltip: 'Close preview',
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: onClose,
            ),
        ]),
        FadeSlideIn(
          key: ValueKey('preview-head-${txn.id}'),
          child: Panel(
            gradient: AppGradients.tint(color),
            padding: const EdgeInsets.all(Space.xl),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(iconFor(type), color: Colors.white, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      [type.label, if (docNumber(txn).isNotEmpty) docNumber(txn)].join(' · '),
                      style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                  ),
                  if (badge != null)
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(Radii.pill),
                      ),
                      child: badge,
                    ),
                ]),
                const SizedBox(height: Space.lg),
                MoneyText(inr(txn.total), size: 34, color: Colors.white),
                const SizedBox(height: Space.sm),
                Text(
                  [
                    dateFmt(txn.date),
                    if (canBeOwed(txn) && active && due > 0.009) 'To pay ${inr(due)}',
                    if (txn.dueDate != null && type == TxnType.purchaseBill) 'Due ${dateFmt(txn.dueDate!)}',
                  ].join(' · '),
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85)),
                ),
              ]),
            ),
          ),
        ),
        const SizedBox(height: Space.md),
        Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
          FilledButton.icon(
            onPressed: () => openTxn(context, txn),
            icon: const Icon(Icons.open_in_full_rounded, size: 18),
            label: const Text('Open'),
          ),
          if (canPay)
            FilledButton.tonalIcon(
              onPressed: () => openNewTxn(context, TxnType.paymentOut, partyId: txn.partyId),
              icon: const Icon(Icons.north_east_rounded, size: 18),
              label: const Text('Record payment'),
            ),
          if (type.convertsTo != null && active)
            FilledButton.tonalIcon(
              onPressed: () => push(context, TxnFormScreen(type: type.convertsTo!, convertFromId: txn.id)),
              icon: const Icon(Icons.transform_rounded, size: 18),
              label: Text('Convert to ${type.convertsTo!.shortLabel.toLowerCase()}'),
            ),
          if (txn.status != 'converted')
            OutlinedButton.icon(
              onPressed: () => editTxn(context, txn),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit'),
            ),
        ]),
        if (party != null || txn.partyName.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          Panel(
            onTap: party == null ? null : () => openParty(context, party.id),
            padding: const EdgeInsets.all(Space.lg),
            child: Row(children: [
              IconBadge(Icons.storefront_rounded, color: AppColors.sky, size: 36),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(txn.partyName, style: context.tt.titleSmall),
                  Text(
                    [
                      if ((party?.phone ?? txn.partyPhone).isNotEmpty) party?.phone ?? txn.partyPhone,
                      if (txn.partyGstin.isNotEmpty) 'GSTIN ${txn.partyGstin}',
                    ].join(' · ').ifEmpty(type.partyRole),
                    style: context.tt.bodySmall,
                  ),
                ]),
              ),
              if (party != null)
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_balanceLabel(snapshot.partyBalance[party.id] ?? 0), style: context.tt.labelSmall),
                  Text(inr((snapshot.partyBalance[party.id] ?? 0).abs()),
                      style: context.tt.titleSmall?.copyWith(
                          fontFeatures: tabular,
                          color: (snapshot.partyBalance[party.id] ?? 0) < 0
                              ? AppColors.negative
                              : AppColors.positive)),
                ]),
            ]),
          ),
        ],
        if (detail != null && detail.lines.isNotEmpty) ...[
          const SectionHeader('Items', padding: EdgeInsets.fromLTRB(Space.xs, Space.lg, Space.xs, Space.sm)),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: Space.xs),
            child: Column(children: [
              for (final l in detail.lines.take(8))
                ListRow(
                  dense: true,
                  title: l.name,
                  subtitle: '${qtyFmt(l.qty)} ${l.unit} × ${inr(l.rate)}${l.taxRate > 0 ? ' · GST ${gstPct(l.taxRate)}' : ''}',
                  trailing: inr(l.total),
                ),
              if (detail.lines.length > 8)
                Padding(
                  padding: const EdgeInsets.all(Space.sm),
                  child: Text('and ${detail.lines.length - 8} more', style: context.tt.bodySmall),
                ),
            ]),
          ),
        ],
        const SizedBox(height: Space.md),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
          child: Column(children: [
            if (tax > 0) ...[
              InfoRow('Taxable value', inr(txn.taxable)),
              if (txn.igst > 0) InfoRow('IGST', inr(txn.igst)),
              if (txn.cgst > 0) InfoRow('CGST', inr(txn.cgst)),
              if (txn.sgst > 0) InfoRow('SGST', inr(txn.sgst)),
            ],
            if (txn.category.isNotEmpty) InfoRow('Category', txn.category),
            if (type == TxnType.expense && txn.refNo.isNotEmpty) InfoRow('Supplier bill number', txn.refNo),
            if (account != null && (type.hasItems ? txn.paid > 0 : true))
              InfoRow(type.cashSign > 0 ? 'Received in' : 'Paid from', '${account.name} · ${txn.paymentMode}'),
            if (type.hasItems && txn.paid > 0) InfoRow('Paid at purchase', inr(txn.paid)),
            InfoRow('Total', inr(txn.total), emphasis: true),
          ]),
        ),
        if (txn.notes.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          Panel(child: Text(txn.notes, style: context.tt.bodyMedium)),
        ],
        if (takesBill(txn)) ...[
          const SizedBox(height: Space.md),
          BillAttachmentsPanel(txnId: txn.id, compact: true),
        ],
      ],
    );
  }

  static String _balanceLabel(double b) => b < 0 ? 'You owe' : b > 0 ? 'Owes you' : 'Settled';
}

String gstPct(double r) => '${r == r.roundToDouble() ? r.toInt() : r}%';

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
