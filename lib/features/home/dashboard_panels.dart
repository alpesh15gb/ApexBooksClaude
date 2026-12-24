import 'package:collection/collection.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../account/account_menu.dart';
import '../../data/insights.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../app/sections.dart';
import '../companies/company_switcher.dart';
import '../nav.dart';
import '../reports/business_reports.dart';
import '../transactions/txn_list_screen.dart';
import '../transactions/txn_tile.dart';

// Building blocks of the dashboard. Each one is a self-contained panel so
// the screen can arrange them in one column on phones and two on desktop.

final _monthShort = DateFormat('MMM');
final _weekday = DateFormat('EEEE, d MMMM');

/// Greeting, business name, date and (on wide windows) search and New sale.
class DashboardHeader extends StatelessWidget {
  const DashboardHeader({
    super.key,
    required this.greeting,
    required this.business,
    required this.today,
    required this.wide,
  });

  final String greeting;
  final String business;
  final DateTime today;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(greeting,
            style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w500)),
        const SizedBox(height: 2),
        CompanyNameButton(
          child: Text(business,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.6)),
        ),
        const SizedBox(height: 4),
        Row(children: [
          Icon(Icons.calendar_today_rounded, size: 13, color: context.cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Flexible(
            child: Text('${_weekday.format(today)}  ·  ${fyLabel(today)}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
          ),
        ]),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xs, Space.lg, Space.xs, Space.lg),
      child: Row(
        children: [
          Expanded(child: title),
          if (wide) ...[
            GradientButton(
              label: 'New sale',
              icon: Icons.add_rounded,
              onPressed: () => openNewTxn(context, TxnType.saleInvoice),
            ),
          ],
          const SizedBox(width: Space.sm),
          const AccountAvatarButton(),
        ],
      ),
    );
  }
}

/// Gradient hero: this month's sales, change, trend chart and three
/// supporting figures.
class SalesHero extends StatelessWidget {
  const SalesHero({super.key, required this.s, required this.range, required this.onRange});
  final Insights s;
  final int range;
  final ValueChanged<int> onRange;

  @override
  Widget build(BuildContext context) {
    final months = s.last(range);
    final points = [for (final m in months) ChartPoint(_monthShort.format(m.month), m.sales)];
    final every = range > 6 ? 2 : 1;
    const soft = Color(0xCCFFFFFF);
    Widget mini(String label, double v) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: soft, fontSize: 12, fontWeight: FontWeight.w500)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(inrRound(v),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, fontFeatures: tabular)),
            ),
          ]),
        );
    return HeroCard(
      padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.auto_graph_rounded, size: 18, color: soft),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('Sales this month', style: TextStyle(color: soft, fontWeight: FontWeight.w600)),
            ),
            _RangeToggle(value: range, onChanged: onRange),
          ]),
          const SizedBox(height: Space.md),
          AnimatedNumber(
            value: s.salesMonth,
            format: inr,
            builder: (_, v) => MoneyText(v, size: 36, color: Colors.white),
          ),
          const SizedBox(height: Space.sm),
          Row(children: [
            if (s.salesDelta != null) ...[
              DeltaChip(s.salesDelta, onDark: true),
              const SizedBox(width: 8),
              const Flexible(
                child: Text('vs same days last month',
                    style: TextStyle(color: soft, fontSize: 12), overflow: TextOverflow.ellipsis),
              ),
            ] else
              Flexible(
                child: Text(
                    points.every((p) => p.value == 0) ? 'Your trend appears here as you bill' : 'Last $range months',
                    style: const TextStyle(color: soft, fontSize: 12), overflow: TextOverflow.ellipsis),
              ),
            const SizedBox(width: 12),
            Text('Today ${inrRound(s.salesToday)}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: Space.lg),
          AreaChart(points: points, color: Colors.white, height: 110, showAxis: false),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < points.length; i++)
                Text(i % every == (points.length - 1) % every ? points[i].label : '',
                    style: const TextStyle(color: soft, fontSize: 10.5, fontWeight: FontWeight.w500)),
            ],
          ),
          const SizedBox(height: Space.lg),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.16)),
          const SizedBox(height: Space.md),
          Row(children: [
            mini('Received', s.receivedMonth),
            mini('Profit (est.)', s.profitMonth),
            mini('Purchases', s.purchasesMonth),
          ]),
        ],
      ),
    );
  }
}

