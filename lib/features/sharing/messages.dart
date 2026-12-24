import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/business.dart';
import '../../data/db.dart';
import '../../data/txn_type.dart';
import '../../pdf/invoice_pdf.dart' show upiLink;

// Ready-made WhatsApp / SMS texts. Areas 1 and 3 call these instead of
// writing their own, so every message the business sends reads the same.
// Pure functions: no Flutter, easy to test.

/// Setting key for the closing line added to every message.
const shareFooterKey = 'share.footer';

/// Setting key: '1' (default) attaches the PDF when sharing a document.
const shareAttachPdfKey = 'share.attachPdf';

const defaultShareFooter = 'Thank you for your business!';

/// The closing line from settings, or the default.
String shareFooter(Map<String, String> settings) => settings[shareFooterKey] ?? defaultShareFooter;

bool shareAttachPdf(Map<String, String> settings) => (settings[shareAttachPdfKey] ?? '1') == '1';

String _greeting(String name) => name.trim().isEmpty ? 'Hello,' : 'Hello ${name.trim()},';

String _sign(BusinessProfile b, String footer) => [
      if (footer.trim().isNotEmpty) footer.trim(),
      if (b.name.trim().isNotEmpty) '- ${b.name.trim()}',
      if (b.phone.trim().isNotEmpty) b.phone.trim(),
    ].join('\n');

/// UPI payment lines for [amount], or nothing when the business has no UPI ID.
List<String> _upiLines(BusinessProfile b, double amount, String note) {
  if (b.upiId.trim().isEmpty || amount <= 0) return const [];
  return [
    'Pay by UPI: ${b.upiId.trim()}',
    upiLink(upiId: b.upiId.trim(), payee: b.name, amount: amount, note: note),
  ];
}

/// Friendly name of a document for a customer, e.g. "invoice", "estimate".
String customerDocName(TxnType t) => switch (t) {
      TxnType.saleInvoice => 'invoice',
      TxnType.estimate => 'estimate',
      TxnType.deliveryChallan => 'delivery challan',
      TxnType.saleReturn => 'credit note',
      TxnType.paymentIn => 'payment receipt',
      TxnType.purchaseOrder => 'purchase order',
      TxnType.purchaseReturn => 'debit note',
      TxnType.purchaseBill => 'purchase bill',
      TxnType.paymentOut => 'payment advice',
      _ => t.shortLabel.toLowerCase(),
    };

/// Message sent with a document (invoice, estimate, challan, order...).
///
/// [balanceDue] is what is still unpaid on the document; when it is more
/// than zero on a sale invoice, the message asks for payment and carries
/// the UPI link.
String invoiceMessage(
  BusinessProfile b,
  Txn t, {
  double? balanceDue,
  String footer = defaultShareFooter,
}) {
  final type = TxnType.parse(t.type);
  if (type.isPayment) return receiptMessage(b, t, footer: footer);
  return documentMessage(
    b,
    type: type,
    number: docNumber(t),
    date: t.date,
    total: t.total,
    balanceDue: balanceDue ?? (t.total - t.paid),
    dueDate: t.dueDate,
    partyName: t.partyName,
    footer: footer,
  );
}

/// [invoiceMessage] from plain values, for previews and documents that are
/// not saved yet.
String documentMessage(
  BusinessProfile b, {
  required TxnType type,
  required String number,
  required DateTime date,
  required double total,
  double balanceDue = 0,
  DateTime? dueDate,
  String partyName = '',
  String footer = defaultShareFooter,
}) {
  final asksPayment = type == TxnType.saleInvoice && balanceDue > 0.009;
  final lines = <String>[
    _greeting(partyName),
    '',
    'Please find your ${customerDocName(type)} $number dated ${dateFmt(date)} for ${inr(total)}.',
    if (asksPayment) ...[
      if (balanceDue < total - 0.009) 'Amount pending: ${inr(balanceDue)}.',
      if (dueDate != null) 'Due by ${dateFmt(dueDate)}.',
      ..._upiLines(b, balanceDue, '${type.shortLabel} $number'),
    ] else if (type == TxnType.saleInvoice)
      'Fully paid. Thank you!',
    if (type == TxnType.estimate) 'Reply here to confirm and we will get started.',
    '',
    _sign(b, footer),
  ];
  return lines.join('\n').trim();
}

/// Payment reminder for a party that owes [amount]. [dues] is what is still
/// due on each invoice in [overdue], by document id.
String reminderMessage(
  BusinessProfile b, {
  required String partyName,
  required double amount,
  List<Txn> overdue = const [],
  Map<int, double> dues = const {},
  DateTime? today,
  String footer = defaultShareFooter,
}) {
  final now = dateOnly(today ?? DateTime.now());
  final shown = overdue.take(5).toList();
  double due(Txn t) => dues[t.id] ?? round2(t.total - t.paid);
  // Money received that isn't on any invoice yet.
  final extra = round2(overdue.fold(0.0, (a, t) => a + due(t)) - amount);
  final lines = <String>[
    _greeting(partyName),
    '',
    'This is a friendly reminder that ${inr(amount)} is pending with ${b.name.trim().isEmpty ? 'us' : b.name.trim()}.',
    if (shown.isNotEmpty) ...[
      '',
      for (final t in shown)
        '- ${docNumber(t)} of ${dateFmt(t.date)}: ${inr(due(t))}'
            '${t.dueDate != null && t.dueDate!.isBefore(now) ? ' (due ${dateFmt(t.dueDate!)})' : ''}',
      if (overdue.length > shown.length) '- and ${overdue.length - shown.length} more',
      if (extra > 0.009) '- Less ${inr(extra)} already on your account',
    ],
    ..._upiLines(b, amount, 'Payment to ${b.name}').let((l) => l.isEmpty ? l : ['', ...l]),
    '',
    'Please ignore this if you have already paid.',
    _sign(b, footer),
  ];
  return lines.join('\n').trim();
}

/// Receipt for a payment received from (or made to) a party.
String receiptMessage(BusinessProfile b, Txn payment, {String footer = defaultShareFooter}) {
  final type = TxnType.parse(payment.type);
  final received = type != TxnType.paymentOut;
  final number = docNumber(payment);
  final amount = cashAmount(payment);
  final lines = <String>[
    _greeting(payment.partyName),
    '',
    received
        ? 'We have received ${inr(amount)} on ${dateFmt(payment.date)} by ${payment.paymentMode}. Thank you!'
        : 'We have paid you ${inr(amount)} on ${dateFmt(payment.date)} by ${payment.paymentMode}.',
    if (payment.total - amount > 0.009) 'Discount: ${inr(payment.total - amount)}.',
    if (number.isNotEmpty) 'Reference: $number',
    '',
    _sign(b, footer),
  ];
  return lines.join('\n').trim();
}

/// Message sent with a party's statement. [balance] is positive when they
/// owe the business.
String statementMessage(
  BusinessProfile b, {
  required String partyName,
  required String period,
  required double balance,
  String footer = defaultShareFooter,
}) =>
    [
      _greeting(partyName),
      '',
      'Please find your account statement. $period.',
      balance > 0.009
          ? 'Balance to pay: ${inr(balance)}.'
          : balance < -0.009
              ? 'Balance in your favour: ${inr(-balance)}.'
              : 'Your account is settled.',
      ..._upiLines(b, balance, 'Payment to ${b.name}'),
      '',
      _sign(b, footer),
    ].join('\n').trim();

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
