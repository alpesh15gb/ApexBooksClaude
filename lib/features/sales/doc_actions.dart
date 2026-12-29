import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/repos.dart';
import '../../data/txn_type.dart';
import '../../pdf/invoice_pdf.dart';
import '../../pdf/pdf_actions.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import '../purchases/bill_attachments.dart';
import '../sharing/share_actions.dart';
import '../transactions/doc_guards.dart';
import '../transactions/payment_form_screen.dart';
import '../transactions/txn_form_screen.dart';
import 'sales_logic.dart';

// Actions on one document (area 1): PDF in the chosen template, print,
// WhatsApp, record payment, convert, duplicate, return.

/// The invoice template picked in settings (`invoice.template`).
Future<InvoiceTemplate> invoiceTemplate(WidgetRef ref) async =>
    InvoiceTemplate.parse((await ref.read(settingsMapProvider.future))['invoice.template']);

/// What is still to be paid on [doc] by the books, for its PDF. Null when
/// the kind of document has no balance.
Future<double?> currentDue(WidgetRef ref, TxnWithLines doc) async {
  if (!hasDue(doc.type) || !isActive(doc.txn)) return null;
  var books = await ref.read(snapshotProvider.future);
  // Right after a save the books may still be the ones from before it.
  if (!books.txns.contains(doc.txn)) books = await ref.refresh(snapshotProvider.future);
  return books.dues[doc.txn.id];
}

Future<Uint8List> _pdf(WidgetRef ref, TxnWithLines doc) async => buildDocumentPdf(
      await ref.read(businessProvider.future),
      doc,
      await loadPdfFonts(),
      template: await invoiceTemplate(ref),
      due: await currentDue(ref, doc),
    );

Future<void> shareDocPdf(WidgetRef ref, TxnWithLines doc) async {
  final bytes = await _pdf(ref, doc);
  await deliverFile(bytes, documentFileName(doc), 'application/pdf');
}

Future<void> printDoc(WidgetRef ref, TxnWithLines doc) async {
  final b = await ref.read(businessProvider.future);
  final fonts = await loadPdfFonts();
  final template = await invoiceTemplate(ref);
  final due = await currentDue(ref, doc);
  await Printing.layoutPdf(
    name: documentFileName(doc),
    onLayout: (format) => buildDocumentPdf(b, doc, fonts, format: format, template: template, due: due),
  );
}

/// Opens WhatsApp with a ready message and the PDF. Nothing is sent until
/// the user presses Send in WhatsApp.
///
/// Follows Settings > WhatsApp sharing: the message is the one previewed
/// there (with the closing line), and the PDF goes along only when
/// "Attach the PDF" is on.
Future<void> whatsAppDoc(BuildContext context, WidgetRef ref, TxnWithLines doc) async {
  final b = await ref.read(businessProvider.future);
  final settings = await ref.read(settingsMapProvider.future);
  final due = await currentDue(ref, doc);
  final bytes = shareAttachPdf(settings) && doc.type.hasItems ? await _pdf(ref, doc) : null;
  if (!context.mounted) return;
  await shareOnWhatsApp(
    context,
    phone: doc.txn.partyPhone,
    message: invoiceMessage(b, doc.txn, balanceDue: due, footer: shareFooter(settings)),
    pdfBytes: bytes,
    filename: documentFileName(doc),
  );
}

/// Opens the payment form prefilled with the balance of an invoice or bill.
Future<void> recordPaymentFor(BuildContext context, TxnWithLines doc, double due) => push(
      context,
      PaymentFormScreen(
        type: doc.type.side != TxnSide.sale ? TxnType.paymentOut : TxnType.paymentIn,
        partyId: doc.txn.partyId,
        amount: due,
        docId: doc.txn.id,
        note: 'Against ${docNumber(doc.txn)}',
      ),
    );

Future<void> convertDoc(BuildContext context, TxnWithLines doc) =>
    push(context, TxnFormScreen(type: doc.type.convertsTo!, convertFromId: doc.txn.id));

Future<void> duplicateDoc(BuildContext context, TxnWithLines doc) =>
    push(context, TxnFormScreen(type: doc.type, convertFromIdForCopy: doc.txn.id));

Future<void> returnDoc(BuildContext context, TxnWithLines doc) => push(
    context,
    TxnFormScreen(
        type: doc.type == TxnType.saleInvoice ? TxnType.saleReturn : TxnType.purchaseReturn,
        returnOfId: doc.txn.id));

/// Runs an action and shows a short message when it fails, so a failed
/// share or print never fails silently.
Future<void> guarded(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } catch (e) {
    if (context.mounted) showSnack(context, 'Could not finish: $e');
  }
}

/// Asks first, then moves the document to the recycle bin and offers Undo.
/// Returns true when it was moved.
Future<bool> deleteDoc(BuildContext context, WidgetRef ref, Txn txn) async {
  final type = typeOf(txn);
  final number = docNumber(txn);
  if (!await confirmFiled(context, ref, type, [txn.date],
          doing: 'Deleting this', confirm: 'Continue') ||
      !context.mounted) {
    return false;
  }
  final ok = await confirmDialog(context,
      title: 'Move to recycle bin?',
      message: '${number.isEmpty ? 'This entry' : number} stops counting in balances, stock and reports. '
          'You can restore it from the recycle bin.',
      confirm: 'Move to bin',
      cancel: 'Keep it');
  if (!ok || !context.mounted) return false;
  // The page may be closed by the time Undo is pressed.
  final repo = ref.read(txnRepoProvider);
  final messenger = ScaffoldMessenger.of(context);
  await repo.delete(txn.id);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      persist: false,
      content: Text('${number.isEmpty ? type.shortLabel : number} moved to the recycle bin'),
      action: SnackBarAction(label: 'Undo', onPressed: () => repo.restore(txn.id)),
    ));
  return true;
}

