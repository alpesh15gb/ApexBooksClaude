import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sections.dart';
import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/insights.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../account/account_menu.dart';
import '../companies/company_switcher.dart';
import '../nav.dart';
import '../reports/business_reports.dart';
import '../sales/sales_logic.dart';
import '../transactions/txn_list_screen.dart';
import '../transactions/txn_tile.dart';

// The home screen on phones (below 840 px): short greeting, a compact
// sales card, quick create, what you're owed and owe, what needs attention
// and recent activity, then the insight panels.

final _dayMonth = DateFormat('d MMM');
final _weekdayShort = DateFormat('EEE, d MMM');

/// Short header: greeting and date on one line, the business name (opens
/// the company switcher), search and the account button.
class PhoneHomeHeader extends StatelessWidget {
  const PhoneHomeHeader({super.key, required this.greeting, required this.business, required this.today});
  final String greeting;
  final String business;
  final DateTime today;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.xs, Space.md, 0, Space.md),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$greeting, it\'s ${_weekdayShort.format(today)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              CompanyNameButton(
                child: Text(business,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4)),
              ),
            ]),
          ),
          IconButton(
            key: const Key('home-search'),
            tooltip: 'Search',
            onPressed: () => openSearch(context),
            icon: const Icon(Icons.search_rounded),
          ),
          const AccountAvatarButton(),
        ]),
      );
}

/// "Sales this month" as a compact card: the amount, change against the
/// same days last month, today's sales, a slim trend and three figures.
class PhoneSalesCard extends StatelessWidget {
  const PhoneSalesCard({super.key, required this.s});
  final Insights s;

  @override
  Widget build(BuildContext context) {
    // Up to today: the days to come would draw as a flat line.
    final daily = s.dailySalesThisMonth
        .take(math.max(s.today.day, s.dailySalesThisMonth.lastIndexWhere((v) => v != 0) + 1))
        .toList();
    var run = 0.0;
    final cumulative = [for (final d in daily) run += d];
    Widget mini(String label, double v, {Color? color}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(inrRound(v),
                  style: context.tt.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular, color: color)),
            ),
          ]),
        );
    return Panel(
      key: const Key('home-sales-card'),
      onTap: () => push(context, const RegisterReport(side: TxnSide.sale)),
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('Sales this month',
                style: context.tt.labelLarge?.copyWith(color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
          ),
          Text('Today ${inrRound(s.salesToday)}',
              style: context.tt.labelMedium?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular)),
        ]),
        const SizedBox(height: 4),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: MoneyText(inr(s.salesMonth), size: 28, color: context.cs.onSurface),
            ),
          ),
          if (s.salesDelta != null) ...[
            const SizedBox(width: Space.sm),
            Padding(padding: const EdgeInsets.only(bottom: 4), child: DeltaChip(s.salesDelta)),
          ],
        ]),
        if (cumulative.length > 1 && cumulative.last > 0) ...[
          const SizedBox(height: Space.sm),
          AreaChart(
            points: [for (var i = 0; i < cumulative.length; i++) ChartPoint('${i + 1}', cumulative[i])],
            color: AppColors.brand,
            height: 44,
            showAxis: false,
          ),
        ],
        const SizedBox(height: Space.sm),
        Divider(height: 1, color: context.line),
        const SizedBox(height: Space.sm),
        Row(children: [
          mini('Received', s.receivedMonth, color: AppColors.positive),
          mini('Profit (est.)', s.profitMonth, color: s.profitMonth < 0 ? AppColors.negative : null),
          mini('Purchases', s.purchasesMonth),
        ]),
      ]),
    );
  }
}

/// To collect, to pay and cash & bank in one strip.
class PhoneMoneyStrip extends StatelessWidget {
  const PhoneMoneyStrip({super.key, required this.s});
  final Insights s;

  @override
  Widget build(BuildContext context) => SummaryStrip(items: [
        SummaryItem('To collect', inrShort(s.toCollect),
            color: AppColors.positive, onTap: () => goSection(context, AppSection.parties)),
        SummaryItem('To pay', inrShort(s.toPay),
            color: AppColors.negative, onTap: () => goSection(context, AppSection.parties)),
        SummaryItem('Cash & bank', inrShort(s.cashBank), onTap: () => goSection(context, AppSection.cashBank)),
      ]);
}

/// Overdue invoices as rows, then the other alerts (due soon, bills to
/// pay, low stock, credit limits) as compact rows.
class PhoneAttention extends StatelessWidget {
  const PhoneAttention({super.key, required this.s, this.showLowStock = true});
  final Insights s;
  final bool showLowStock;

