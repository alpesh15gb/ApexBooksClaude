import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../nav.dart';
import '../transactions/txn_form_screen.dart';
import 'bill_attachments.dart';
import 'purchase_logic.dart';
import 'purchase_row.dart';

/// Status chip of a purchase-side document on phones, or null when none
/// applies (payments out, expenses).
StatusChip? purchaseStatusChip(Txn t, double due) {
  final type = typeOf(t);
  if (t.status == 'cancelled') return const StatusChip('Cancelled');
  if (t.status == 'converted') return const StatusChip('Converted', tone: StatusTone.success);
  if (type == TxnType.purchaseOrder) return const StatusChip('Open', tone: StatusTone.info);
  if (!canBeOwed(t)) return null;
  return switch (payStatus(t, due)) {
    PayStatus.paid => const StatusChip('Paid', tone: StatusTone.success),
    PayStatus.partial => StatusChip('Due ${inrShort(due)}', tone: StatusTone.info),
    PayStatus.overdue => const StatusChip('Overdue', tone: StatusTone.danger),
    PayStatus.unpaid => const StatusChip('Unpaid', tone: StatusTone.warning),
  };
}

/// Second line of a purchase row: number, date and what else helps tell
/// entries apart (supplier bill no., category, mode).
String purchaseSubtitle(Txn t) {
  final type = typeOf(t);
  final number = docNumber(t);
  return [
    if (type == TxnType.expense && t.partyName.isNotEmpty && t.category.isNotEmpty) t.category,
    if (number.isNotEmpty) number,
    if (t.refNo.isNotEmpty && t.number != 0 && takesBill(t)) 'Bill ${t.refNo}',
    if (type == TxnType.expense || type == TxnType.paymentOut)
      if (!isUnpaidExpense(t) && t.paymentMode.isNotEmpty) t.paymentMode,
  ].join(', ');
}

/// One purchase, payment out or expense in a phone list. Long-press opens
/// its quick actions.
class PurchasePhoneRow extends ConsumerWidget {
  const PurchasePhoneRow({super.key, required this.txn, required this.snapshot});
  final Txn txn;
  final BooksSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = snapshot.dueOf(txn);
    final active = txn.status == 'active';
    final files = takesBill(txn) && BillAttachments.supported
        ? (ref.watch(billAttachmentsProvider(txn.id)).value?.length ?? 0)
        : 0;
    final sub = purchaseSubtitle(txn);
    return PhoneListRow(
      key: ValueKey('purchase-row-${txn.id}'),
      title: purchaseTitle(txn),
      subtitle: [if (sub.isNotEmpty) sub, if (files > 0) '$files ${files == 1 ? 'file' : 'files'}'].join(', '),
      amount: inr(txn.total),
      amountColor: active ? null : context.cs.onSurfaceVariant,
      status: purchaseStatusChip(txn, due),
      onTap: () => openTxn(context, txn),
      onLongPress: () => showPurchaseActions(context, ref, txn, due),
      onMore: () => showPurchaseActions(context, ref, txn, due),
    );
  }
}

/// Quick actions for a purchase-side document: open, pay, attach the
/// supplier's bill, convert an order, edit.
Future<void> showPurchaseActions(BuildContext context, WidgetRef ref, Txn txn, double due) {
  final type = typeOf(txn);
  final active = txn.status == 'active';
  return showActionSheet(
    context,
    title: '${purchaseTitle(txn)}${docNumber(txn).isEmpty ? '' : ', ${docNumber(txn)}'}',
    actions: [
      SheetAction(Icons.open_in_new_rounded, 'Open', () => openTxn(context, txn)),
      if (canBeOwed(txn) && active && due > 0.009 && txn.partyId != null)
        SheetAction(Icons.north_east_rounded, 'Record payment',
            () => openNewTxn(context, TxnType.paymentOut, partyId: txn.partyId),
            color: AppColors.positive),
      if (takesBill(txn) && BillAttachments.supported)
        SheetAction(Icons.add_a_photo_outlined, 'Attach supplier bill', () => attachBill(context, ref, txn.id)),
      if (active && type.convertsTo != null)
        SheetAction(Icons.swap_horiz_rounded, 'Convert to ${type.convertsTo!.shortLabel.toLowerCase()}',
            () => push(context, TxnFormScreen(type: type.convertsTo!, convertFromId: txn.id))),
      if (active) SheetAction(Icons.edit_outlined, 'Edit', () => editTxn(context, txn)),
    ],
  );
}

