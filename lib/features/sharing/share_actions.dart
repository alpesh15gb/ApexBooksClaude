import 'package:flutter/foundation.dart' show TargetPlatform, Uint8List, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/business.dart';
import '../../data/db.dart';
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

/// Opens WhatsApp with a ready message. Nothing is sent: the user presses
/// Send in WhatsApp.
///
/// With [pdfBytes], Android opens one share sheet holding the PDF and the
/// message. An iPhone's sheet takes only the PDF, so the message is offered
/// after it. Computers save the PDF first, for the user to attach, and stop
/// there when the save is cancelled.
Future<void> shareOnWhatsApp(
  BuildContext context, {
  String phone = '',
  required String message,
  Uint8List? pdfBytes,
  String? filename,
}) async {
  if (pdfBytes != null && filename != null) {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await Printing.sharePdf(bytes: pdfBytes, filename: filename, body: message);
      return;
    }
    if (!await deliverFile(pdfBytes, filename, 'application/pdf')) return;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          persist: false,
          duration: const Duration(seconds: 10),
          content: const Text('PDF shared. Send the message too?'),
          action: SnackBarAction(
            label: 'Send message',
            onPressed: () => _openWhatsApp(context, phone, message),
          ),
        ));
      return;
    }
  }
  if (context.mounted) await _openWhatsApp(context, phone, message);
}

Future<void> _openWhatsApp(BuildContext context, String phone, String message) async {
  bool ok;
  try {
    ok = await launchUrl(whatsAppUri(phone: phone, message: message), mode: LaunchMode.externalApplication);
  } catch (_) {
    ok = false;
  }
  if (!ok && context.mounted) showSnack(context, 'Could not open WhatsApp');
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
