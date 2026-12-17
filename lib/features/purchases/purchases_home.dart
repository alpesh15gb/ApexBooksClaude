import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/responsive.dart';
import '../nav.dart';
import 'expense_overview.dart';
import 'purchase_logic.dart';
import 'purchase_preview.dart';
import 'purchase_row.dart';
import 'purchases_phone.dart';

/// Entry screen of the Purchases section (area 2, docs/REDESIGN.md):
/// bills, orders, payments out, debit notes and expenses in one hub.
///
/// Phones: summary cards, tabs, search, status chips and rows grouped by
/// day; swipe a bill right to pay it, left to attach the supplier's bill.
/// Wide windows: the list on the left and a live preview on the right.
class PurchasesHome extends ConsumerStatefulWidget {
  const PurchasesHome({super.key, this.initialTab = PurchaseTab.bills});
  final PurchaseTab initialTab;

  @override
  ConsumerState<PurchasesHome> createState() => _PurchasesHomeState();
}

class _PurchasesHomeState extends ConsumerState<PurchasesHome> {
  late PurchaseTab _tab = widget.initialTab;
  PurchaseFilter _filter = PurchaseFilter.all;
  String _q = '';
  DateTime _month = monthStart(DateTime.now());
  String? _category;
  int? _selectedId;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setTab(PurchaseTab t) => setState(() {
        _tab = t;
        _filter = PurchaseFilter.all;
        _category = null;
        _selectedId = null;
      });

  String get _newLabel => switch (_tab) {
        PurchaseTab.bills => 'New bill',
        PurchaseTab.orders => 'New order',
        PurchaseTab.paymentsOut => 'Pay supplier',
        PurchaseTab.debitNotes => 'New debit note',
        PurchaseTab.expenses => 'Add expense',
      };

  String get _searchHint => switch (_tab) {
        PurchaseTab.expenses => 'Search category, paid to or amount',
        _ => 'Search supplier, number, bill no. or amount',
      };

