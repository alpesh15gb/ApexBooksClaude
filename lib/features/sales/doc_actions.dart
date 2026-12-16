import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../data/books.dart';
import '../../data/providers.dart';
import '../../data/repos.dart';
import '../../data/txn_type.dart';
import '../../pdf/invoice_pdf.dart';
import '../../pdf/pdf_actions.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import '../sharing/share_actions.dart';
import '../transactions/payment_form_screen.dart';
import '../transactions/txn_form_screen.dart';

// Actions on one document (area 1): PDF in the chosen template, print,
// WhatsApp, record payment, convert, duplicate, return.

/// The invoice template picked in settings (`invoice.template`).
Future<InvoiceTemplate> invoiceTemplate(WidgetRef ref) async =>
    InvoiceTemplate.parse((await ref.read(settingsMapProvider.future))['invoice.template']);

Future<Uint8List> _pdf(WidgetRef ref, TxnWithLines doc) async => buildDocumentPdf(
      await ref.read(businessProvider.future),
      doc,
      await loadPdfFonts(),
      template: await invoiceTemplate(ref),
    );

Future<void> shareDocPdf(WidgetRef ref, TxnWithLines doc) async {
  final bytes = await _pdf(ref, doc);
  await deliverFile(bytes, documentFileName(doc), 'application/pdf');
}

Future<void> printDoc(WidgetRef ref, TxnWithLines doc) async {
  final b = await ref.read(businessProvider.future);
  final fonts = await loadPdfFonts();
  final template = await invoiceTemplate(ref);
  await Printing.layoutPdf(
    name: documentFileName(doc),
    onLayout: (format) => buildDocumentPdf(b, doc, fonts, format: format, template: template),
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
  final snap = await ref.read(snapshotProvider.future);
  final bytes = shareAttachPdf(settings) && doc.type.hasItems ? await _pdf(ref, doc) : null;
  if (!context.mounted) return;
  await shareOnWhatsApp(
    context,
    phone: doc.txn.partyPhone,
    message: invoiceMessage(b, doc.txn, balanceDue: snap.dueOf(doc.txn), footer: shareFooter(settings)),
    pdfBytes: bytes,
    filename: documentFileName(doc),
  );
}

/// Opens the payment form prefilled with the balance of an invoice or bill.
Future<void> recordPaymentFor(BuildContext context, TxnWithLines doc, double due) => push(
      context,
      PaymentFormScreen(
        type: doc.type == TxnType.purchaseBill ? TxnType.paymentOut : TxnType.paymentIn,
        partyId: doc.txn.partyId,
        amount: due,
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
