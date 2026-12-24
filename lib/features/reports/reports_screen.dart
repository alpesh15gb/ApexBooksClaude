import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/sections.dart';
import '../../data/insights.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../nav.dart';
import '../transactions/txn_list_screen.dart';
import 'business_reports.dart';
import 'gst_report_screens.dart';
import 'profit_stock_reports.dart';

/// One entry in the reports hub.
class ReportDef {
  const ReportDef({
    required this.id,
    required this.group,
    required this.title,
    required this.description,
    required this.icon,
    required this.color,
    required this.open,
    this.keywords = '',
  });

  final String id;
  final String group;
  final String title;
  final String description;
  final IconData icon;
  final Color color;
  final void Function(BuildContext context) open;
  final String keywords;

  bool matches(String q) {
    if (q.isEmpty) return true;
    final hay = '$title $description $group $keywords'.toLowerCase();
    return q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).every(hay.contains);
  }
}

void _push(BuildContext c, Widget w) => push(c, w);

/// Every report, in hub order. Business health comes first because it is
/// what most owners open.
final List<ReportDef> reportCatalog = [
  // Business health
  ReportDef(
    id: 'pl',
    group: 'Business health',
    title: 'Profit & Loss',
    description: 'Net sales, cost of goods, expenses and what you kept',
    icon: Icons.insights_rounded,
    color: AppColors.brand,
    keywords: 'profit loss income statement margin p&l',
    open: (c) => _push(c, const ProfitLossReport()),
  ),
  ReportDef(
    id: 'billprofit',
    group: 'Business health',
    title: 'Profit by bill',
    description: 'What each sale brought in, cost and left you',
    icon: Icons.receipt_long_rounded,
    color: AppColors.positive,
    keywords: 'bill wise profit invoice margin',
    open: (c) => _push(c, const BillProfitReport()),
  ),
  ReportDef(
    id: 'itemprofit',
    group: 'Business health',
    title: 'Profit by item',
    description: 'Which items earn you the most',
    icon: Icons.sell_rounded,
    color: AppColors.violet,
    keywords: 'item wise profit product margin',
    open: (c) => _push(c, const ItemProfitReport()),
  ),
  ReportDef(
    id: 'cashflow',
    group: 'Business health',
    title: 'Cash flow',
    description: 'Money in and out of cash and bank, month by month',
    icon: Icons.swap_vert_rounded,
    color: AppColors.accent,
    keywords: 'cash money in out payment mode',
    open: (c) => _push(c, const CashFlowReport()),
  ),
  ReportDef(
    id: 'expenses',
    group: 'Business health',
    title: 'Expense report',
    description: 'Where your money goes, by category',
    icon: Icons.pie_chart_rounded,
    color: AppColors.negative,
    keywords: 'expense spending category rent salary',
    open: (c) => _push(c, const CategoryReport()),
  ),
  ReportDef(
    id: 'income',
    group: 'Business health',
    title: 'Other income report',
    description: 'Interest, commission and other income by category',
    icon: Icons.savings_rounded,
    color: AppColors.positive,
    keywords: 'income interest commission',
    open: (c) => _push(c, const CategoryReport(type: TxnType.otherIncome)),
  ),
  ReportDef(
    id: 'cashbank',
    group: 'Business health',
    title: 'Cash & bank',
    description: 'Balances and statements for each account',
    icon: Icons.account_balance_rounded,
    color: AppColors.sky,
    keywords: 'bank account balance statement',
    open: (c) => goSection(c, AppSection.cashBank),
  ),

  // GST
  ReportDef(
    id: 'gstr1',
    group: 'GST returns',
    title: 'GSTR-1',
    description: 'Outward supplies: B2B, B2C, notes and HSN summary',
    icon: Icons.upload_file_rounded,
    color: AppColors.violet,
    keywords: 'gst return outward b2b b2c hsn',
    open: (c) => _push(c, const Gstr1Screen()),
  ),
  ReportDef(
    id: 'gstr3b',
    group: 'GST returns',
    title: 'GSTR-3B',
    description: 'Output tax, input credit and GST to pay in cash',
    icon: Icons.receipt_rounded,
    color: AppColors.pink,
    keywords: 'gst return itc input credit tax payable',
    open: (c) => _push(c, const Gstr3bScreen()),
  ),

  ReportDef(
    id: 'gstrates',
    group: 'GST returns',
    title: 'GST by rate',
    description: 'Sales and purchases at each GST rate',
    icon: Icons.percent_rounded,
    color: AppColors.accent,
    keywords: 'gst tax rate slab summary 5 12 18 28',
    open: (c) => _push(c, const GstByRateReport()),
  ),
  ReportDef(
    id: 'gst2b',
    group: 'GST returns',
    title: 'Purchase GST by supplier',
    description: 'Bills to compare with GSTR-2B on the portal',
    icon: Icons.fact_check_rounded,
    color: AppColors.sky,
    keywords: 'gstr-2b 2a input credit itc match supplier purchase',
    open: (c) => _push(c, const PurchaseGstReport()),
  ),

  // Transactions
  ReportDef(
    id: 'sales',
    group: 'Transactions',
    title: 'Sales report',
    description: 'Every invoice and credit note with payment status',
    icon: Icons.trending_up_rounded,
    color: AppColors.positive,
    keywords: 'sale invoice register credit note',
    open: (c) => _push(c, const RegisterReport(side: TxnSide.sale)),
  ),
  ReportDef(
    id: 'purchases',
    group: 'Transactions',
    title: 'Purchase report',
    description: 'Every bill and debit note with payment status',
    icon: Icons.shopping_bag_rounded,
    color: AppColors.brand,
    keywords: 'purchase bill register debit note',
    open: (c) => _push(c, const RegisterReport(side: TxnSide.purchase)),
  ),
  ReportDef(
    id: 'daybook',
    group: 'Transactions',
    title: 'Day book',
    description: 'Everything recorded on a day, with money in and out',
    icon: Icons.menu_book_rounded,
    color: AppColors.warning,
    keywords: 'day book daily entries',
    open: (c) => _push(c, const DayBookReport()),
  ),
  ReportDef(
    id: 'alltxns',
    group: 'Transactions',
    title: 'All transactions',
    description: 'Search and filter every document',
    icon: Icons.list_alt_rounded,
    color: AppColors.muted,
    keywords: 'transactions documents list',
    open: (c) => _push(c, const TxnListScreen()),
  ),

  // Parties
  ReportDef(
    id: 'partybal',
    group: 'Parties',
    title: 'All parties balance',
    description: 'Who owes you and whom you owe',
    icon: Icons.people_alt_rounded,
    color: AppColors.sky,
    keywords: 'party customer supplier receivable payable outstanding',
    open: (c) => _push(c, const PartyBalancesReport()),
  ),
  ReportDef(
    id: 'ageing',
    group: 'Parties',
    title: 'Receivable ageing',
    description: 'What customers owe, by how old it is',
    icon: Icons.hourglass_bottom_rounded,
    color: AppColors.negative,
    keywords: 'ageing aging overdue receivable outstanding',
    open: (c) => _push(c, const AgeingReport()),
  ),
  ReportDef(
    id: 'payageing',
    group: 'Parties',
    title: 'Supplier dues ageing',
    description: 'What you owe suppliers, by how old it is',
    icon: Icons.hourglass_top_rounded,
    color: AppColors.warning,
    keywords: 'ageing aging payable supplier outstanding bills',
    open: (c) => _push(c, const AgeingReport(side: TxnSide.purchase)),
  ),
  ReportDef(
    id: 'statement',
    group: 'Parties',
    title: 'Party statement',
    description: 'Open a party to see and share their ledger',
    icon: Icons.contact_page_rounded,
    color: AppColors.violet,
    keywords: 'party ledger statement',
    open: (c) => goSection(c, AppSection.parties),
  ),

  // Items
  ReportDef(
    id: 'stock',
    group: 'Items and stock',
    title: 'Stock summary',
    description: 'Quantity and value of every product',
    icon: Icons.inventory_2_rounded,
    color: AppColors.brand,
    keywords: 'stock inventory value',
    open: (c) => _push(c, const StockSummaryReport()),
  ),
  ReportDef(
    id: 'stockdate',
    group: 'Items and stock',
    title: 'Stock on a date',
    description: 'Quantity and value of stock on any past day',
    icon: Icons.event_note_rounded,
    color: AppColors.sky,
    keywords: 'stock closing opening year end date inventory',
    open: (c) => _push(c, const StockOnDateReport()),
  ),
  ReportDef(
    id: 'lowstock',
    group: 'Items and stock',
    title: 'Low stock',
    description: 'Items at or below their low stock level',
    icon: Icons.warning_amber_rounded,
    color: AppColors.warning,
    keywords: 'low stock reorder out of stock',
    open: (c) => _push(c, const StockSummaryReport(lowOnly: true)),
  ),
  ReportDef(
    id: 'itemsales',
    group: 'Items and stock',
    title: 'Item-wise sales',
    description: 'Best sellers by quantity and value',
    icon: Icons.leaderboard_rounded,
    color: AppColors.positive,
    keywords: 'item product best seller sales',
    open: (c) => _push(c, const ItemWiseReport(side: TxnSide.sale)),
  ),
  ReportDef(
    id: 'itempurchases',
    group: 'Items and stock',
    title: 'Item-wise purchases',
    description: 'What you buy most, by quantity and value',
    icon: Icons.bar_chart_rounded,
    color: AppColors.accent,
    keywords: 'item product purchase',
    open: (c) => _push(c, const ItemWiseReport(side: TxnSide.purchase)),
  ),
];

