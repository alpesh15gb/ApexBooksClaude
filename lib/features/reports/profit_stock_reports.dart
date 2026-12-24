import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/gst_reports.dart';
import '../../data/report_figures.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/period.dart';
import '../nav.dart';
import 'business_reports.dart';
import 'report_kit.dart';

// Profit on each bill and each item, and stock on a past date.

String _margin(ProfitRow r) => r.margin == null ? '' : '${r.margin!.toStringAsFixed(1)}%';

/// Sales, cost and profit of [rows] added up.
({double sales, double cost, double profit}) _sum(Iterable<ProfitRow> rows) {
  final sales = round2(rows.map((r) => r.sales).sum), cost = round2(rows.map((r) => r.cost).sum);
  return (sales: sales, cost: cost, profit: round2(sales - cost));
}

Set<int> _soldWithoutCostIn(ReportData d, Period p) => buildProfitLoss(d.books.txns, d.lines, d.books.allItems,
        registered: d.business.isGstRegistered, from: p.from, to: p.to)
    .noCostItems;

/// The figures at the top, and the warning when some costs aren't known.
List<Widget> _head(ReportData d, Period p, Iterable<ProfitRow> rows) {
  final t = _sum(rows);
  final missing = _soldWithoutCostIn(d, p).length;
  return [
    if (missing > 0) NoCostWarning(soldWithoutCost(missing), ids: (d) => _soldWithoutCostIn(d, p)),
    StatStrip([
      ('Sales', t.sales, AppColors.brand),
      ('Cost of items', t.cost, AppColors.warning),
      ('Profit', t.profit, t.profit < 0 ? AppColors.negative : AppColors.positive),
    ]),
  ];
}

/// One table for both reports: name, sales, cost, profit and margin; phones
/// show the first, the sales and the profit.
ReportTable _table(BuildContext context, String first, List<(String, ProfitRow)> rows, void Function(int) onTap) {
  final narrow = isPhone(context);
  final t = _sum(rows.map((r) => r.$2));
  return ReportTable(
    columns: [
      ReportCol(first, flex: 5),
      const ReportCol('Sales', flex: 3, numeric: true),
      if (!narrow) const ReportCol('Cost', flex: 3, numeric: true),
      const ReportCol('Profit', flex: 3, numeric: true),
      if (!narrow) const ReportCol('Margin', flex: 2, numeric: true),
    ],
    rows: [
      for (final (name, r) in rows)
        [
          '$name${r.costMissing ? '${name.contains('\n') ? ' · ' : '\n'}Cost not known' : ''}',
          inrPlain(r.sales),
          if (!narrow) inrPlain(r.cost),
          inrPlain(r.profit),
          if (!narrow) _margin(r),
        ],
    ],
    footer: [
      'Total',
      inrPlain(t.sales),
      if (!narrow) inrPlain(t.cost),
      inrPlain(t.profit),
      if (!narrow) '',
    ],
    onTap: onTap,
  );
}

List<Object?> _totalRow(int blanks, Iterable<ProfitRow> rows) {
  final t = _sum(rows);
  return ['Total', for (var i = 0; i < blanks; i++) '', n2(t.sales), n2(t.cost), n2(t.profit), ''];
}

List<Object?> _cells(ProfitRow r) =>
    [n2(r.sales), n2(r.cost), n2(r.profit), r.costMissing ? 'Cost not known' : _margin(r)];

/// What each sale left after the cost of its items.
class BillProfitReport extends StatelessWidget {
  const BillProfitReport({super.key});

  static List<(Txn, ProfitRow)> _rows(ReportData d, Period p) => billProfits(d.books.txns, d.lines, d.books.allItems,
      from: p.from, to: p.to, registered: d.business.isGstRegistered);

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'Profit by bill',
        csv: (d, p) => [
          ['Date', 'Type', 'Number', 'Party', 'Sales', 'Cost', 'Profit', 'Margin'],
          for (final (t, r) in _rows(d, p))
            [dateShort(t.date), typeOf(t).shortLabel, docNumber(t), t.partyName, ..._cells(r)],
          _totalRow(3, _rows(d, p).map((r) => r.$2)),
        ],
        builder: (context, d, p) {
          final rows = _rows(d, p);
          if (rows.isEmpty) return const _NoSales();
          return ReportList(
            top: _head(d, p, rows.map((r) => r.$2)),
            table: _table(context, 'Bill', [
              for (final (t, r) in rows)
                (
                  '${t.partyName.isEmpty ? 'Cash sale' : t.partyName}\n${[
                    if (t.type == TxnType.saleReturn.name) 'Credit note',
                    docNumber(t),
                    dateFmt(t.date),
                  ].join(' · ')}',
                  r,
                ),
            ], (i) => openTxn(context, rows[i].$1)),
            after: const [
              ReportNote('Profit here is sales less what the items cost when you sold them. '
                  'Rent, salary and other expenses are taken off in Profit & Loss.'),
            ],
          );
        },
      );
}

