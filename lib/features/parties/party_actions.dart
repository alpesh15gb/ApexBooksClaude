import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../pdf/invoice_pdf.dart' show upiLink;
import '../../pdf/pdf_actions.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import '../sharing/share_actions.dart';
import 'party_insights.dart';

// Actions on a party used by the list (swipe) and the detail screen.

/// Payment In for customers who owe you, Payment Out otherwise.
TxnType paymentTypeFor(Party p, double balance) {
  if (balance < -0.009) return TxnType.paymentOut;
  if (balance > 0.009) return TxnType.paymentIn;
  return p.partyType == 'supplier' ? TxnType.paymentOut : TxnType.paymentIn;
}

/// Opens the payment form for [p] with the right direction.
Future<void> recordPaymentFor(BuildContext context, Party p, double balance) =>
    openNewTxn(context, paymentTypeFor(p, balance), partyId: p.id);

/// Open sale invoices (or purchase bills for suppliers) with an amount
/// still due, oldest first.
List<Txn> openDocsFor(BooksSnapshot s, int partyId, TxnType docType) {
  final list = s.txns
      .where((t) => t.partyId == partyId && isActive(t) && t.type == docType.name && s.dueOf(t) > 0.009)
      .toList()
    ..sort((a, b) {
      final c = a.date.compareTo(b.date);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  return list;
}

/// Number of overdue sale invoices per party.
Map<int, int> overdueCounts(BooksSnapshot s, {DateTime? today}) {
  final m = <int, int>{};
  for (final t in s.txns) {
    final pid = t.partyId;
    if (pid == null || t.type != TxnType.saleInvoice.name || !isActive(t)) continue;
    if (payStatus(t, s.dueOf(t), today: today) == PayStatus.overdue) m[pid] = (m[pid] ?? 0) + 1;
  }
  return m;
}

/// Date of the latest document per party.
Map<int, DateTime> lastActivity(BooksSnapshot s) {
  final m = <int, DateTime>{};
  for (final t in s.txns) {
    final pid = t.partyId;
    if (pid == null || !isActive(t)) continue;
    final d = m[pid];
    if (d == null || t.date.isAfter(d)) m[pid] = t.date;
  }
  return m;
}

/// Opens WhatsApp with a payment reminder for what [p] owes, with a UPI
/// link when the business has a UPI ID. Nothing is sent automatically.
Future<void> sendPaymentReminder(BuildContext context, WidgetRef ref, Party p, BooksSnapshot s) async {
  final bal = s.partyBalance[p.id] ?? 0;
  final business = await ref.read(businessProvider.future);
  if (!context.mounted) return;
  if (bal <= 0.009) {
    showSnack(context, '${p.name} has nothing to pay');
    return;
  }
  final overdue = overdueCounts(s)[p.id] ?? 0;
  final upi = business.upiId.isEmpty
      ? ''
      : upiLink(upiId: business.upiId, payee: business.name, amount: round2(bal), note: 'Payment from ${p.name}');
  await shareOnWhatsApp(
    context,
    phone: p.phone,
    message: paymentReminderMessage(
      business: business.name,
      party: p.name,
      amount: bal,
      overdueCount: overdue,
      upi: upi,
    ),
  );
}

/// Shares the party statement PDF.
Future<void> shareStatement(WidgetRef ref, Party p, BooksSnapshot s) async {
  final business = await ref.read(businessProvider.future);
  await sharePartyStatement(business, p, partyLedger(p, s.txns));
}