class _RangeToggle extends StatelessWidget {
  const _RangeToggle({required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final r in const [6, 12])
            GestureDetector(
              onTap: () => onChanged(r),
              child: AnimatedContainer(
                duration: Motion.fast,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: r == value ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(Radii.pill),
                ),
                child: Text('${r}M',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: r == value ? AppColors.brand : Colors.white)),
              ),
            ),
        ]),
      );
}

/// The four key balances with sparklines.
class KeyFigures extends StatelessWidget {
  const KeyFigures({super.key, required this.s, this.minWidth = 200});
  final Insights s;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final six = s.last(6);
    final prev = s.months.length > 1 ? s.months[s.months.length - 2] : null;
    final overdueN = s.overdue.length;
    return AutoGrid(
      minItemWidth: minWidth,
      maxColumns: 4,
      children: [
        StatCard(
          label: 'To collect',
          value: inrShort(s.toCollect),
          animateValue: s.toCollect,
          formatValue: inrShort,
          icon: Icons.south_west_rounded,
          color: AppColors.positive,
          trend: [for (final m in six) m.receivable],
          caption: overdueN == 0 ? 'Nothing overdue' : '${inrRound(s.overdueTotal)} overdue',
          onTap: () => goSection(context, AppSection.parties),
        ),
        StatCard(
          label: 'To pay',
          value: inrShort(s.toPay),
          animateValue: s.toPay,
          formatValue: inrShort,
          icon: Icons.north_east_rounded,
          color: AppColors.negative,
          trend: [for (final m in six) m.payable],
          caption: s.billsOverdue.isEmpty ? 'No bills overdue' : '${inrRound(s.billsOverdueTotal)} past due',
          onTap: () => goSection(context, AppSection.parties),
        ),
        StatCard(
          label: 'Cash & bank',
          value: inrShort(s.cashBank),
          animateValue: s.cashBank,
          formatValue: inrShort,
          icon: Icons.account_balance_wallet_rounded,
          color: AppColors.sky,
          trend: [for (final m in six) m.cashBank],
          delta: prev == null ? null : pctChange(s.cashBank, prev.cashBank),
          caption: 'Net ${s.months.last.net >= 0 ? 'in' : 'out'} ${inrRound(s.months.last.net.abs())} this month',
          onTap: () => goSection(context, AppSection.cashBank),
        ),
        StatCard(
          label: 'Expenses',
          value: inrShort(s.expensesMonth),
          animateValue: s.expensesMonth,
          formatValue: inrShort,
          icon: Icons.receipt_rounded,
          color: AppColors.warning,
          trend: [for (final m in six) m.expenses],
          delta: prev == null ? null : pctChange(s.expensesMonth, prev.expenses),
          goodWhenUp: false,
          caption: s.expenseByCategory.isEmpty ? 'None this month' : 'This month, most on ${s.expenseByCategory.keys.first}',
          onTap: () => push(context, const CategoryReport()),
        ),
      ],
    );
  }
}

/// Four big buttons for the jobs people do every day.
class QuickActions extends StatelessWidget {
  const QuickActions({super.key});

  @override
  Widget build(BuildContext context) {
    final tiles = [
      ActionTile(
        icon: iconFor(TxnType.saleInvoice),
        color: colorFor(TxnType.saleInvoice),
        label: 'New sale',
        onTap: () => openNewTxn(context, TxnType.saleInvoice),
      ),
      ActionTile(
        icon: iconFor(TxnType.paymentIn),
        color: colorFor(TxnType.paymentIn),
        label: 'Get paid',
        onTap: () => openNewTxn(context, TxnType.paymentIn),
      ),
      ActionTile(
        icon: iconFor(TxnType.purchaseBill),
        color: colorFor(TxnType.purchaseBill),
        label: 'Purchase',
        onTap: () => openNewTxn(context, TxnType.purchaseBill),
      ),
      ActionTile(
        icon: iconFor(TxnType.expense),
        color: colorFor(TxnType.expense),
        label: 'Expense',
        onTap: () => openNewTxn(context, TxnType.expense),
      ),
      ActionTile(
        icon: Icons.apps_rounded,
        color: AppColors.violet,
        label: 'More',
        onTap: () => showCreateMenu(context),
      ),
    ];
    return LayoutBuilder(builder: (context, c) {
      const gap = Space.sm;
      final shown = c.maxWidth < 440 ? tiles.sublist(0, 4) : tiles;
      final w = (c.maxWidth - gap * (shown.length - 1)) / shown.length;
      return Row(children: [
        for (var i = 0; i < shown.length; i++) ...[
          if (i > 0) const SizedBox(width: gap),
          SizedBox(width: w, child: shown[i]),
        ],
      ]);
    });
  }
}