/// Phone layout of the purchases hub: a summary strip, a document type and
/// a status filter pinned under the bar, rows grouped by day and a
/// "New …" button.
class PurchasesPhoneView extends ConsumerWidget {
  const PurchasesPhoneView({
    super.key,
    required this.tab,
    required this.filter,
    required this.category,
    required this.query,
    required this.onTab,
    required this.onFilter,
    required this.onCategory,
    required this.onSearch,
    required this.onClear,
  });

  final PurchaseTab tab;
  final PurchaseFilter filter;
  final String? category;
  final String query;
  final ValueChanged<PurchaseTab> onTab;
  final void Function(PurchaseTab tab, PurchaseFilter filter) onFilter;
  final ValueChanged<String?> onCategory;
  final ValueChanged<String> onSearch;
  final VoidCallback onClear;

  /// The unpaid expenses among the choices of the category filter.
  static const _unpaid = '\u0000unpaid';

  String get _newLabel => switch (tab) {
        PurchaseTab.bills => 'New purchase',
        PurchaseTab.orders => 'New order',
        PurchaseTab.paymentsOut => 'Pay supplier',
        PurchaseTab.debitNotes => 'New debit note',
        PurchaseTab.expenses => 'New expense',
      };

  List<Txn> _visible(BooksSnapshot s) => s.txns.where((t) {
        if (t.type != tab.type.name) return false;
        if (tab == PurchaseTab.expenses &&
            category != null &&
            (t.category.isEmpty ? 'Uncategorised' : t.category) != category) {
          return false;
        }
        if (!matchesFilter(t, filter, s.dueOf(t))) return false;
        return matchesQuery(t, query);
      }).toList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(snapshotProvider).value;
    final list = s == null ? const <Txn>[] : _visible(s);
    final fab = PhoneFab(
      key: const Key('purchases-fab'),
      label: _newLabel,
      onPressed: () => openNewTxn(context, tab.type),
    );
    return PhoneListScaffold(
      title: 'Purchases',
      searchHint: tab == PurchaseTab.expenses ? 'Search category, paid to or amount' : 'Search supplier, number or amount',
      onSearch: onSearch,
      header: s == null ? null : _summary(context, s),
      filterBar: s == null ? null : _filters(context, s),
      fab: fab,
      onRefresh: () async => ref.invalidate(snapshotProvider),
      empty: s == null
          ? const SizedBox(height: 520, child: SkeletonList(count: 6))
          : list.isEmpty
              // Fixed height: the empty slot sizes itself by intrinsics, which
              // a scrolling empty illustration can't answer.
              ? SizedBox(height: 460, child: _empty(context, s))
              : null,
      slivers: s == null ? const [] : _rows(s, list),
    );
  }

  Widget _summary(BuildContext context, BooksSnapshot s) {
    final now = DateTime.now();
    if (tab == PurchaseTab.expenses) {
      final thisMonth = monthTotal(s.txns, TxnType.expense, monthStart(now));
      final lastMonth = monthTotal(s.txns, TxnType.expense, DateTime(now.year, now.month - 1, 1));
      final top = expenseByCategory(s.txns, monthStart(now)).firstOrNull;
      return SummaryStrip(items: [
        SummaryItem('This month', inrShort(thisMonth)),
        SummaryItem('Last month', inrShort(lastMonth)),
        if (top != null)
          SummaryItem(top.key, inrShort(top.value), onTap: () => onCategory(category == top.key ? null : top.key)),
      ]);
    }
    final toPay = billsToPay(s.txns, s.dues);
    final overdue = round2(s.txns
        .where((t) =>
            t.type == TxnType.purchaseBill.name && matchesFilter(t, PurchaseFilter.overdue, s.dueOf(t)))
        .fold(0.0, (a, t) => a + s.dueOf(t)));
    final month = monthTotal(s.txns, TxnType.purchaseBill, monthStart(now));
    return SummaryStrip(items: [
      SummaryItem('To pay', inrShort(toPay),
          color: toPay > 0.009 ? AppColors.negative : null,
          onTap: () => onFilter(PurchaseTab.bills, PurchaseFilter.unpaid)),
      SummaryItem('Overdue', inrShort(overdue),
          color: overdue > 0.009 ? AppColors.negative : null,
          onTap: () => onFilter(PurchaseTab.bills, PurchaseFilter.overdue)),
      SummaryItem('This month', inrShort(month), onTap: () => onFilter(PurchaseTab.bills, PurchaseFilter.all)),
    ]);
  }

  Widget _filters(BuildContext context, BooksSnapshot s) {
    int countOf(PurchaseTab t) => s.txns.where((x) => x.type == t.type.name && x.status == 'active').length;
    final typePick = FilterDropdownButton<PurchaseTab>(
      key: const Key('purchase-type'),
      title: 'Show',
      value: tab,
      onChanged: onTab,
      options: [
        for (final t in PurchaseTab.values)
          ChoiceOption(t, t == PurchaseTab.bills ? 'Purchase bills' : t.label,
              icon: iconFor(t.type), count: countOf(t)),
      ],
    );
    Widget? second;
    final filters = PurchaseFilter.forTab(tab);
    if (tab != PurchaseTab.expenses && filters.length > 1) {
      second = FilterDropdownButton<PurchaseFilter>(
        key: const Key('purchase-status'),
        title: 'Status',
        value: filter,
        onChanged: (f) => onFilter(tab, f),
        options: [
          for (final f in filters)
            ChoiceOption(f, f == PurchaseFilter.all ? 'Any status' : f.label,
                count: s.txns.where((t) => t.type == tab.type.name && matchesFilter(t, f, s.dueOf(t))).length),
        ],
      );
    } else if (tab == PurchaseTab.expenses) {
      final cats = <String>{
        for (final t in s.txns)
          if (t.type == TxnType.expense.name) t.category.isEmpty ? 'Uncategorised' : t.category,
      }.toList()
        ..sort();
      final unpaid = s.txns
          .where((t) => t.type == TxnType.expense.name && matchesFilter(t, PurchaseFilter.unpaid, s.dueOf(t)))
          .length;
      if (cats.length > 1 || unpaid > 0) {
        second = FilterDropdownButton<String>(
          key: const Key('expense-category-filter'),
          title: 'Category',
          value: filter == PurchaseFilter.unpaid ? _unpaid : category ?? '',
          onChanged: (c) {
            // Both clear the other, so the button always says what is shown.
            onFilter(tab, c == _unpaid ? PurchaseFilter.unpaid : PurchaseFilter.all);
            if (c != _unpaid && c.isNotEmpty) onCategory(c);
          },
          options: [
            const ChoiceOption('', 'All categories'),
            if (unpaid > 0) ChoiceOption(_unpaid, 'Not paid yet', subtitle: 'Owed to a supplier', count: unpaid),
            for (final c in cats)
              ChoiceOption(c, c,
                  count: s.txns
                      .where((t) =>
                          t.type == TxnType.expense.name && (t.category.isEmpty ? 'Uncategorised' : t.category) == c)
                      .length),
          ],
        );
      }
    }
    return Row(children: [
      Flexible(child: typePick),
      if (second != null) ...[
        const SizedBox(width: Space.md),
        Flexible(child: Align(alignment: Alignment.centerRight, child: second)),
      ],
    ]);
  }

  List<Widget> _rows(BooksSnapshot s, List<Txn> list) {
    final groups = groupByDay(list);
    return [
      for (final g in groups) ...[
        SliverToBoxAdapter(
          child: PhoneGroupHeader(
            dayLabel(g.$1),
            trailing: inr(g.$2.where(isActive).fold(0.0, (a, t) => a + t.total)),
          ),
        ),
        SliverList.builder(
          itemCount: g.$2.length,
          itemBuilder: (c, i) => PurchasePhoneRow(txn: g.$2[i], snapshot: s),
        ),
      ],
    ];
  }

  Widget _empty(BuildContext context, BooksSnapshot s) {
    final anyOfType = s.txns.any((t) => t.type == tab.type.name);
    if (anyOfType && (query.isNotEmpty || filter != PurchaseFilter.all || category != null)) {
      return EmptyIllustration(
        icon: Icons.search_off_rounded,
        title: 'Nothing matches',
        message: 'Try another search or filter.',
        action: TextButton(onPressed: onClear, child: const Text('Clear filters')),
      );
    }
    final (title, message) = switch (tab) {
      PurchaseTab.bills => (
          'Record your first purchase',
          'Add a supplier bill to track stock coming in and what you owe.'
        ),
      PurchaseTab.orders => ('No purchase orders', 'Send suppliers an order, then turn it into a bill when goods arrive.'),
      PurchaseTab.paymentsOut => ('No payments yet', 'Record a payment and choose the bills it is for.'),
      PurchaseTab.debitNotes => ('No debit notes', 'Use a debit note when you return goods to a supplier.'),
      PurchaseTab.expenses => ('Track your first expense', 'Rent, salaries, electricity and more, sorted by category.'),
    };
    return EmptyIllustration(
      icon: iconFor(tab.type),
      color: colorFor(tab.type),
      title: title,
      message: message,
      action: FilledButton.icon(
        onPressed: () => openNewTxn(context, tab.type),
        icon: const Icon(Icons.add_rounded),
        label: Text(_newLabel),
      ),
    );
  }
}
