import 'package:flutter/foundation.dart' show Uint8List;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../pdf/pdf_actions.dart';
import '../../widgets/common.dart';

// Sharing API used by every area (owned by area 5, see docs/REDESIGN.md).
// Keep these signatures stable; improve the behaviour freely.

/// Normalises an Indian phone number for wa.me: digits only, 91 prefix for
/// 10-digit numbers. Returns '' when there is no usable number.
String waPhone(String phone) {
  var d = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('0')) d = d.substring(1);
  if (d.length == 10) d = '91$d';
  return d.length >= 11 ? d : '';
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
  final ok = await launchUrl(whatsAppUri(phone: phone, message: message),
      mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showSnack(context, 'Could not open WhatsApp');
}

/// Opens the phone dialler.
Future<void> callPhone(String phone) => launchUrl(Uri(scheme: 'tel', path: phone));

/// Opens a UPI payment link in a UPI app.
Future<bool> openUpi(Uri upi) => launchUrl(upi, mode: LaunchMode.externalApplication);