/// A row inside an attention panel.
class _AlertRow extends StatelessWidget {
  const _AlertRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final String? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 10),
          child: Row(children: [
            IconBadge(icon, color: color, size: 38),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.titleSmall?.copyWith(fontSize: 14)),
                const SizedBox(height: 2),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
              ]),
            ),
            if (trailing != null) ...[
              const SizedBox(width: Space.sm),
              Text(trailing!,
                  style: context.tt.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular, color: color, fontSize: 14)),
            ],
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 20, color: context.cs.onSurfaceVariant),
          ]),
        ),
      );
}

/// Overdue invoices, bills to pay, low stock and credit limits.
class AttentionPanel extends StatelessWidget {
  const AttentionPanel({super.key, required this.s, this.showLowStock = true});
  final Insights s;
  final bool showLowStock;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    if (s.overdue.isNotEmpty) {
      final oldest = s.overdue.map((o) => o.daysLate).max;
      rows.add(_AlertRow(
        icon: Icons.schedule_rounded,
        color: AppColors.negative,
        title: '${s.overdue.length} overdue invoice${s.overdue.length == 1 ? '' : 's'}',
        subtitle: 'Oldest is $oldest day${oldest == 1 ? '' : 's'} late',
        trailing: inrShort(s.overdueTotal),
        onTap: () => push(context, const TxnListScreen(type: TxnType.saleInvoice, onlyOverdue: true)),
      ));
      for (final o in s.overdue.take(2)) {
        rows.add(Padding(
          padding: const EdgeInsets.only(left: 50),
          child: ListRow(
            dense: true,
            title: o.txn.partyName.isEmpty ? 'Cash sale' : o.txn.partyName,
            subtitle: '${docNumber(o.txn)} · ${o.daysLate}d late',
            trailing: inr(o.due),
            onTap: () => openTxn(context, o.txn),
          ),
        ));
      }
    }
    if (s.dueThisWeek.isNotEmpty) {
      final total = s.dueThisWeek.map((o) => o.due).sum;
      rows.add(_AlertRow(
        icon: Icons.event_available_rounded,
        color: AppColors.warning,
        title: '${s.dueThisWeek.length} due in the next 7 days',
        subtitle: 'Send a reminder before they fall overdue',
        trailing: inrShort(total),
        onTap: () => push(context, const TxnListScreen(type: TxnType.saleInvoice)),
      ));
    }
    if (s.billsOverdue.isNotEmpty) {
      rows.add(_AlertRow(
        icon: Icons.receipt_long_rounded,
        color: AppColors.violet,
        title: '${s.billsOverdue.length} bill${s.billsOverdue.length == 1 ? '' : 's'} to pay',
        subtitle: 'Past the supplier\'s due date',
        trailing: inrShort(s.billsOverdueTotal),
        onTap: () => push(context, const TxnListScreen(type: TxnType.purchaseBill, onlyOverdue: true)),
      ));
    }
    if (showLowStock && s.lowStock.isNotEmpty) {
      final out = s.lowStock.where((l) => l.isOut).length;
      rows.add(_AlertRow(
        icon: Icons.inventory_2_rounded,
        color: AppColors.warning,
        title: '${s.lowStock.length} item${s.lowStock.length == 1 ? '' : 's'} low on stock',
        subtitle: out > 0
            ? '$out out of stock · ${s.lowStock.take(2).map((l) => l.item.name).join(', ')}'
            : s.lowStock.take(3).map((l) => l.item.name).join(', '),
        onTap: () => push(context, const StockSummaryReport(lowOnly: true)),
      ));
    }
    for (final p in s.overLimit.take(3)) {
      rows.add(_AlertRow(
        icon: Icons.speed_rounded,
        color: AppColors.pink,
        title: '${p.party.name} is over the credit limit',
        subtitle: 'Owes ${inrRound(p.balance)} against a limit of ${inrRound(p.party.creditLimit)}',
        trailing: '+${inrShort(p.over)}',
        onTap: () => openParty(context, p.party.id),
      ));
    }

