import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/repos.dart' show SettleLink;
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import 'payment_form_screen.dart';

/// On an invoice or bill: the payments and notes that settled it. On a
/// payment or note: what it settled and what is left as an advance. An open
/// invoice also offers the party's advance. Shows nothing when there is nothing to tell.
class SettledBySection extends ConsumerWidget {
  const SettledBySection({super.key, required this.txn, required this.snapshot});
  final Txn txn;
  final BooksSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = typeOf(txn);
    if (!isActive(txn) || txn.partyId == null) return const SizedBox.shrink();
    final from = snapshot.settledBy(txn.id), to = snapshot.settles(txn.id);
    final isDoc = type == TxnType.saleInvoice || type == TxnType.purchaseBill || type == TxnType.expense;
    final left = isDoc ? 0.0 : snapshot.settled.free[txn.id] ?? 0.0;
    final due = isDoc ? snapshot.dues[txn.id] ?? 0.0 : 0.0;
    // As much of the party's advances as this one needs.
    final parts = <({int? sourceId, double amount})>[];
    var need = due;
    for (final a in due > 0.009 ? snapshot.advancesFor(txn) : const <({int? sourceId, double amount})>[]) {
      if (need < 0.01) break;
      final v = a.amount < need ? a.amount : need;
      parts.add((sourceId: a.sourceId, amount: v));
      need = round2(need - v);
    }
    final usable = round2(parts.fold(0, (a, p) => a + p.amount));
    if (from.isEmpty && to.isEmpty && left < 0.01 && usable < 0.01) return const SizedBox.shrink();

    // An invoice is paid by others; everything else pays others. A bill can
    // do both when it is set off against an invoice.
    final setOff = type == TxnType.purchaseBill && to.any((l) => l.chosen);
    final byId = <int?, double>{};
    for (final l in from) {
      byId[l.sourceId] = round2((byId[l.sourceId] ?? 0) + l.amount);
    }
    for (final l in to) {
      byId[l.docId] = round2((byId[l.docId] ?? 0) + l.amount);
    }
    // Payments that can be taken off again and kept as an advance; returns
    // only when there are no payments.
    List<int> sources(bool Function(TxnType) test) => [
          if (isDoc)
            for (final id in byId.keys)
              if (snapshot.txnById[id] case final t? when test(typeOf(t))) t.id,
        ];
    var payments = sources((t) => t.isPayment);
    if (payments.isEmpty && !byId.containsKey(null)) {
      payments = sources((t) => t == TxnType.saleReturn || t == TxnType.purchaseReturn);
    }
    final phone = isPhone(context);
    final children = <Widget>[
      for (final e in byId.entries) _row(context, e.key, e.value),
      if (left > 0.009) _line(context, 'Left as advance', null, left, null),
      if (usable > 0.009)
        _action(context, Icons.savings_outlined, 'Use ${parts.every((p) => p.sourceId == null) ? 'opening balance' : 'advance'} ${inr(usable)}', () => _useAdvance(context, ref, parts),
            key: const Key('use-advance')),
      if (payments.isNotEmpty || isDoc && byId.containsKey(null))
        _action(context, Icons.link_off_rounded, 'Keep this money as advance', () => _takeOff(context, ref, payments),
            key: const Key('take-off')),
      if (type.isPayment)
        _action(context, Icons.tune_rounded, 'Change what it settles',
            () => push(context, PaymentFormScreen(type: type, editId: txn.id)),
            key: const Key('change-split')),
      if (setOff)
        _action(context, Icons.undo_rounded, 'Undo the set-off',
            () => ref.read(txnRepoProvider).undoSetOff([txn.id])),
    ];
    final title = isDoc ? 'Payments' : 'Settles';
    if (phone) return FormSection(title: title, children: children);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.lg),
      child: Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: Space.sm),
          ...children,
        ]),
      ),
    );
  }

  Future<void> _useAdvance(
      BuildContext context, WidgetRef ref, List<({int? sourceId, double amount})> parts) async {
    await ref.read(txnRepoProvider).useAdvance(txn.id, parts);
    if (context.mounted) showSnack(context, 'Advance used');
  }

  Future<void> _takeOff(BuildContext context, WidgetRef ref, List<int> payments) async {
    await ref.read(txnRepoProvider).takeOff(txn.id, {
      for (final id in payments)
        id: <SettleLink>[
          for (final l in snapshot.settles(id))
            if (l.docId != txn.id) (docId: l.docId, amount: l.amount),
        ],
    });
    if (context.mounted) showSnack(context, 'Taken off and kept as an advance');
  }

  Widget _action(BuildContext context, IconData icon, String label, VoidCallback onTap, {Key? key}) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: isPhone(context) ? Space.sm : 0),
          child: TextButton.icon(
            key: key,
            style: TextButton.styleFrom(minimumSize: const Size(0, kTapTarget)),
            onPressed: onTap,
            icon: Icon(icon, size: 18),
            label: Text(label),
          ),
        ),
      );

  Widget _row(BuildContext context, int? id, double amount) {
    if (id == null) return _line(context, 'Opening balance', null, amount, null);
    final other = snapshot.txnById[id];
    if (other == null) return const SizedBox.shrink();
    final number = docNumber(other);
    return _line(context, '${typeOf(other).shortLabel}${number.isEmpty ? '' : ' $number'}', dateFmt(other.date),
        amount, () => openTxn(context, other));
  }

  Widget _line(BuildContext context, String title, String? date, double amount, VoidCallback? onTap) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kTapTarget),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: isPhone(context) ? kPhonePad : 0, vertical: 6),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium),
                    if (date != null) Text(date, style: context.tt.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              Text(inr(amount), style: context.tt.titleSmall?.copyWith(fontFeatures: tabular)),
              if (onTap != null)
                Icon(Icons.chevron_right_rounded, size: 20, color: context.cs.onSurfaceVariant),
            ]),
          ),
        ),
      );
}