/// Brings a document back from the recycle bin.
Future<bool> restoreDoc(BuildContext context, WidgetRef ref, Txn txn) async {
  if (!await confirmFiled(context, ref, typeOf(txn), [txn.date],
          doing: 'Restoring this', confirm: 'Restore') ||
      !context.mounted) {
    return false;
  }
  await ref.read(txnRepoProvider).restore(txn.id);
  if (context.mounted) {
    final number = docNumber(txn);
    showSnack(context, '${number.isEmpty ? typeOf(txn).shortLabel : number} restored');
  }
  return true;
}

/// Deletes documents and their attached files with no way back.
Future<void> eraseDocs(WidgetRef ref, Iterable<Txn> docs) async {
  final repo = ref.read(txnRepoProvider);
  final files = ref.read(billFilesProvider);
  for (final t in [...docs]) {
    await repo.deleteForever(t.id);
    await files.clear(t.id);
  }
}

/// Asks first, then deletes a document in the recycle bin for good.
Future<bool> eraseDoc(BuildContext context, WidgetRef ref, Txn txn) async {
  final number = docNumber(txn);
  final ok = await confirmDialog(context,
      title: 'Delete for good?',
      message: '${number.isEmpty ? 'This entry' : number} and its attached files are removed. This can\'t be undone.',
      confirm: 'Delete for good');
  if (!ok) return false;
  await eraseDocs(ref, [txn]);
  return true;
}

/// Asks first, then marks the document cancelled.
Future<void> cancelDoc(BuildContext context, WidgetRef ref, Txn txn) async {
  final type = typeOf(txn);
  final noun = type.shortLabel.toLowerCase();
  if (!await confirmFiled(context, ref, type, [txn.date],
          doing: 'Cancelling this', confirm: 'Continue') ||
      !context.mounted) {
    return;
  }
  final reason = await showDialog<String>(
    context: context,
    builder: (_) => _CancelDialog(
      title: 'Cancel ${docNumber(txn).isEmpty ? 'this $noun' : docNumber(txn)}?',
      noun: noun,
    ),
  );
  if (reason != null) await ref.read(txnRepoProvider).setStatus(txn.id, 'cancelled', reason: reason);
}

/// Confirms a cancellation and takes an optional reason, returned as text
/// (empty when none was given). Null means keep the document.
class _CancelDialog extends StatefulWidget {
  const _CancelDialog({required this.title, required this.noun});
  final String title;
  final String noun;

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('It stays in your records marked cancelled, and no longer counts in balances, '
              'stock or reports. You can undo this later.'),
          const SizedBox(height: Space.lg),
          TextField(
            key: const Key('cancel-reason'),
            controller: _reason,
            maxLength: 200,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Reason (optional)', counterText: ''),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text('Keep ${widget.noun}')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.negative),
            onPressed: () => Navigator.pop(context, _reason.text.trim()),
            child: Text('Cancel ${widget.noun}'),
          ),
        ],
      );
}

/// Makes a cancelled document count again.
Future<void> uncancelDoc(BuildContext context, WidgetRef ref, Txn txn) async {
  if (!await confirmFiled(context, ref, typeOf(txn), [txn.date], doing: 'Restoring this', confirm: 'Restore')) return;
  await ref.read(txnRepoProvider).setStatus(txn.id, 'active');
}

/// Quick actions for a document in a phone list (long-press): Share on
/// WhatsApp, Record payment, Duplicate and Delete, where they apply.
Future<void> showDocQuickActions(BuildContext context, WidgetRef ref, Txn txn, double due) async {
  final type = typeOf(txn);
  final canPay = canOwe(txn) && txn.status == 'active' && txn.partyId != null && due > 0.009;
  final canShare = type.hasItems && txn.status != 'cancelled';
  Future<void> withDoc(Future<void> Function(TxnWithLines doc) run) async {
    final doc = await ref.read(txnRepoProvider).load(txn.id);
    if (doc != null && context.mounted) await guarded(context, () => run(doc));
  }

  final number = docNumber(txn);
  await showActionSheet(
    context,
    title: [
      txn.partyName.isEmpty ? type.shortLabel : txn.partyName,
      if (number.isNotEmpty) number,
    ].join(', '),
    actions: [
      if (canShare)
        SheetAction(Icons.chat_rounded, 'Share on WhatsApp', () => withDoc((d) => whatsAppDoc(context, ref, d)),
            color: AppColors.accent),
      if (canShare) ...[
        SheetAction(Icons.picture_as_pdf_rounded, 'Share PDF', () => withDoc((d) => shareDocPdf(ref, d))),
        SheetAction(Icons.print_rounded, 'Print', () => withDoc((d) => printDoc(ref, d))),
      ],
      if (canPay)
        SheetAction(Icons.payments_rounded, type != TxnType.saleInvoice ? 'Record payment made' : 'Record payment',
            () => withDoc((d) => recordPaymentFor(context, d, due)),
            color: AppColors.positive),
      if (type.hasItems)
        SheetAction(Icons.copy_all_rounded, 'Duplicate', () => withDoc((d) => duplicateDoc(context, d))),
      SheetAction(Icons.delete_outline_rounded, 'Delete', () => guarded(context, () => deleteDoc(context, ref, txn)),
          destructive: true),
    ],
  );
}