    return Panel(
      padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.sm),
          child: Row(children: [
            Text('Needs attention', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            if (rows.isNotEmpty) Badge2('${s.attentionCount + s.dueThisWeek.length}', color: AppColors.negative),
          ]),
        ),
        const SizedBox(height: Space.sm),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.md),
            child: Row(children: [
              const IconBadge(Icons.check_rounded, color: AppColors.positive, size: 38),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('All clear', style: context.tt.titleSmall),
                  Text('No overdue invoices, bills or stock alerts.', style: context.tt.bodySmall),
                ]),
              ),
            ]),
          )
        else
          ...rows,
      ]),
    );
  }
}

/// Next GSTR-1 and GSTR-3B due dates.
class GstCalendar extends StatelessWidget {
  const GstCalendar({super.key, required this.s, required this.registered, required this.onSetUp});
  final Insights s;
  final bool registered;
  final VoidCallback onSetUp;

  @override
  Widget build(BuildContext context) {
    if (!registered) {
      return Panel(
        onTap: onSetUp,
        child: Row(children: [
          const IconBadge(Icons.verified_outlined, color: AppColors.brand, size: 40),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Track GST due dates', style: context.tt.titleSmall),
              const SizedBox(height: 2),
              Text('Add your GSTIN in Settings to see GSTR-1 and GSTR-3B reminders.', style: context.tt.bodySmall),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: context.cs.onSurfaceVariant),
        ]),
      );
    }
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('GST calendar',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
          TextButton(onPressed: () => goSection(context, AppSection.reports), child: const Text('Returns')),
        ]),
        const SizedBox(height: Space.sm),
        if (isPhone(context))
          // One tile per row: two side by side don't fit at 360 px.
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < s.gstDue.length; i++) ...[
              if (i > 0) const SizedBox(height: Space.sm),
              _DueTile(d: s.gstDue[i]),
            ],
          ])
        else
          Row(children: [
            for (var i = 0; i < s.gstDue.length; i++) ...[
              if (i > 0) const SizedBox(width: Space.md),
              Expanded(child: _DueTile(d: s.gstDue[i])),
            ],
          ]),
      ]),
    );
  }
}

class _DueTile extends StatelessWidget {
  const _DueTile({required this.d});
  final DueDate d;

  @override
  Widget build(BuildContext context) {
    final color = d.daysLeft <= 3
        ? AppColors.negative
        : d.daysLeft <= 7
            ? AppColors.warning
            : AppColors.positive;
    final when = d.daysLeft == 0
        ? 'Due today'
        : d.daysLeft == 1
            ? 'Due tomorrow'
            : 'In ${d.daysLeft} days';
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDark ? 0.14 : 0.07),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(children: [
        Container(
          width: 44,
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(color: context.panel, borderRadius: BorderRadius.circular(Radii.sm)),
          child: Column(children: [
            Text('${d.date.day}',
                style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.0, color: color)),
            Text(_monthShort.format(d.date).toUpperCase(),
                style: context.tt.labelSmall?.copyWith(fontSize: 9.5, letterSpacing: 0.5)),
          ]),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            Text('For ${d.period}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
            const SizedBox(height: 2),
            Text(when,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700)),
          ]),
        ),
      ]),
    );
  }
}

/// Plain-language observations.
class TipsPanel extends StatelessWidget {
  const TipsPanel({super.key, required this.tips});
  final List<InsightTip> tips;

  static Color toneColor(TipTone t) => switch (t) {
        TipTone.good => AppColors.positive,
        TipTone.bad => AppColors.negative,
        TipTone.warn => AppColors.warning,
        TipTone.info => AppColors.sky,
      };

  static IconData kindIcon(TipKind k) => switch (k) {
        TipKind.trend => Icons.trending_up_rounded,
        TipKind.overdue => Icons.schedule_rounded,
        TipKind.concentration => Icons.pie_chart_outline_rounded,
        TipKind.expenses => Icons.receipt_rounded,
        TipKind.cash => Icons.savings_outlined,
        TipKind.bestDay => Icons.star_outline_rounded,
        TipKind.collection => Icons.payments_outlined,
        TipKind.margin => Icons.percent_rounded,
      };

