import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/gst_reports.dart';
import '../../data/txn_type.dart';
import '../../widgets/common.dart';
import '../../widgets/period.dart';
import '../items/item_detail_screen.dart';
import '../nav.dart';
import '../parties/party_detail_screen.dart';
import 'report_kit.dart';

List<Txn> _docs(ReportData d, Period p, Set<TxnType> types) => d.books.txns
    .where((t) => isActive(t) && types.contains(typeOf(t)) && inRange(t.date, p.from, p.to))
    .sorted((a, b) => b.date.compareTo(a.date));

/// Sales or purchase register with payment status.
class RegisterReport extends StatelessWidget {
  const RegisterReport({super.key, required this.side});
  final TxnSide side;

  Set<TxnType> get _types => side == TxnSide.sale
      ? {TxnType.saleInvoice, TxnType.saleReturn}
      : {TxnType.purchaseBill, TxnType.purchaseReturn};

  @override
  Widget build(BuildContext context) {
    final isSale = side == TxnSide.sale;
    return ReportPage(
      title: isSale ? 'Sales report' : 'Purchase report',
      csv: (d, p) => [
        ['Date', 'Type', 'Number', 'Party', 'GSTIN', 'Taxable', 'CGST', 'SGST', 'IGST', 'Total', isSale ? 'Received' : 'Paid', 'Balance due'],
        for (final t in _docs(d, p, _types))
          [
            dateShort(t.date),
            typeOf(t).shortLabel,
            docNumber(t),
            t.partyName,
            t.partyGstin,
            n2(t.taxable),
            n2(t.cgst),
            n2(t.sgst),
            n2(t.igst),
            n2(t.total),
            n2(t.paid),
            n2(d.books.dueOf(t)),
          ],
      ],
      builder: (context, d, p) {
        final docs = _docs(d, p, _types);
        final main = isSale ? TxnType.saleInvoice : TxnType.purchaseBill;
        final gross = docs.where((t) => typeOf(t) == main).fold<double>(0, (a, t) => a + t.total);
        final returns = docs.where((t) => typeOf(t) != main).fold<double>(0, (a, t) => a + t.total);
        final due = docs.where((t) => typeOf(t) == main).fold<double>(0, (a, t) => a + d.books.dueOf(t));
        if (docs.isEmpty) {
          return EmptyState(icon: Icons.receipt_long_outlined, title: 'No ${isSale ? 'sales' : 'purchases'} in this period');
        }
        return ListView(
          children: [
            StatStrip([
              (isSale ? 'Sales' : 'Purchases', gross, null),
              ('Returns', returns, AppColors.warning),
              ('Unpaid', due, AppColors.negative),
            ]),
            const SizedBox(height: 8),
            for (final t in docs)
              ListTile(
                dense: true,
                onTap: () => openTxn(context, t),
                title: Text(t.partyName.isEmpty ? 'Cash' : t.partyName),
                subtitle: Text('${typeOf(t).shortLabel} ${docNumber(t)} · ${dateShort(t.date)}'),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(inr(t.total), style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (typeOf(t) == main) StatusPill.pay(payStatus(t, d.books.dueOf(t))),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Every transaction in the period with money in and out.
class DayBookReport extends StatelessWidget {
  const DayBookReport({super.key});

  static double _cash(Txn t) {
    final type = typeOf(t);
    if (type == TxnType.transfer || type.isDraftLike) return 0;
    return round2(type.cashSign * (type.hasItems ? t.paid : t.total));
  }

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'Day book',
        initialPeriod: PeriodPreset.today,
        csv: (d, p) => [
          ['Date', 'Type', 'Number', 'Party / category', 'Total', 'Money in', 'Money out'],
          for (final t in _docs(d, p, TxnType.values.toSet()))
            [
              dateShort(t.date),
              typeOf(t).label,
              docNumber(t),
              t.partyName.isNotEmpty ? t.partyName : t.category,
              n2(t.total),
              _cash(t) > 0 ? n2(_cash(t)) : '',
              _cash(t) < 0 ? n2(-_cash(t)) : '',
            ],
        ],
        builder: (context, d, p) {
          final docs = _docs(d, p, TxnType.values.toSet());
          if (docs.isEmpty) return const EmptyState(icon: Icons.menu_book_outlined, title: 'No transactions in this period');
          final moneyIn = docs.map(_cash).where((v) => v > 0).sum;
          final moneyOut = -docs.map(_cash).where((v) => v < 0).sum;
          return ListView(
            children: [
              StatStrip([
                ('Money in', moneyIn, AppColors.positive),
                ('Money out', moneyOut, AppColors.negative),
                ('Net', moneyIn - moneyOut, null),
              ]),
              for (final t in docs)
                ListTile(
                  dense: true,
                  onTap: () => openTxn(context, t),
                  title: Text('${typeOf(t).label} ${docNumber(t)}'),
                  subtitle: Text([dateShort(t.date), if (t.partyName.isNotEmpty) t.partyName, if (t.category.isNotEmpty) t.category]
                      .join(' · ')),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(inr(t.total), style: const TextStyle(fontWeight: FontWeight.w600)),
                      if (_cash(t) != 0)
                        Text('${_cash(t) > 0 ? 'In' : 'Out'} ${inr(_cash(t).abs())}',
                            style: TextStyle(
                                fontSize: 11, color: _cash(t) > 0 ? AppColors.positive : AppColors.negative)),
                    ],
                  ),
                ),
            ],
          );
        },
      );
}

/// Expenses (or other income) grouped by category.
class CategoryReport extends StatelessWidget {
  const CategoryReport({super.key, this.type = TxnType.expense});
  final TxnType type;

  Map<String, double> _group(List<Txn> docs) {
    final m = <String, double>{};
    for (final t in docs) {
      final k = t.category.isEmpty ? 'Uncategorised' : t.category;
      m[k] = round2((m[k] ?? 0) + t.total);
    }
    return Map.fromEntries(m.entries.sorted((a, b) => b.value.compareTo(a.value)));
  }

  @override
  Widget build(BuildContext context) {
    final title = type == TxnType.expense ? 'Expense report' : 'Other income report';
    return ReportPage(
      title: title,
      csv: (d, p) => [
        ['Date', 'Number', 'Category', 'Party', 'Mode', 'Amount', 'Notes'],
        for (final t in _docs(d, p, {type}))
          [dateShort(t.date), docNumber(t), t.category, t.partyName, t.paymentMode, n2(t.total), t.notes],
      ],
      builder: (context, d, p) {
        final docs = _docs(d, p, {type});
        if (docs.isEmpty) return EmptyState(icon: Icons.account_balance_wallet_outlined, title: 'Nothing recorded in this period');
        final groups = _group(docs);
        final total = groups.values.sum;
        return ListView(
          children: [
            StatStrip([('Total for ${docs.length} entries', total, null)]),
            const SectionTitle('By category'),
            for (final e in groups.entries)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [Expanded(child: Text(e.key)), Text(inr(e.value), style: const TextStyle(fontWeight: FontWeight.w600))]),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(value: total == 0 ? 0 : e.value / total, minHeight: 6, borderRadius: BorderRadius.circular(3)),
                  ],
                ),
              ),
            const SectionTitle('Entries'),
            for (final t in docs)
              ListTile(
                dense: true,
                onTap: () => openTxn(context, t),
                title: Text(t.category.isEmpty ? type.label : t.category),
                subtitle: Text([dateShort(t.date), if (t.partyName.isNotEmpty) t.partyName, if (t.notes.isNotEmpty) t.notes].join(' · ')),
                trailing: Text(inr(t.total), style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
          ],
        );
      },
    );
  }
}

/// Receivable and payable for every party.
class PartyBalancesReport extends StatelessWidget {
  const PartyBalancesReport({super.key});

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'All parties balance',
        usePeriod: false,
        csv: (d, p) => [
          ['Party', 'Type', 'Phone', 'GSTIN', 'Receivable', 'Payable'],
          for (final party in d.books.parties)
            [
              party.name,
              party.partyType,
              party.phone,
              party.gstin,
              (d.books.partyBalance[party.id] ?? 0) > 0 ? n2(d.books.partyBalance[party.id]!) : '',
              (d.books.partyBalance[party.id] ?? 0) < 0 ? n2(-d.books.partyBalance[party.id]!) : '',
            ],
        ],
        builder: (context, d, p) {
          final parties = d.books.parties.sorted((a, b) =>
              (d.books.partyBalance[b.id] ?? 0).abs().compareTo((d.books.partyBalance[a.id] ?? 0).abs()));
          if (parties.isEmpty) return const EmptyState(icon: Icons.people_outline, title: 'No parties yet');
          final receivable = parties.map((x) => d.books.partyBalance[x.id] ?? 0).where((v) => v > 0).sum;
          final payable = -parties.map((x) => d.books.partyBalance[x.id] ?? 0).where((v) => v < 0).sum;
          return ListView(
            children: [
              StatStrip([
                ('To collect', receivable, AppColors.positive),
                ('To pay', payable, AppColors.negative),
              ]),
              for (final party in parties)
                ListTile(
                  dense: true,
                  leading: InitialsAvatar(party.name, radius: 16),
                  title: Text(party.name),
                  subtitle: Text(party.phone.isEmpty ? party.partyType : '${party.partyType} · ${party.phone}'),
                  trailing: BalanceText(d.books.partyBalance[party.id] ?? 0, showLabel: true),
                  onTap: () => push(context, PartyDetailScreen(partyId: party.id)),
                ),
            ],
          );
        },
      );
}

/// Stock quantity and value per item.
class StockSummaryReport extends StatelessWidget {
  const StockSummaryReport({super.key, this.lowOnly = false});
  final bool lowOnly;

  List<Item> _items(ReportData d) => d.books.items
      .where((i) => i.itemType == 'product')
      .where((i) => !lowOnly || (i.lowStockAlert > 0 && (d.books.stock[i.id] ?? 0) <= i.lowStockAlert))
      .sorted((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  @override
  Widget build(BuildContext context) => ReportPage(
        title: lowOnly ? 'Low stock' : 'Stock summary',
        usePeriod: false,
        csv: (d, p) => [
          ['Item', 'HSN', 'Unit', 'Stock qty', 'Purchase price (ex-tax)', 'Stock value', 'Sale price', 'Low stock level'],
          for (final i in _items(d))
            [
              i.name,
              i.hsn,
              i.unit,
              qtyFmt(d.books.stock[i.id] ?? 0),
              n2(purchaseCostExTax(i)),
              n2((d.books.stock[i.id] ?? 0) * purchaseCostExTax(i)),
              n2(i.salePrice),
              qtyFmt(i.lowStockAlert),
            ],
        ],
        builder: (context, d, p) {
          final items = _items(d);
          if (items.isEmpty) {
            return EmptyState(icon: Icons.inventory_2_outlined, title: lowOnly ? 'No items are low on stock' : 'No products yet');
          }
          final value = items.map((i) => (d.books.stock[i.id] ?? 0) * purchaseCostExTax(i)).sum;
          return ListView(
            children: [
              StatStrip([('Stock value (at purchase price)', value, null)]),
              for (final i in items)
                ListTile(
                  dense: true,
                  onTap: () => push(context, ItemDetailScreen(itemId: i.id)),
                  title: Text(i.name),
                  subtitle: Text('Value ${inr((d.books.stock[i.id] ?? 0) * purchaseCostExTax(i))}'),
                  trailing: Text(
                    '${qtyFmt(d.books.stock[i.id] ?? 0)} ${i.unit}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: i.lowStockAlert > 0 && (d.books.stock[i.id] ?? 0) <= i.lowStockAlert ? AppColors.negative : null,
                    ),
                  ),
                ),
            ],
          );
        },
      );
}

/// Quantity and taxable value per item for sales or purchases.
class ItemWiseReport extends StatelessWidget {
  const ItemWiseReport({super.key, required this.side});
  final TxnSide side;

  List<(Item, ItemMovement)> _rows(ReportData d, Period p) {
    final m = itemWiseTotals(d.books.txns, d.lines, side: side, from: p.from, to: p.to);
    return [
      for (final e in m.entries)
        if (d.books.itemById[e.key] != null) (d.books.itemById[e.key]!, e.value),
    ].sorted((a, b) => b.$2.amount.compareTo(a.$2.amount));
  }

  @override
  Widget build(BuildContext context) {
    final isSale = side == TxnSide.sale;
    return ReportPage(
      title: isSale ? 'Item-wise sales' : 'Item-wise purchases',
      csv: (d, p) => [
        ['Item', 'HSN', 'Unit', 'Quantity', 'Taxable value'],
        for (final r in _rows(d, p)) [r.$1.name, r.$1.hsn, r.$1.unit, qtyFmt(r.$2.qty), n2(r.$2.amount)],
      ],
      builder: (context, d, p) {
        final rows = _rows(d, p);
        if (rows.isEmpty) return const EmptyState(icon: Icons.bar_chart, title: 'No item movement in this period');
        final total = rows.map((r) => r.$2.amount).sum;
        return ListView(
          children: [
            StatStrip([('Taxable value', total, null)]),
            ReportTable(
              columns: const [ReportCol('Item', flex: 5), ReportCol('Qty', flex: 2, numeric: true), ReportCol('Value', flex: 3, numeric: true)],
              rows: [for (final r in rows) [r.$1.name, '${qtyFmt(r.$2.qty)} ${r.$1.unit}', inrPlain(r.$2.amount)]],
              footer: ['Total', '', inrPlain(total)],
              onTap: (i) => push(context, ItemDetailScreen(itemId: rows[i].$1.id)),
            ),
          ],
        );
      },
    );
  }
}

/// Profit and loss statement.
class ProfitLossReport extends StatelessWidget {
  const ProfitLossReport({super.key});

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'Profit & Loss',
        initialPeriod: PeriodPreset.thisFy,
        csv: (d, p) {
          final pl = buildProfitLoss(d.books.txns, d.lines, d.books.allItems, from: p.from, to: p.to);
          return [
            ['Particulars', 'Amount'],
            ['Sales (taxable value)', n2(pl.sales)],
            ['Less: sale returns', n2(pl.saleReturns)],
            ['Add: other charges on invoices', n2(pl.otherCharges)],
            ['Net sales', n2(pl.netSales)],
            ['Cost of goods sold', n2(pl.costOfGoodsSold)],
            ['Gross profit', n2(pl.grossProfit)],
            for (final e in pl.expenses.entries) ['Expense: ${e.key}', n2(e.value)],
            for (final e in pl.otherIncome.entries) ['Other income: ${e.key}', n2(e.value)],
            ['Net profit', n2(pl.netProfit)],
            [],
            ['Purchases in period (for reference)', n2(pl.purchases)],
            ['Purchase returns in period', n2(pl.purchaseReturns)],
          ];
        },
        builder: (context, d, p) {
          final pl = buildProfitLoss(d.books.txns, d.lines, d.books.allItems, from: p.from, to: p.to);
          Widget row(String label, double v, {bool strong = false, bool minus = false, Color? color}) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                child: Row(
                  children: [
                    Expanded(child: Text(label, style: TextStyle(fontWeight: strong ? FontWeight.w700 : null))),
                    Text('${minus ? '- ' : ''}${inr(v)}',
                        style: TextStyle(fontWeight: strong ? FontWeight.w700 : FontWeight.w500, color: color)),
                  ],
                ),
              );
          final profit = pl.netProfit;
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              StatStrip([
                ('Net sales', pl.netSales, null),
                ('Gross profit', pl.grossProfit, null),
                (profit >= 0 ? 'Net profit' : 'Net loss', profit.abs(), profit >= 0 ? AppColors.positive : AppColors.negative),
              ]),
              const SectionTitle('Income'),
              row('Sales (taxable value)', pl.sales),
              if (pl.saleReturns != 0) row('Sale returns', pl.saleReturns, minus: true),
              if (pl.otherCharges != 0) row('Other charges on invoices', pl.otherCharges),
              row('Net sales', pl.netSales, strong: true),
              const SectionTitle('Cost of goods sold'),
              row('Items sold at purchase price', pl.costOfGoodsSold, minus: true),
              row('Gross profit', pl.grossProfit, strong: true),
              if (pl.expenses.isNotEmpty) ...[
                const SectionTitle('Expenses'),
                for (final e in pl.expenses.entries) row(e.key, e.value, minus: true),
                row('Total expenses', pl.totalExpenses, strong: true),
              ],
              if (pl.otherIncome.isNotEmpty) ...[
                const SectionTitle('Other income'),
                for (final e in pl.otherIncome.entries) row(e.key, e.value),
              ],
              const Divider(height: 24),
              row(profit >= 0 ? 'Net profit' : 'Net loss', profit.abs(),
                  strong: true, color: profit >= 0 ? AppColors.positive : AppColors.negative),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Amounts exclude GST. Cost of goods sold uses each item\'s current purchase price. '
                  'Purchases in this period: ${inr(pl.purchases)}.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          );
        },
      );
}