/// Fits beside a report's name: "Overdue 4d", "Due today", "Due in 3d".
String _dueShort(DueDate d) => d.isOverdue
    ? 'Overdue ${-d.daysLeft}d'
    : d.either
        ? 'Due 22 or 24'
        : d.daysLeft == 0
            ? 'Due today'
            : 'Due in ${d.daysLeft}d';

const _pinKey = 'reports.pinned';

/// Reports hub: search, pinned favourites and grouped report cards.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  String _query = '';

  Future<void> _togglePin(List<String> pinned, String id) async {
    final next = [...pinned];
    next.contains(id) ? next.remove(id) : next.add(id);
    await ref.read(settingsRepoProvider).set(_pinKey, next.join(','));
    ref.invalidate(settingsMapProvider);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsMapProvider).value ?? const <String, String>{};
    final pinned = (settings[_pinKey] ?? '').split(',').where((s) => s.isNotEmpty).toList();
    final gstRegistered = ref.watch(businessProvider).value?.isGstRegistered ?? false;
    final txns = gstRegistered ? ref.watch(snapshotProvider).value?.txns : null;
    final dues = {if (txns != null) for (final d in gstDueDates(settings, txns)) d.title: d};

    final shown = reportCatalog.where((r) => r.matches(_query)).toList();
    final groups = <String, List<ReportDef>>{};
    for (final r in shown) {
      groups.putIfAbsent(r.group, () => []).add(r);
    }
    final favs = _query.isEmpty
        ? [for (final id in pinned) ...reportCatalog.where((r) => r.id == id)]
        : const <ReportDef>[];

    Widget card(ReportDef r) {
      final due = dues[r.title];
      return _ReportCard(
        def: r,
        pinned: pinned.contains(r.id),
        badge: due != null && gstRegistered ? due : null,
        onPin: () => _togglePin(pinned, r.id),
      );
    }

    // Phones: one row per report, the GST due date as a chip, and pinning
    // from a long press so the row keeps one tap target.
    final phone = isPhone(context);
    Widget row(ReportDef r) {
      final due = gstRegistered ? dues[r.title] : null;
      final isPinned = pinned.contains(r.id);
      return MenuRow(
        key: ValueKey('report-${r.id}'),
        title: r.title,
        subtitle: r.description,
        icon: r.icon,
        color: r.color,
        onTap: () => r.open(context),
        onLongPress: () => showActionSheet(context, title: r.title, actions: [
          SheetAction(Icons.open_in_new_rounded, 'Open', () => r.open(context)),
          SheetAction(isPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded, isPinned ? 'Unpin' : 'Pin to top',
              () => _togglePin(pinned, r.id)),
        ]),
        trailing: due != null
            ? StatusChip(_dueShort(due),
                tone: due.daysLeft <= 3
                    ? StatusTone.danger
                    : due.daysLeft <= 7
                        ? StatusTone.warning
                        : StatusTone.success)
            : isPinned
                ? const Padding(
                    padding: EdgeInsets.all(Space.xs),
                    child: Icon(Icons.push_pin_rounded, size: 18, color: AppColors.warning),
                  )
                : null,
      );
    }

    var index = 0;
    final children = <Widget>[
      if (favs.isNotEmpty) ...[
        const SectionHeader('Pinned'),
        FadeSlideIn(
          index: index++,
          child: SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: favs.length,
              separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
              itemBuilder: (context, i) => ActionPill(
                icon: favs[i].icon,
                label: _shortTitle(favs[i]),
                onPressed: () => favs[i].open(context),
              ),
            ),
          ),
        ),
      ],
      for (final g in groups.entries)
        if (phone) ...[
          const SizedBox(height: Space.lg),
          FadeSlideIn(
            index: index++,
            child: PhoneCard(title: g.key, children: [
              if (g.key == 'GST returns' && !gstRegistered)
                Padding(
                  padding: const EdgeInsets.fromLTRB(kPhonePad, Space.md, kPhonePad, Space.md),
                  child: Text('Add your GSTIN in settings to use these', style: context.tt.bodySmall),
                ),
              for (final r in g.value) row(r),
            ]),
          ),
        ] else ...[
          SectionHeader(g.key, subtitle: g.key == 'GST returns' && !gstRegistered ? 'Add your GSTIN in settings to use these' : null),
          FadeSlideIn(
            index: index++,
            child: AutoGrid(minItemWidth: 300, maxColumns: 3, children: [for (final r in g.value) card(r)]),
          ),
        ],
      if (shown.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: Space.xxxl),
          child: EmptyIllustration(
            icon: Icons.search_off_rounded,
            title: 'No reports match "$_query"',
            message: 'Try words like profit, GST, stock or overdue.',
          ),
        ),
    ];

    return AppPage(
      title: 'Reports',
      subtitle: phone ? null : 'Profit, GST, dues and stock. Save most of them as PDF or CSV',
      toolbar: SearchPill(hint: 'Search reports', onChanged: (v) => setState(() => _query = v.trim())),
      children: children,
    );
  }

  static String _shortTitle(ReportDef r) => r.id == 'pl' ? 'P&L' : r.title;
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.def, required this.pinned, required this.onPin, this.badge});
  final ReportDef def;
  final bool pinned;
  final VoidCallback onPin;
  final DueDate? badge;

  @override
  Widget build(BuildContext context) {
    final b = badge;
    return Panel(
      onTap: () => def.open(context),
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.xs, Space.md),
      child: Row(children: [
        IconBadge(def.icon, color: def.color, size: 44),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Flexible(
                child: Text(def.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
              if (b != null) ...[
                const SizedBox(width: Space.sm),
                Badge2(
                  _dueShort(b),
                  color: b.daysLeft <= 3 ? AppColors.negative : b.daysLeft <= 7 ? AppColors.warning : AppColors.positive,
                ),
              ],
            ]),
            const SizedBox(height: 2),
            SizedBox(
              height: 36,
              child: Text(def.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
            ),
          ]),
        ),
        IconButton(
          tooltip: pinned ? 'Unpin' : 'Pin to top',
          onPressed: onPin,
          icon: Icon(pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              size: 20, color: pinned ? AppColors.warning : context.cs.onSurfaceVariant),
        ),
      ]),
    );
  }
}