  @override
  Widget build(BuildContext context) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(gradient: AppGradients.brand, borderRadius: BorderRadius.circular(Radii.sm)),
              child: const Icon(Icons.auto_awesome_rounded, size: 16, color: Colors.white),
            ),
            const SizedBox(width: 10),
            Text('Insights', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: Space.md),
          if (tips.isEmpty)
            Text('Insights about your sales, cash and customers show up here once you start billing.',
                style: context.tt.bodySmall)
          else
            for (var i = 0; i < tips.length; i++) ...[
              if (i > 0) Divider(height: Space.xl, color: context.line),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                IconBadge(kindIcon(tips[i].kind), color: toneColor(tips[i].tone), size: 32),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tips[i].title, style: context.tt.titleSmall?.copyWith(fontSize: 14)),
                    const SizedBox(height: 3),
                    Text(tips[i].detail, style: context.tt.bodySmall?.copyWith(height: 1.4)),
                  ]),
                ),
              ]),
            ],
        ]),
      );
}

/// Money in against money out for the last six months.
class CashFlowPanel extends StatelessWidget {
  const CashFlowPanel({super.key, required this.s});
  final Insights s;

  @override
  Widget build(BuildContext context) {
    final six = s.last(6);
    final cur = six.last;
    final empty = six.every((m) => m.moneyIn == 0 && m.moneyOut == 0);
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Cash flow', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text('Money in and out of cash and bank', style: context.tt.bodySmall),
            ]),
          ),
          if (!empty) Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('Net this month', style: context.tt.labelSmall),
            Text('${cur.net >= 0 ? '+' : '-'}${inrRound(cur.net.abs())}',
                style: context.tt.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: tabular,
                    color: cur.net >= 0 ? AppColors.positive : AppColors.negative)),
          ]),
        ]),
        const SizedBox(height: Space.lg),
        if (empty)
          const EmptyIllustration(
            icon: Icons.swap_vert_rounded,
            title: 'No money in or out yet',
            message: 'Record a payment, a cash sale or an expense and it shows here month by month.',
          )
        else ...[
        BarChart(
          points: [for (final m in six) ChartPoint(_monthShort.format(m.month), m.moneyIn)],
          second: [for (final m in six) ChartPoint(_monthShort.format(m.month), m.moneyOut)],
          color: AppColors.positive,
          secondColor: AppColors.negative.withValues(alpha: 0.75),
          height: 170,
          highlightLast: false,
        ),
        const SizedBox(height: Space.sm),
        Row(children: [
          Expanded(child: ChartLegend(color: AppColors.positive, label: 'In', value: inrShort(cur.moneyIn))),
          const SizedBox(width: Space.lg),
          Expanded(child: ChartLegend(color: AppColors.negative, label: 'Out', value: inrShort(cur.moneyOut))),
        ]),
        ],
      ]),
    );
  }
}

/// This month's expenses as a donut.
class ExpenseDonutPanel extends StatelessWidget {
  const ExpenseDonutPanel({super.key, required this.s});
  final Insights s;

  @override
  Widget build(BuildContext context) {
    final entries = s.expenseByCategory.entries.toList();
    final top = entries.take(4).toList();
    final rest = entries.skip(4).map((e) => e.value).sum;
    final slices = [
      for (var i = 0; i < top.length; i++) ChartSlice(top[i].key, top[i].value, AppColors.series[i % AppColors.series.length]),
      if (rest > 0) ChartSlice('Others', rest, AppColors.muted),
    ];
    return Panel(
      onTap: () => push(context, const CategoryReport()),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Where the money went', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text('Expenses this month by category', style: context.tt.bodySmall),
        const SizedBox(height: Space.lg),
        if (slices.isEmpty)
          SizedBox(
            height: 150,
            child: Center(
              child: Text('No expenses recorded this month', style: context.tt.bodySmall),
            ),
          )
        else
          Row(children: [
            DonutChart(
              slices: slices,
              size: 136,
              thickness: 16,
              center: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('Total', style: context.tt.labelSmall),
                Text(inrShort(s.expensesMonth),
                    style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800, fontFeatures: tabular)),
              ]),
            ),
            const SizedBox(width: Space.lg),
            Expanded(
              child: Column(children: [
                for (final sl in slices) ChartLegend(color: sl.color, label: sl.label, value: inrShort(sl.value)),
              ]),
            ),
          ]),
      ]),
    );
  }
}