  List<Txn> _visible(BooksSnapshot s) {
    return s.txns.where((t) {
      if (t.type != _tab.type.name) return false;
      if (_tab == PurchaseTab.expenses) {
        if (!inMonth(t.date, _month)) return false;
        if (_category != null && (t.category.isEmpty ? 'Uncategorised' : t.category) != _category) return false;
      }
      if (!matchesFilter(t, _filter, s.dueOf(t))) return false;
      return matchesQuery(t, _q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (isPhone(context)) {
      return PurchasesPhoneView(
        tab: _tab,
        filter: _filter,
        category: _category,
        query: _q,
        onTab: _setTab,
        onFilter: (t, f) => setState(() {
          _tab = t;
          _filter = f;
          _category = null;
        }),
        onCategory: (c) => setState(() => _category = c),
        onSearch: (q) => setState(() => _q = q),
        onClear: () => setState(() {
          _search.clear();
          _q = '';
          _filter = PurchaseFilter.all;
          _category = null;
        }),
      );
    }
    final snap = ref.watch(snapshotProvider);
    final wide = isWide(context);
    return LayoutBuilder(builder: (context, c) {
      final split = c.maxWidth >= 1080;
      final s = snap.value;
      final list = s == null ? const <Txn>[] : _visible(s);
      Txn? selected;
      if (split && s != null && list.isNotEmpty) {
        selected = list.firstWhere((t) => t.id == _selectedId, orElse: () => list.first);
      }

      final page = AppPage(
        title: 'Purchases',
        subtitle: 'Bills, orders, payments out and expenses',
        maxWidth: split ? 860 : 1120,
        actions: [
          if (wide)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: GradientButton(
                label: _newLabel,
                icon: Icons.add_rounded,
                height: 40,
                onPressed: () => openNewTxn(context, _tab.type),
              ),
            ),
        ],
        toolbar: FilterChipBar<PurchaseTab>(
          options: [
            for (final t in PurchaseTab.values)
              FilterOption(t, t.label,
                  icon: iconFor(t.type),
                  count: s?.txns.where((x) => x.type == t.type.name && x.status == 'active').length),
          ],
          selected: _tab,
          onSelected: _setTab,
        ),
        floatingActionButton: wide
            ? null
            : FloatingActionButton.extended(
                heroTag: 'purchases-new',
                onPressed: () => openNewTxn(context, _tab.type),
                icon: const Icon(Icons.add_rounded),
                label: Text(_newLabel),
              ),
        onRefresh: () async => ref.invalidate(snapshotProvider),
        children: s == null
            ? const [SizedBox(height: Space.lg), SizedBox(height: 640, child: SkeletonList(count: 6))]
            : _content(context, s, list, split, selected),
      );

      if (!split) return page;
      return Row(children: [
        Expanded(child: page),
        Container(
          width: 400,
          decoration: BoxDecoration(
            color: context.isDark ? AppColors.surfaceDark : context.cs.surfaceContainerLowest,
            border: Border(left: BorderSide(color: context.line)),
          ),
          child: SafeArea(
            left: false,
            child: selected == null || s == null
                ? EmptyIllustration(
                    icon: iconFor(_tab.type),
                    color: colorFor(_tab.type),
                    title: 'Nothing selected',
                    message: 'Pick an entry on the left to see it here.',
                  )
                : PurchasePreview(key: ValueKey(selected.id), txn: selected, snapshot: s),
          ),
        ),
      ]);
    });
  }

  List<Widget> _content(BuildContext context, BooksSnapshot s, List<Txn> list, bool split, Txn? selected) {
    final now = DateTime.now();
    final thisMonth = monthStart(now);
    final lastMonth = DateTime(now.year, now.month - 1, 1);
    final purchases = monthlyTotals(s.txns, TxnType.purchaseBill, end: now);
    final expenses = monthlyTotals(s.txns, TxnType.expense, end: now);
    final pMonth = monthTotal(s.txns, TxnType.purchaseBill, thisMonth);
    final eMonth = monthTotal(s.txns, TxnType.expense, thisMonth);
    final toPay = billsToPay(s.txns, s.dues);
    final unpaidCount = s.txns
        .where((t) => t.type == TxnType.purchaseBill.name && isActive(t) && s.dueOf(t) > 0.009)
        .length;
    final filters = PurchaseFilter.forTab(_tab);
    final groups = groupByDay(list);

    return [
      const SizedBox(height: Space.sm),
      FadeSlideIn(
        child: AutoGrid(minItemWidth: 210, maxColumns: 3, children: [
          StatCard(
            label: 'Purchases',
            value: inr(pMonth),
            animateValue: pMonth,
            formatValue: inr,
            icon: Icons.shopping_bag_rounded,
            color: AppColors.brand,
            delta: percentChange(pMonth, monthTotal(s.txns, TxnType.purchaseBill, lastMonth)),
            goodWhenUp: false,
            trend: [for (final e in purchases) e.value],
            caption: 'This month vs ${monthYear(lastMonth)}',
            onTap: () => _setTab(PurchaseTab.bills),
          ),
          StatCard(
            label: 'To pay',
            value: inr(toPay),
            animateValue: toPay,
            formatValue: inr,
            icon: Icons.north_east_rounded,
            color: AppColors.negative,
            caption: unpaidCount == 0
                ? 'All bills settled'
                : '$unpaidCount bill${unpaidCount == 1 ? '' : 's'} with money owed',
            onTap: () => setState(() {
              _tab = PurchaseTab.bills;
              _filter = PurchaseFilter.unpaid;
              _selectedId = null;
            }),
          ),
          StatCard(
            label: 'Expenses',
            value: inr(eMonth),
            animateValue: eMonth,
            formatValue: inr,
            icon: Icons.account_balance_wallet_rounded,
            color: AppColors.warning,
            delta: percentChange(eMonth, monthTotal(s.txns, TxnType.expense, lastMonth)),
            goodWhenUp: false,
            trend: [for (final e in expenses) e.value],
            caption: 'This month vs ${monthYear(lastMonth)}',
            onTap: () => _setTab(PurchaseTab.expenses),
          ),
        ]),
      ),
      if (_tab == PurchaseTab.expenses) ...[
        const SizedBox(height: Space.lg),
        FadeSlideIn(
          index: 1,
          child: ExpenseOverview(
            txns: s.txns,
            month: _month,
            onMonth: (m) => setState(() {
              _month = m;
              _category = null;
              _selectedId = null;
            }),
            category: _category,
            onCategory: (c) => setState(() => _category = c),
          ),
        ),
      ],
      const SizedBox(height: Space.lg),
      SearchPill(
        hint: _searchHint,
        controller: _search,
        onChanged: (v) => setState(() => _q = v),
        trailing: _q.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => setState(() {
                  _search.clear();
                  _q = '';
                }),
              ),
      ),
      if (filters.length > 1) ...[
        const SizedBox(height: Space.md),
        FilterChipBar<PurchaseFilter>(
          options: [
            for (final f in filters)
              FilterOption(f, f.label,
                  count: f == PurchaseFilter.all
                      ? null
                      : s.txns
                          .where((t) => t.type == _tab.type.name && matchesFilter(t, f, s.dueOf(t)))
                          .length),
          ],
          selected: _filter,
          onSelected: (f) => setState(() {
            _filter = f;
            _selectedId = null;
          }),
        ),
      ],
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: Space.xl),
          child: _empty(context, s),
        )
      else
        for (var gi = 0; gi < groups.length; gi++) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, Space.xl, Space.xs, Space.sm),
            child: Row(children: [
              Text(dayLabel(groups[gi].$1),
                  style: context.tt.labelLarge?.copyWith(color: context.cs.onSurfaceVariant)),
              const Spacer(),
              Text(
                inr(groups[gi].$2.where(isActive).fold(0.0, (a, t) => a + t.total)),
                style: context.tt.labelMedium
                    ?.copyWith(color: context.cs.onSurfaceVariant, fontFeatures: tabular),
              ),
            ]),
          ),
          FadeSlideIn(
            index: gi + 2,
            child: Panel(
              padding: const EdgeInsets.all(Space.xs),
              child: Column(children: [
                for (var i = 0; i < groups[gi].$2.length; i++) ...[
                  if (i > 0) Divider(height: 1, indent: 64, color: context.line),
                  PurchaseRow(
                    txn: groups[gi].$2[i],
                    snapshot: s,
                    selected: split && selected?.id == groups[gi].$2[i].id,
                    onTap: split ? () => setState(() => _selectedId = groups[gi].$2[i].id) : null,
                  ),
                ],
              ]),
            ),
          ),
        ],
    ];
  }

  Widget _empty(BuildContext context, BooksSnapshot s) {
    final anyOfType = s.txns.any((t) => t.type == _tab.type.name);
    final filtered = anyOfType && (_q.isNotEmpty || _filter != PurchaseFilter.all || _category != null);
    if (filtered) {
      return EmptyIllustration(
        icon: Icons.search_off_rounded,
        title: 'Nothing matches',
        message: 'Try another search or filter.',
        action: TextButton(
          onPressed: () => setState(() {
            _search.clear();
            _q = '';
            _filter = PurchaseFilter.all;
            _category = null;
          }),
          child: const Text('Clear filters'),
        ),
      );
    }
    final (title, message) = switch (_tab) {
      PurchaseTab.bills => (
          'Record your first purchase',
          'Add a supplier bill to track stock coming in, GST you can claim and what you owe.'
        ),
      PurchaseTab.orders => ('No purchase orders', 'Send suppliers an order, then turn it into a bill when goods arrive.'),
      PurchaseTab.paymentsOut => ('No payments yet', 'Payments to suppliers settle their oldest bills first.'),
      PurchaseTab.debitNotes => ('No debit notes', 'Use a debit note when you return goods to a supplier.'),
      PurchaseTab.expenses => (
          anyOfType ? 'No expenses in ${monthYear(_month)}' : 'Track your first expense',
          'Rent, salaries, electricity and more, sorted by category.'
        ),
    };
    return EmptyIllustration(
      icon: iconFor(_tab.type),
      color: colorFor(_tab.type),
      title: title,
      message: message,
      action: GradientButton(
        label: _newLabel,
        icon: Icons.add_rounded,
        onPressed: () => openNewTxn(context, _tab.type),
      ),
    );
  }
}
