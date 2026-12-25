import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../pdf/pdf_actions.dart';
import '../../pdf/statement_pdf.dart' show statementPeriod;
import '../../widgets/common.dart';
import '../../widgets/period.dart';
import '../nav.dart';
import '../sharing/share_actions.dart';
import '../transactions/payment_form_screen.dart';
import 'party_insights.dart';

// Actions on a party used by the list (swipe) and the detail screen.

/// The payment recorded most with this party: in for customers, out for
/// suppliers, and whichever settles the balance when they are both.
TxnType paymentTypeFor(Party p, double balance) => switch (p.partyType) {
      'supplier' => TxnType.paymentOut,
      'both' => balance < -0.009 ? TxnType.paymentOut : TxnType.paymentIn,
      _ => TxnType.paymentIn,
    };

/// Both payment directions, the main one first.
List<TxnType> paymentTypesFor(Party p, double balance) =>
    paymentTypeFor(p, balance) == TxnType.paymentIn
        ? const [TxnType.paymentIn, TxnType.paymentOut]
        : const [TxnType.paymentOut, TxnType.paymentIn];

/// Opens the payment form for [p], in the main direction unless [type] says
/// otherwise.
Future<void> recordPaymentFor(BuildContext context, Party p, double balance, {TxnType? type}) =>
    openNewTxn(context, type ?? paymentTypeFor(p, balance), partyId: p.id);

/// Whether asking [p] to pay makes sense. A supplier you paid in advance
/// has a balance too, but owes goods, not money.
bool canRemind(BooksSnapshot s, Party p) =>
    (s.partyBalance[p.id] ?? 0) > 0.009 &&
    (p.partyType != 'supplier' || openDocsFor(s, p.id, TxnType.saleInvoice).isNotEmpty);

/// Overdue sale invoices of a party, oldest first. Due today is not overdue.
List<Txn> overdueInvoices(BooksSnapshot s, int partyId, {DateTime? today}) => [
      for (final t in openDocsFor(s, partyId, TxnType.saleInvoice))
        if (payStatus(t, s.dueOf(t), today: today) == PayStatus.overdue) t,
    ];

/// Whether a search matches: name, GSTIN, or the digits of the phone
/// number however it was typed.
bool partyMatches(Party p, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty || p.name.toLowerCase().contains(q) || p.gstin.toLowerCase().contains(q)) return true;
  if (!RegExp(r'^[0-9+ ()-]+$').hasMatch(q)) return false;
  final digits = phoneDigits(q).replaceFirst(RegExp(q.startsWith('+91') ? '^91' : '^0'), '');
  return digits.isNotEmpty && phoneDigits(p.phone).contains(digits);
}

/// Bills include expenses that were never paid.
bool _isOpenKind(Txn t, TxnType docType) =>
    t.type == docType.name || (docType == TxnType.purchaseBill && isUnpaidExpense(t));

/// Number of a document, or what it is when it has none.
String docName(Txn t) => docNumber(t).isNotEmpty
    ? docNumber(t)
    : t.category.isNotEmpty
        ? t.category
        : typeOf(t).shortLabel;

/// Opens the payment form for one invoice or bill, with it picked.
Future<void> collectFor(BuildContext context, Txn t, double due) => push(
      context,
      PaymentFormScreen(
        type: t.type == TxnType.saleInvoice.name ? TxnType.paymentIn : TxnType.paymentOut,
        partyId: t.partyId,
        amount: due,
        docId: t.id,
        note: 'Against ${docName(t)}',
      ),
    );

/// Sets what a party owes you off against what you owe them, oldest first,
/// after asking. No money moves.
Future<void> setOffDues(BuildContext context, WidgetRef ref, Party p, BooksSnapshot s) async {
  List<(int, double)> open(TxnType type) => [for (final t in openDocsFor(s, p.id, type)) (t.id, s.dueOf(t))];
  final pairs = planSetOff(open(TxnType.purchaseBill), open(TxnType.saleInvoice));
  if (pairs.isEmpty) return;
  final total = round2(pairs.fold(0, (a, x) => a + x.amount));
  final ok = await confirmDialog(context,
      title: 'Set off ${inr(total)}?',
      message: '${inr(total)} that ${p.name} owes you is settled against the same amount you owe them. '
          'No money moves and the balance stays the same.',
      confirm: 'Set off',
      destructive: false);
  if (!ok || !context.mounted) return;
  final repo = ref.read(txnRepoProvider);
  final messenger = ScaffoldMessenger.of(context);
  await repo.setOff(pairs);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      persist: false,
      content: Text('${inr(total)} set off'),
      action: SnackBarAction(label: 'Undo', onPressed: () => repo.undoSetOff({for (final x in pairs) x.billId})),
    ));
}

