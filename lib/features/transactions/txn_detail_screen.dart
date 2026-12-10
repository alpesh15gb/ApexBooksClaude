import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/amount_in_words.dart';
import '../../core/format.dart';
import '../../core/gst.dart';
import '../../core/indian_states.dart';
import '../../core/theme.dart';
import '../../data/books.dart';
import '../../data/providers.dart';
import '../../data/repos.dart';
import '../../data/txn_type.dart';
import '../../pdf/pdf_actions.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import 'payment_form_screen.dart';
import 'txn_form_screen.dart';

class TxnDetailScreen extends ConsumerWidget {
  const TxnDetailScreen({super.key, required this.txnId});
  final int txnId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doc = ref.watch(txnDetailProvider(txnId));
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: doc,
      builder: (d) {
        if (d == null) {
          return Scaffold(appBar: AppBar(), body: const Center(child: Text('This entry was deleted')));
        }
        return AsyncBody(value: snap, builder: (s) => _Detail(doc: d, snapshot: s));
      },
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({required this.doc, required this.snapshot});
  final TxnWithLines doc;
  final BooksSnapshot snapshot;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(context,
        title: 'Delete ${doc.type.shortLabel}?',
        message: 'This permanently removes ${docNumber(doc.txn)} and updates balances and stock.');
    if (!ok) return;
    await ref.read(txnRepoProvider).delete(doc.txn.id);
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = doc.txn;
    final type = doc.type;
    final s = snapshot;
    final cs = Theme.of(context).colorScheme;
    final due = s.dueOf(t);
    final number = docNumber(t);
    final canPay = (type == TxnType.saleInvoice || type == TxnType.purchaseBill) &&
        t.status == 'active' &&
        t.partyId != null &&
        due > 0.009;