/// Ranked list with a share bar (top customers or top items).
class RankPanel extends StatelessWidget {
  const RankPanel({super.key, required this.title, required this.subtitle, required this.rows, required this.empty});
  final String title;
  final String subtitle;
  final List<RankRow> rows;
  final String empty;

  @override
  Widget build(BuildContext context) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(subtitle, style: context.tt.bodySmall),
          const SizedBox(height: Space.md),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.lg),
              child: Text(empty, style: context.tt.bodySmall),
            )
          else
            for (var i = 0; i < rows.length; i++) _RankTile(rank: i + 1, row: rows[i]),
        ]),
      );
}

class RankRow {
  const RankRow({required this.name, required this.detail, required this.amount, required this.share, this.onTap});
  final String name;
  final String detail;
  final double amount;
  final double share;
  final VoidCallback? onTap;
}

class _RankTile extends StatelessWidget {
  const _RankTile({required this.rank, required this.row});
  final int rank;
  final RankRow row;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.series[(rank - 1) % AppColors.series.length];
    return InkWell(
      onTap: row.onTap,
      borderRadius: BorderRadius.circular(Radii.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: context.isDark ? 0.22 : 0.12),
              borderRadius: BorderRadius.circular(Radii.sm),
            ),
            child: Text(row.name.isEmpty ? '?' : row.name.characters.first.toUpperCase(),
                style: TextStyle(color: color, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(row.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall?.copyWith(fontSize: 14)),
                ),
                Text(inrRound(row.amount),
                    style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular, fontSize: 14)),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: ProgressBar(value: row.share, color: color, height: 6)),
                const SizedBox(width: Space.sm),
                SizedBox(
                  width: 88,
                  child: Text(row.detail,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.labelSmall),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Latest documents.
class RecentActivity extends StatelessWidget {
  const RecentActivity({super.key, required this.books});
  final BooksSnapshot books;

  @override
  Widget build(BuildContext context) {
    final recent = books.txns.take(6).toList();
    return Panel(
      padding: const EdgeInsets.fromLTRB(Space.sm, Space.lg, Space.sm, Space.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.sm),
          child: Row(children: [
            Expanded(child: Text('Recent activity', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
            TextButton(onPressed: () => push(context, const TxnListScreen()), child: const Text('See all')),
          ]),
        ),
        if (recent.isEmpty)
          Padding(
            padding: const EdgeInsets.all(Space.lg),
            child: Text('Your invoices, payments and expenses will show up here.', style: context.tt.bodySmall),
          )
        else
          for (final t in recent) Material(type: MaterialType.transparency, child: TxnTile(txn: t, snapshot: books)),
      ]),
    );
  }
}

/// First-run guide shown until the first document exists.
class GetStartedPanel extends StatelessWidget {
  const GetStartedPanel({super.key, required this.hasParty, required this.hasItem});
  final bool hasParty;
  final bool hasItem;

  @override
  Widget build(BuildContext context) {
    Widget step(int n, bool done, String title, String text, String action, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? AppColors.positive : context.cs.primary.withValues(alpha: 0.1),
              ),
              child: done
                  ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                  : Text('$n', style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    style: context.tt.titleSmall?.copyWith(
                        decoration: done ? TextDecoration.lineThrough : null,
                        color: done ? context.cs.onSurfaceVariant : null)),
                Text(text, style: context.tt.bodySmall),
              ]),
            ),
            if (!done) TextButton(onPressed: onTap, child: Text(action)),
          ]),
        );
    return Panel(
      color: Color.alphaBlend(context.cs.primary.withValues(alpha: context.isDark ? 0.12 : 0.05), context.panel),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Get started in three steps', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text('Your dashboard fills up with charts and insights as you bill.', style: context.tt.bodySmall),
        const SizedBox(height: Space.sm),
        step(1, hasParty, 'Add a customer', 'Name and phone are enough', 'Add', () => openNewParty(context)),
        step(2, hasItem, 'Add an item', 'Price, unit and GST rate', 'Add', () => openNewItem(context)),
        step(3, false, 'Create your first invoice', 'Share it on WhatsApp in a tap', 'Start',
            () => openNewTxn(context, TxnType.saleInvoice)),
      ]),
    );
  }
}