  @override
  Widget build(BuildContext context) {
    final cards = <Widget>[];
    if (s.overdue.isNotEmpty) {
      final rows = s.overdue.sortedBy<num>((o) => -o.daysLate).take(3).toList();
      cards.add(PhoneCard(
        key: const Key('home-overdue'),
        title: '${inrShort(s.overdueTotal)} overdue',
        action: 'See all',
        onAction: () => push(context, const TxnListScreen(type: TxnType.saleInvoice, onlyOverdue: true)),
        dividers: false,
        children: [
          for (final (i, o) in rows.indexed)
            PhoneListRow(
              title: o.txn.partyName.isEmpty ? 'Cash sale' : o.txn.partyName,
              subtitle: '${docNumber(o.txn)}, ${_dayMonth.format(o.txn.date)}',
              amount: inr(o.due),
              status: StatusChip('${o.daysLate}d late', tone: StatusTone.danger),
              divider: i < rows.length - 1,
              onTap: () => openTxn(context, o.txn),
            ),
        ],
      ));
    }

    final alerts = <Widget>[];
    if (s.dueThisWeek.isNotEmpty) {
      final total = s.dueThisWeek.map((o) => o.due).sum;
      alerts.add(MenuRow(
        icon: Icons.event_available_rounded,
        color: AppColors.warning,
        title: '${s.dueThisWeek.length} due in the next 7 days',
        subtitle: '${inrShort(total)} in all, worth a reminder before they fall overdue',
        onTap: () => push(context, const TxnListScreen(type: TxnType.saleInvoice, dueSoon: true)),
      ));
    }
    if (s.billsOverdue.isNotEmpty) {
      alerts.add(MenuRow(
        icon: Icons.receipt_long_rounded,
        color: AppColors.violet,
        title: '${s.billsOverdue.length} bill${s.billsOverdue.length == 1 ? '' : 's'} to pay',
        subtitle: '${inrShort(s.billsOverdueTotal)} past the supplier\'s due date',
        onTap: () => push(context, const TxnListScreen(type: TxnType.purchaseBill, onlyOverdue: true)),
      ));
    }
    if (showLowStock && s.lowStock.isNotEmpty) {
      final out = s.lowStock.where((l) => l.isOut).length;
      alerts.add(MenuRow(
        icon: Icons.inventory_2_rounded,
        color: AppColors.warning,
        title: '${s.lowStock.length} item${s.lowStock.length == 1 ? '' : 's'} low on stock',
        subtitle: out > 0
            ? '$out out of stock, ${s.lowStock.take(2).map((l) => l.item.name).join(', ')}'
            : s.lowStock.take(3).map((l) => l.item.name).join(', '),
        onTap: () => push(context, const StockSummaryReport(lowOnly: true)),
      ));
    }
    for (final p in s.overLimit.take(2)) {
      alerts.add(MenuRow(
        icon: Icons.speed_rounded,
        color: AppColors.pink,
        title: '${p.party.name} is over the credit limit',
        subtitle: 'Owes ${inrRound(p.balance)}, limit ${inrRound(p.party.creditLimit)}',
        onTap: () => openParty(context, p.party.id),
      ));
    }
    if (alerts.isNotEmpty) {
      cards.add(PhoneCard(key: const Key('home-attention'), title: 'Needs attention', children: alerts));
    }
    if (cards.isEmpty) {
      cards.add(PhoneCard(children: [
        const MenuRow(
          icon: Icons.check_rounded,
          color: AppColors.positive,
          title: 'All clear',
          subtitle: 'No overdue invoices, bills or stock alerts',
          chevron: false,
        ),
      ]));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, c) in cards.indexed) ...[if (i > 0) const SizedBox(height: Space.lg), c],
    ]);
  }
}

/// The latest documents as phone rows.
class PhoneRecentActivity extends StatelessWidget {
  const PhoneRecentActivity({super.key, required this.books});
  final BooksSnapshot books;

  @override
  Widget build(BuildContext context) {
    final recent = books.txns.take(5).toList();
    return PhoneCard(
      key: const Key('home-recent'),
      title: 'Recent activity',
      action: 'See all',
      onAction: () => push(context, const TxnListScreen()),
      dividers: false,
      children: [
        if (recent.isEmpty)
          const MenuRow(
            icon: Icons.receipt_long_outlined,
            title: 'Nothing yet',
            subtitle: 'Your invoices, payments and expenses show up here',
            chevron: false,
          )
        else
          for (final (i, t) in recent.indexed) _row(context, t, i == recent.length - 1),
      ],
    );
  }

  Widget _row(BuildContext context, Txn t, bool last) {
    final type = typeOf(t);
    final no = docNumber(t);
    final status = docStatus(t, books.dues[t.id] ?? 0);
    return PhoneListRow(
      leading: IconBadge(iconFor(type), color: colorFor(type), size: 36),
      title: txnTitle(t, books),
      subtitle: '${type.label}${no.isEmpty ? '' : ' $no'}, ${_dayMonth.format(t.date)}',
      amount: inr(t.total),
      status: status == DocStatus.done ? null : StatusChip(status.label, tone: toneFor(status)),
      divider: !last,
      onTap: () => openTxn(context, t),
    );
  }
}
