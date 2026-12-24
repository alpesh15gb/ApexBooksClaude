import 'package:flutter/foundation.dart' show Uint8List;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/business.dart';
import '../../data/db.dart';
import '../../data/repos.dart';
import '../../pdf/invoice_pdf.dart';
import '../../pdf/pdf_actions.dart';
import '../../widgets/common.dart';
import 'messages.dart';

export 'messages.dart';

// Sharing API used by every area (owned by area 5, see docs/REDESIGN.md).
// Keep these signatures stable; improve the behaviour freely.

/// Normalises an Indian phone number for wa.me: digits only, 91 prefix for
/// 10-digit numbers. Returns '' when there is no usable number.
String waPhone(String phone) {
  var d = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.startsWith('0')) d = d.substring(1);
  if (d.length == 10) d = '91$d';
  return d.length >= 11 && d.length <= 15 ? d : '';
}

/// Link that opens a WhatsApp chat (or the contact picker when [phone] is
/// empty) with [message] typed in.
Uri whatsAppUri({String phone = '', required String message}) {
  final p = waPhone(phone);
  return Uri.https('wa.me', p.isEmpty ? '/' : '/$p', {'text': message});
}

/// Opens WhatsApp with a ready message. When [pdfBytes] are given they are
/// shared (phones) or saved (desktop) first, so the user can attach them.
/// Nothing is sent: the user presses Send in WhatsApp.
Future<void> shareOnWhatsApp(
  BuildContext context, {
  String phone = '',
  required String message,
  Uint8List? pdfBytes,
  String? filename,
}) async {
  if (pdfBytes != null && filename != null) {
    await deliverFile(pdfBytes, filename, 'application/pdf');
  }
  bool ok;
  try {
    ok = await launchUrl(whatsAppUri(phone: phone, message: message), mode: LaunchMode.externalApplication);
  } catch (_) {
    ok = false;
  }
  if (!ok && context.mounted) showSnack(context, 'Could not open WhatsApp');
}

/// Shares a document on WhatsApp with the standard message, to the party's
/// phone when the document has one. [settings] (the app settings map)
/// supplies the closing line and whether the PDF is attached.
Future<void> shareDocumentOnWhatsApp(
  BuildContext context,
  BusinessProfile b,
  TxnWithLines doc, {
  Map<String, String> settings = const {},
  double? balanceDue,
}) async {
  final message = invoiceMessage(b, doc.txn, balanceDue: balanceDue, footer: shareFooter(settings));
  Uint8List? bytes;
  if (shareAttachPdf(settings) && doc.type.hasItems) {
    bytes = await buildDocumentPdf(b, doc, await loadPdfFonts());
  }
  if (!context.mounted) return;
  await shareOnWhatsApp(context,
      phone: doc.txn.partyPhone, message: message, pdfBytes: bytes, filename: documentFileName(doc));
}

/// Opens WhatsApp with a payment reminder for [party].
Future<void> shareReminderOnWhatsApp(
  BuildContext context,
  BusinessProfile b,
  Party party, {
  required double amount,
  List<Txn> overdue = const [],
  Map<int, double> dues = const {},
  Map<String, String> settings = const {},
}) =>
    shareOnWhatsApp(context,
        phone: party.phone,
        message: reminderMessage(b,
            partyName: party.name, amount: amount, overdue: overdue, dues: dues, footer: shareFooter(settings)));

/// Opens WhatsApp with a receipt for a payment in or out.
Future<void> shareReceiptOnWhatsApp(
  BuildContext context,
  BusinessProfile b,
  Txn payment, {
  Map<String, String> settings = const {},
}) =>
    shareOnWhatsApp(context,
        phone: payment.partyPhone, message: receiptMessage(b, payment, footer: shareFooter(settings)));

/// Opens the phone dialler.
Future<void> callPhone(String phone) => launchUrl(Uri(scheme: 'tel', path: phone));

/// Opens a UPI payment link in a UPI app.
Future<bool> openUpi(Uri upi) => launchUrl(upi, mode: LaunchMode.externalApplication);
