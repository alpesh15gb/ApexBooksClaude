import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import '../sharing/share_actions.dart';
import 'money_kit.dart';
import 'party_actions.dart';
import 'party_form_screen.dart';
import 'party_insights.dart';

// Phone pieces shared by the parties list and the party screen (below
// 840 px). Built from the phone kit in lib/ui/phone.dart.

/// "Customer", "Supplier" or "Customer and supplier".
String partyTypeLabel(String type) => switch (type) {
  'supplier' => 'Supplier',
  'both' => 'Customer and supplier',
  _ => 'Customer',
};

/// Second line of a party row: phone, else GSTIN, else the party type.
String partyRowSubtitle(Party p) {
  if (p.phone.isNotEmpty) return p.phone;
  if (p.gstin.isNotEmpty) return p.gstin;
  return partyTypeLabel(p.partyType);
}

/// One party in a phone list: avatar, name and balance, then phone or
/// GSTIN and the balance direction (or "Overdue").
class PartyPhoneRow extends StatelessWidget {
  const PartyPhoneRow({
    super.key,
    required this.party,
    required this.balance,
    this.overdue = 0,
    this.onTap,
    this.onLongPress,
  });

  final Party party;
  final double balance;
  final int overdue;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final p = party;
    final color = balanceColor(context, balance);
    final overLimit = p.creditLimit > 0 && balance > p.creditLimit;
    final Widget status = overdue > 0
        ? StatusChip(overdue == 1 ? 'Overdue' : '$overdue overdue', tone: StatusTone.danger)
        : overLimit
            ? const StatusChip('Over limit', tone: StatusTone.warning)
            : Text(
                balanceLabel(balance),
                style: context.tt.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w600, fontSize: 12),
              );
    return PhoneListRow(
      key: ValueKey('party-row-${p.id}'),
      leading: InitialsAvatar(p.name, radius: 20),
      title: p.name,
      subtitle: partyRowSubtitle(p),
      amount: inr(balance.abs()),
      amountColor: color,
      status: status,
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

/// Quick actions for a party: call, WhatsApp reminder, record payment,
/// a new document and edit.
Future<void> showPartyActions(BuildContext context, WidgetRef ref, Party p, BooksSnapshot s) {
  final bal = s.partyBalance[p.id] ?? 0;
  final isSupplier = p.partyType == 'supplier';
  final payIn = paymentTypeFor(p, bal) == TxnType.paymentIn;
  return showActionSheet(context, title: p.name, actions: [
    if (p.phone.isNotEmpty) SheetAction(Icons.call_rounded, 'Call ${p.phone}', () => callPhone(p.phone)),
    if (bal > 0.009)
      SheetAction(Icons.chat_rounded, 'WhatsApp reminder', () => sendPaymentReminder(context, ref, p, s),
          color: AppColors.positive)
    else if (p.phone.isNotEmpty)
      SheetAction(Icons.chat_rounded, 'WhatsApp',
          () => shareOnWhatsApp(context, phone: p.phone, message: 'Hello ${p.name}, '),
          color: AppColors.positive),
    SheetAction(
      payIn ? Icons.south_west_rounded : Icons.north_east_rounded,
      payIn ? 'Record payment in' : 'Record payment out',
      () => recordPaymentFor(context, p, bal),
    ),
    SheetAction(
      isSupplier ? Icons.shopping_bag_outlined : Icons.receipt_long_rounded,
      isSupplier ? 'New purchase bill' : 'New sale invoice',
      () => openNewTxn(context, isSupplier ? TxnType.purchaseBill : TxnType.saleInvoice, partyId: p.id),
    ),
    SheetAction(Icons.edit_outlined, 'Edit party', () => push(context, PartyFormScreen(party: p))),
  ]);
}

/// Status chip for an open invoice or bill: overdue, due soon or not yet due.
StatusChip dueChip(DateTime? due, DateTime today) {
  if (due == null) return const StatusChip('Open', tone: StatusTone.info);
  final d = daysPastDue(due, today);
  final tone = d > 0
      ? StatusTone.danger
      : d >= -3
          ? StatusTone.warning
          : StatusTone.info;
  return StatusChip(dueText(due, today), tone: tone);
}

/// "Bal ₹1,200.00 Dr" for a party ledger line.
String ledgerBalanceText(double balance) => 'Bal ${inrPlain(balance.abs())} ${balance >= 0 ? 'Dr' : 'Cr'}';

/// Ledger lines newest first, grouped by month under a header with the
/// month's closing balance. Tapping a line opens its document.
List<Widget> ledgerByMonth(BuildContext context, List<LedgerEntry> newestFirst, {bool drCr = true}) {
  final out = <Widget>[];
  String? month;
  for (final e in newestFirst) {
    // Nothing to show for an empty opening balance.
    if (e.txn == null && e.debit == 0 && e.credit == 0) continue;
    // The opening balance has no document; it gets its own heading so a
    // later opening date does not split a month in two.
    final m = e.txn == null ? 'Opening balance' : monthYear(e.date);
    if (m != month) {
      month = m;
      out.add(PhoneGroupHeader(
        m,
        trailing: drCr ? ledgerBalanceText(e.balance) : 'Bal ${inrPlain(e.balance)}',
      ));
    }
    final incoming = e.debit > 0;
    final amount = incoming ? e.debit : e.credit;
    final color = amount == 0 ? null : (incoming ? AppColors.positive : AppColors.negative);
    out.add(PhoneListRow(
      title: e.label,
      subtitle: dateFmt(e.date),
      amount: amount == 0 ? null : '${incoming ? '+' : '−'} ${inr(amount)}',
      amountColor: color,
      status: Text(
        drCr ? ledgerBalanceText(e.balance) : 'Bal ${inrPlain(e.balance)}',
        style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant, fontFeatures: tabular),
      ),
      onTap: e.txn == null ? null : () => openTxn(context, e.txn!),
    ));
  }
  return out;
}