/// What putting [p]'s spare money on their oldest dues would settle, as links
/// to save. Empty when there is nothing to put anywhere.
List<SettledLink> oldestFirstLinks(BooksSnapshot s, Party p) => [
      for (final l in settleBooks([p], [for (final t in s.txns) if (t.partyId == p.id) t], s.settlements, true).links)
        if (!l.chosen) l,
    ];

/// Puts [p]'s spare money on their oldest dues, after asking.
Future<void> allocateOldest(BuildContext context, WidgetRef ref, Party p, List<SettledLink> links) async {
  final total = round2(links.fold(0, (a, l) => a + l.amount));
  final ok = await confirmDialog(context,
      title: 'Put ${inr(total)} on the oldest dues?',
      message: 'Payments and credits of ${p.name} that are not on any invoice or bill go to the oldest ones. '
          'The balance stays the same, and you can take it off again from each one.',
      confirm: 'Put on oldest',
      destructive: false);
  if (!ok) return;
  await ref.read(txnRepoProvider).allocate(links);
  if (context.mounted) showSnack(context, '${inr(total)} put on the oldest dues');
}

/// What can be set off for a party with open invoices and bills, else 0.
double setOffAmount(BooksSnapshot s, List<Txn> invoices, List<Txn> bills) {
  double due(List<Txn> l) => l.fold(0, (a, t) => a + s.dueOf(t));
  final i = due(invoices), b = due(bills);
  return round2(i < b ? i : b);
}

/// Customers with overdue invoices, the largest overdue amount first.
List<({Party party, double amount, int count})> overdueParties(BooksSnapshot s, {DateTime? today}) {
  final out = <({Party party, double amount, int count})>[];
  for (final p in s.parties) {
    if (!canRemind(s, p)) continue;
    final docs = overdueInvoices(s, p.id, today: today);
    if (docs.isEmpty) continue;
    // Money not put on an invoice yet comes off what is overdue.
    final late = round2(docs.fold(0, (a, t) => a + s.dueOf(t))), owed = s.partyBalance[p.id] ?? 0;
    out.add((party: p, amount: late < owed ? late : owed, count: docs.length));
  }
  return out..sort((a, b) => b.amount.compareTo(a.amount));
}

/// Open sale invoices (or purchase bills for suppliers) with an amount
/// still due, oldest first.
List<Txn> openDocsFor(BooksSnapshot s, int partyId, TxnType docType) {
  final list = s.txns
      .where((t) => t.partyId == partyId && isActive(t) && _isOpenKind(t, docType) && s.dueOf(t) > 0.009)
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
  if (!canRemind(s, p)) {
    showSnack(context, '${p.name} has nothing to pay');
    return;
  }
  final business = await ref.read(businessProvider.future);
  final settings = await ref.read(settingsMapProvider.future);
  if (!context.mounted) return;
  // Wording lives with the other shared messages, so every reminder reads the same.
  await shareReminderOnWhatsApp(context, business, p,
      amount: s.partyBalance[p.id]!, overdue: overdueInvoices(s, p.id), dues: s.dues, settings: settings);
}

/// Entries of [p]'s statement for [period], or all of them.
List<LedgerEntry> statementOf(BooksSnapshot s, Party p, Period? period) =>
    partyLedger(p, s.txns, from: period?.from, to: period?.to);

/// Shares the party statement PDF.
Future<void> shareStatement(BuildContext context, WidgetRef ref, Party p, BooksSnapshot s, {Period? period}) =>
    _reportErrors(context, () async {
      final business = await ref.read(businessProvider.future);
      await sharePartyStatement(business, p, statementOf(s, p, period),
          period: statementPeriod(period?.from, period?.to));
    });

/// Sends the statement to the party on WhatsApp. WhatsApp takes no file from
/// a link, so the PDF goes to the share sheet (or is saved) first and the
/// chat then opens with a message.
Future<void> sendStatement(BuildContext context, WidgetRef ref, Party p, BooksSnapshot s, {Period? period}) =>
    _reportErrors(context, () async {
      final business = await ref.read(businessProvider.future);
      final settings = await ref.read(settingsMapProvider.future);
      final entries = statementOf(s, p, period);
      final when = statementPeriod(period?.from, period?.to);
      final bytes = await partyStatementPdf(business, p, entries, period: when);
      if (!context.mounted) return;
      await shareOnWhatsApp(
        context,
        phone: p.phone,
        message: statementMessage(business,
            partyName: p.name, period: when, balance: entries.last.balance, footer: shareFooter(settings)),
        pdfBytes: bytes,
        filename: statementFileName(p.name),
      );
    });

Future<void> _reportErrors(BuildContext context, Future<void> Function() share) async {
  try {
    await share();
  } catch (e) {
    if (context.mounted) showSnack(context, 'Could not share the statement: $e');
  }
}