/// What each item left over the period.
class ItemProfitReport extends StatelessWidget {
  const ItemProfitReport({super.key});

  static const _typedIn = 'Typed in, not in your items';

  static List<(Item?, ProfitRow)> _rows(ReportData d, Period p) => [
        for (final e in itemProfits(d.books.txns, d.lines, d.books.allItems,
                from: p.from, to: p.to, registered: d.business.isGstRegistered)
            .entries)
          (d.books.itemById[e.key], e.value),
      ].sorted((a, b) => b.$2.profit.compareTo(a.$2.profit));

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'Profit by item',
        csv: (d, p) => [
          ['Item', 'Unit', 'Quantity', 'Sales', 'Cost', 'Profit', 'Margin'],
          for (final (i, r) in _rows(d, p))
            [i?.name ?? _typedIn, i?.unit ?? '', i == null ? '' : qtyPlain(r.qty), ..._cells(r)],
          _totalRow(2, _rows(d, p).map((r) => r.$2)),
        ],
        builder: (context, d, p) {
          final rows = _rows(d, p);
          if (rows.isEmpty) return const _NoSales();
          return ReportList(
            top: _head(d, p, rows.map((r) => r.$2)),
            table: _table(context, 'Item', [
              for (final (i, r) in rows) (i == null ? _typedIn : '${i.name}\n${qtyFmt(r.qty)} ${i.unit}', r),
            ], (k) {
              if (rows[k].$1 case final item?) openItem(context, item.id);
            }),
            after: const [
              ReportNote('Extra charges on bills are not part of any item, so they are left out here. '
                  'Services and typed-in lines have no cost.'),
            ],
          );
        },
      );
}

class _NoSales extends StatelessWidget {
  const _NoSales();

  @override
  Widget build(BuildContext context) => const EmptyIllustration(
        icon: Icons.insights_rounded,
        title: 'No sales in this period',
        message: 'Pick another period above.',
      );
}

/// Quantity and value of stock at the end of a day the user picks.
class StockOnDateReport extends StatefulWidget {
  const StockOnDateReport({super.key});

  @override
  State<StockOnDateReport> createState() => _StockOnDateReportState();
}

class _StockOnDateReportState extends State<StockOnDateReport> {
  // The last day of the month before, which is what is mostly asked for.
  late DateTime _date = DateTime(DateTime.now().year, DateTime.now().month, 0);

  (List<Item>, Map<int, double>) _stock(ReportData d) {
    final stock = stockOn(_date, d.books.stock, d.books.txns, d.lines, d.adjustments);
    final items = d.books.allItems
        .where((i) => i.itemType == 'product' && (i.isActive || (stock[i.id] ?? 0).abs() > 0.0001))
        .sortedBy((i) => i.name.toLowerCase());
    return (items, stock);
  }

  @override
  Widget build(BuildContext context) {
    double value(ReportData d, Iterable<Item> items, Map<int, double> stock) =>
        stockValueAtCost(items, stock, registered: d.business.isGstRegistered);
    return ReportPage(
      title: 'Stock on a date',
      usePeriod: false,
      asOn: _date,
      onAsOn: (v) => setState(() => _date = v),
      csv: (d, p) {
        final (items, stock) = _stock(d);
        return [
          ['Item', 'HSN', 'Unit', 'Stock qty', 'Stock value'],
          for (final i in items)
            [shownName(i.name, i.isActive), i.hsn, i.unit, qtyPlain(stock[i.id] ?? 0), n2(value(d, [i], stock))],
          ['Total', '', '', '', n2(value(d, items, stock))],
        ];
      },
      builder: (context, d, p) {
        final (items, stock) = _stock(d);
        if (items.isEmpty) {
          return const EmptyIllustration(
            icon: Icons.inventory_2_outlined,
            title: 'No products yet',
            message: 'Add products to track stock and value.',
          );
        }
        final total = value(d, items, stock);
        return ReportList(
          top: [
            StatStrip([
              ('Stock value (cost)', total, AppColors.brand),
              ('Items in stock', '${items.where((i) => (stock[i.id] ?? 0) > 0).length}', null),
            ]),
          ],
          table: ReportTable(
            columns: const [
              ReportCol('Item', flex: 5),
              ReportCol('Stock', flex: 3, numeric: true),
              ReportCol('Value', flex: 3, numeric: true),
            ],
            rows: [
              for (final i in items)
                [shownName(i.name, i.isActive), '${qtyFmt(stock[i.id] ?? 0)} ${i.unit}', inrPlain(value(d, [i], stock))],
            ],
            footer: ['Total', '', inrPlain(total)],
            onTap: (k) => openItem(context, items[k].id),
          ),
          after: const [
            ReportNote('Stock at the end of the day, valued at today\'s purchase price. '
                'Opening stock counts from the start of your books.'),
          ],
        );
      },
    );
  }
}