    return Scaffold(
      appBar: AppBar(
        title: Text('${type.shortLabel} ${number.isEmpty ? '' : number}'.trim()),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: t.status == 'converted' ? null : () => editTxn(context, t),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'print':
                  await printDocumentPdf(await ref.read(businessProvider.future), doc);
                case 'return':
                  push(context, TxnFormScreen(
                      type: type == TxnType.saleInvoice ? TxnType.saleReturn : TxnType.purchaseReturn,
                      returnOfId: t.id));
                case 'duplicate':
                  push(context, TxnFormScreen(type: type, convertFromIdForCopy: t.id));
                case 'cancel':
                  await ref.read(txnRepoProvider).setStatus(t.id, 'cancelled');
                case 'restore':
                  await ref.read(txnRepoProvider).setStatus(t.id, 'active');
                case 'delete':
                  if (context.mounted) await _delete(context, ref);
              }
            },
            itemBuilder: (_) => [
              if (type.hasItems) const PopupMenuItem(value: 'print', child: Text('Print')),
              if (type == TxnType.saleInvoice || type == TxnType.purchaseBill)
                PopupMenuItem(
                    value: 'return',
                    child: Text(type == TxnType.saleInvoice ? 'Create credit note' : 'Create debit note')),
              if (type.hasItems) const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
              if (t.status == 'active' && !type.isDraftLike)
                const PopupMenuItem(value: 'cancel', child: Text('Mark cancelled')),
              if (t.status == 'cancelled') const PopupMenuItem(value: 'restore', child: Text('Restore')),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              if (type.hasItems)
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Share PDF'),
                    onPressed: () async =>
                        shareDocumentPdf(await ref.read(businessProvider.future), doc),
                  ),
                ),
              if (type.convertsTo != null && t.status == 'active') ...[
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.transform),
                    label: Text('Convert to ${type.convertsTo!.shortLabel}'),
                    onPressed: () => push(context, TxnFormScreen(type: type.convertsTo!, convertFromId: t.id)),
                  ),
                ),
              ],
              if (canPay) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.payments_outlined),
                    label: Text(type == TxnType.saleInvoice ? 'Receive payment' : 'Make payment'),
                    onPressed: () => push(
                        context,
                        PaymentFormScreen(
                          type: type == TxnType.saleInvoice ? TxnType.paymentIn : TxnType.paymentOut,
                          partyId: t.partyId,
                          amount: due,
                          note: 'Against $number',
                        )),
                  ),
                ),
              ],
              if (!type.hasItems)
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit'),
                    onPressed: () => editTxn(context, t),
                  ),
                ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (t.status != 'active')
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                color: t.status == 'cancelled' ? AppColors.negative.withValues(alpha: 0.08) : AppColors.positive.withValues(alpha: 0.08),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(t.status == 'cancelled' ? Icons.block : Icons.check_circle_outline),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(t.status == 'cancelled'
                            ? 'Cancelled. It no longer affects balances, stock or reports.'
                            : 'Converted into ${type.convertsTo?.shortLabel.toLowerCase() ?? 'another document'}.'),
                      ),
                      if (t.linkedTxnId != null)
                        TextButton(
                          onPressed: () => push(context, TxnDetailScreen(txnId: t.linkedTxnId!)),
                          child: const Text('Open'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(type.label.toUpperCase(),
                                style: TextStyle(fontSize: 11, letterSpacing: 0.8, color: cs.primary, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text(t.partyName.isNotEmpty
                                    ? t.partyName
                                    : type == TxnType.transfer
                                        ? 'Transfer'
                                        : (t.category.isEmpty ? type.label : t.category),
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                            if (t.partyGstin.isNotEmpty) Text('GSTIN ${t.partyGstin}', style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                      if (type == TxnType.saleInvoice || type == TxnType.purchaseBill)
                        StatusPill.pay(payStatus(t, due)),
                    ],
                  ),
                  const Divider(height: 24),
                  Wrap(
                    spacing: 24,
                    runSpacing: 8,
                    children: [
                      if (number.isNotEmpty) _Meta('Number', number),
                      _Meta('Date', dateFmt(t.date)),
                      if (t.dueDate != null) _Meta(type == TxnType.estimate ? 'Valid till' : 'Due date', dateFmt(t.dueDate!)),
                      if (t.refNo.isNotEmpty && t.number != 0) _Meta('Reference', t.refNo),
                      if (type.hasItems && t.placeOfSupply.isNotEmpty) _Meta('Place of supply', stateName(t.placeOfSupply)),
                      if (!type.hasItems && t.accountId != null)
                        _Meta(type == TxnType.transfer ? 'From' : 'Account', s.accountById[t.accountId]?.name ?? ''),
                      if (type == TxnType.transfer) _Meta('To', s.accountById[t.toAccountId]?.name ?? ''),
                      if (!type.hasItems && type != TxnType.transfer) _Meta('Mode', t.paymentMode),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (type.hasItems) ...[
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  for (var i = 0; i < doc.lines.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      title: Text(doc.lines[i].name),
                      subtitle: Text(
                          '${qtyFmt(doc.lines[i].qty)} ${doc.lines[i].unit} × ${inr(doc.lines[i].rate)}'
                          '${doc.lines[i].hsn.isEmpty ? '' : ' · HSN ${doc.lines[i].hsn}'}'
                          ' · GST ${rateLabel(doc.lines[i].taxRate)}'),
                      trailing: Text(inr(doc.lines[i].total), style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    if (t.discount > 0) KeyValueRow('Discount', '- ${inr(t.discount)}'),
                    KeyValueRow('Taxable value', inr(t.taxable)),
                    if (t.interState)
                      KeyValueRow('IGST', inr(t.igst))
                    else ...[
                      KeyValueRow('CGST', inr(t.cgst)),
                      KeyValueRow('SGST', inr(t.sgst)),
                    ],
                    if (t.additionalCharges != 0) KeyValueRow('Additional charges', inr(t.additionalCharges)),
                    if (t.roundOff != 0) KeyValueRow('Round off', inr(t.roundOff)),
                    const Divider(),
                    KeyValueRow('Total', inr(t.total), bold: true),
                    if (!type.isDraftLike) ...[
                      KeyValueRow(type.paidLabel, inr(t.paid)),
                      if (type == TxnType.saleInvoice || type == TxnType.purchaseBill)
                        KeyValueRow('Balance due', inr(due),
                            bold: true, color: due > 0.009 ? AppColors.negative : AppColors.positive),
                    ],
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(amountInWords(t.total),
                          style: TextStyle(fontStyle: FontStyle.italic, color: cs.onSurfaceVariant, fontSize: 12)),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    KeyValueRow('Amount', inr(t.total), bold: true),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(amountInWords(t.total),
                          style: TextStyle(fontStyle: FontStyle.italic, color: cs.onSurfaceVariant, fontSize: 12)),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (t.notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(
              child: ListTile(title: const Text('Notes'), subtitle: Text(t.notes)),
            ),
          ],
          if (type.isPayment && t.partyId != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Payments settle the oldest open ${type == TxnType.paymentIn ? 'invoices' : 'bills'} of this party first.',
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      );
}
