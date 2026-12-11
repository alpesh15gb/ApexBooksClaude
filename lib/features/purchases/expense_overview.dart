import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import 'purchase_logic.dart';

/// Month switcher plus a donut of the month's expenses by category.
/// Tapping a category filters the list below.
class ExpenseOverview extends StatelessWidget {
  const ExpenseOverview({
    super.key,
    required this.txns,
    required this.month,
    required this.onMonth,
    required this.category,
    required this.onCategory,
  });

  final List<Txn> txns;
  final DateTime month;
  final ValueChanged<DateTime> onMonth;
  final String? category;
  final ValueChanged<String?> onCategory;

  @override
  Widget build(BuildContext context) {
    final all = expenseByCategory(txns, month);
    final slices = topSlices(all, max: 6);
    final total = all.fold(0.0, (a, e) => a + e.value);
    final prev = monthTotal(txns, TxnType.expense, DateTime(month.year, month.month - 1, 1));
    final now = monthStart(DateTime.now());
    final colors = AppColors.series;
    Color colorOf(int i) => colors[i % colors.length];

    final donut = DonutChart(
      key: ValueKey('donut-${month.year}-${month.month}'),
      size: 150,
      thickness: 18,
      slices: total <= 0
          ? [ChartSlice('None', 1, context.line)]
          : [for (var i = 0; i < slices.length; i++) ChartSlice(slices[i].key, slices[i].value, colorOf(i))],
      center: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Spent', style: context.tt.labelSmall),
        Text(compactInr(total), style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      ]),
    );

    final legend = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (total <= 0)
        Text('No expenses in ${monthYear(month)} yet.', style: context.tt.bodyMedium)
      else
        for (var i = 0; i < slices.length; i++)
          InkWell(
            borderRadius: BorderRadius.circular(Radii.sm),
            onTap: slices[i].key == 'Other'
                ? null
                : () => onCategory(category == slices[i].key ? null : slices[i].key),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
              child: Row(children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: colorOf(i), borderRadius: BorderRadius.circular(3)),
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(slices[i].key,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.bodyMedium?.copyWith(
                          fontWeight: category == slices[i].key ? FontWeight.w800 : FontWeight.w500)),
                ),
                Text('${(slices[i].value / total * 100).round()}%', style: context.tt.bodySmall),
                const SizedBox(width: Space.md),
                SizedBox(
                  width: 92,
                  child: Text(inr(slices[i].value),
                      textAlign: TextAlign.right,
                      style: context.tt.labelLarge?.copyWith(fontFeatures: tabular)),
                ),
              ]),
            ),
          ),
    ]);

    return Panel(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconButton(
            tooltip: 'Previous month',
            onPressed: () => onMonth(DateTime(month.year, month.month - 1, 1)),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            child: Column(children: [
              Text(monthYear(month), style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(inr(total), style: context.tt.bodySmall?.copyWith(fontFeatures: tabular)),
                const SizedBox(width: 6),
                DeltaChip(percentChange(total, prev), goodWhenUp: false),
              ]),
            ]),
          ),
          IconButton(
            tooltip: 'Next month',
            onPressed: !month.isBefore(now) ? null : () => onMonth(DateTime(month.year, month.month + 1, 1)),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ]),
        const SizedBox(height: Space.md),
        LayoutBuilder(builder: (context, c) {
          if (c.maxWidth < 460) {
            return Column(children: [donut, const SizedBox(height: Space.lg), legend]);
          }
          return Row(children: [donut, const SizedBox(width: Space.xl), Expanded(child: legend)]);
        }),
        if (category != null) ...[
          const SizedBox(height: Space.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: InputChip(
              label: Text('Showing $category'),
              onDeleted: () => onCategory(null),
            ),
          ),
        ],
      ]),
    );
  }
}
