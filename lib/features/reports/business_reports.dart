import 'package:collection/collection.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/gst_reports.dart';
import '../../data/insights.dart';
import '../../data/report_figures.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/period.dart';
import '../nav.dart';
import 'report_kit.dart';

// Business reports: registers, day book, expenses, parties, stock, items,
// profit and loss, cash flow and receivable ageing. Each page shows a chart
// header where it helps, headline figures, then a table with a pinned header.

List<Txn> _docs(ReportData d, Period p, Set<TxnType> types) => d.books.txns
    .where((t) => isActive(t) && types.contains(typeOf(t)) && inRange(t.date, p.from, p.to))
    .sorted((a, b) => b.date.compareTo(a.date));

bool _narrow(BuildContext context) => MediaQuery.sizeOf(context).width < 640;

final _day = DateFormat('d MMM');
final _mon = DateFormat('MMM yy');

/// How many of [values] to draw: those still to come (from index [ahead]) are
/// left out unless something is dated in them.
int _drawn(List<double> values, int ahead) {
  var n = values.length;
  while (n > 1 && n > ahead && values[n - 1] == 0) {
    n--;
  }
  return n;
}

/// Groups values by day (periods up to 45 days) or month, oldest first. Days
/// and months still to come are left out unless something is dated in them.
List<ChartPoint> trendPoints(Iterable<Txn> docs, Period p, double Function(Txn) value) {
  final from = dateOnly(p.from), to = dateOnly(p.to);
  final days = to.difference(from).inDays + 1;
  if (days <= 45) {
    final v = List<double>.filled(days, 0);
    for (final t in docs) {
      final i = dateOnly(t.date).difference(from).inDays;
      if (i >= 0 && i < days) v[i] += value(t);
    }
    final n = _drawn(v, dateOnly(DateTime.now()).difference(from).inDays + 1);
    return [for (var i = 0; i < n; i++) ChartPoint(_day.format(from.add(Duration(days: i))), round2(v[i]))];
  }
  final months = <DateTime>[];
  for (var m = DateTime(from.year, from.month); !m.isAfter(to); m = DateTime(m.year, m.month + 1)) {
    months.add(m);
  }
  final v = List<double>.filled(months.length, 0);
  for (final t in docs) {
    final i = (t.date.year - from.year) * 12 + t.date.month - from.month;
    if (i >= 0 && i < v.length) v[i] += value(t);
  }
  final last = _drawn(v, _monthsUntilNow(from));
  return [for (var i = 0; i < last; i++) ChartPoint(_mon.format(months[i]), round2(v[i]))];
}

/// Months from the one holding [from] to the current one, both counted.
int _monthsUntilNow(DateTime from) {
  final now = DateTime.now();
  return (now.year - from.year) * 12 + now.month - from.month + 1;
}

String _partyOr(Txn t, [String fallback = 'Cash']) => t.partyName.isEmpty ? fallback : t.partyName;

String _status(PayStatus s) => switch (s) {
      PayStatus.paid => 'Paid',
      PayStatus.partial => 'Partly paid',
      PayStatus.unpaid => 'Unpaid',
      PayStatus.overdue => 'Overdue',
    };

// ---------------------------------------------------------------------------
// Sales and purchase registers

enum RegisterFilter { all, unpaid, overdue, paid }

/// Sales or purchase register with payment status.
class RegisterReport extends StatefulWidget {
  const RegisterReport({super.key, required this.side});
  final TxnSide side;

  @override
  State<RegisterReport> createState() => _RegisterReportState();
}

class _RegisterReportState extends State<RegisterReport> {
  RegisterFilter _filter = RegisterFilter.all;

  Set<TxnType> get _types => widget.side == TxnSide.sale
      ? {TxnType.saleInvoice, TxnType.saleReturn}
      : {TxnType.purchaseBill, TxnType.purchaseReturn};

  @override
  Widget build(BuildContext context) {
    final isSale = widget.side == TxnSide.sale;
    return ReportPage(
      title: isSale ? 'Sales report' : 'Purchase report',
      csv: (d, p) => registerRows(
          d, _docs(d, p, _types).where((t) => _passes(d, t, _filter)).toList(), widget.side),
      builder: (context, d, p) => _RegisterBody(
        d: d,
        p: p,
        side: widget.side,
        types: _types,
        filter: _filter,
        onFilter: (f) => setState(() => _filter = f),
      ),
    );
  }
}

/// Credit and debit notes take away from the sales or purchases listed.
double _noteSign(Txn t) => t.type == TxnType.saleReturn.name || t.type == TxnType.purchaseReturn.name ? -1 : 1;

/// The register as it is exported: notes below zero, and a total that adds up.
List<List<Object?>> registerRows(ReportData d, List<Txn> docs, TxnSide side) {
  final isSale = side == TxnSide.sale;
  List<double> amounts(Txn t) => [
        for (final v in [t.taxable, t.cgst, t.sgst, t.igst, t.additionalCharges, t.roundOff, t.total, t.paid])
          _noteSign(t) * v,
        d.books.dueOf(t),
      ];
  final all = docs.map(amounts).toList();
  return [
    ['Date', 'Type', 'Number', if (!isSale) 'Supplier bill no.', 'Party', 'GSTIN', 'Taxable', 'CGST', 'SGST', 'IGST',
      'Extra charges', 'Round-off', 'Total', isSale ? 'Received' : 'Paid', 'Balance due'],
    for (final (i, t) in docs.indexed)
      [
        dateShort(t.date),
        typeOf(t).shortLabel,
        docNumber(t),
        if (!isSale) t.refNo,
        t.partyName,
        t.partyGstin,
        for (final v in all[i]) n2(v),
      ],
    if (docs.isNotEmpty)
      ['Total', '', '', if (!isSale) '', '', '', for (var c = 0; c < all.first.length; c++) n2(all.map((r) => r[c]).sum)],
  ];
}

bool _passes(ReportData d, Txn t, RegisterFilter f) {
  final s = _noteSign(t) < 0 ? null : payStatus(t, d.books.dueOf(t));
  return switch (f) {
    RegisterFilter.all => true,
    RegisterFilter.paid => s == PayStatus.paid,
    RegisterFilter.overdue => s == PayStatus.overdue,
    RegisterFilter.unpaid => s != null && s != PayStatus.paid,
  };
}

class _RegisterBody extends StatelessWidget {
  const _RegisterBody(
      {required this.d, required this.p, required this.side, required this.types, required this.filter, required this.onFilter});
  final ReportData d;
  final Period p;
  final TxnSide side;
  final Set<TxnType> types;
  final RegisterFilter filter;
  final ValueChanged<RegisterFilter> onFilter;

  @override
  Widget build(BuildContext context) {
    final isSale = side == TxnSide.sale;
    final main = isSale ? TxnType.saleInvoice : TxnType.purchaseBill;
    final all = _docs(d, p, types);
    if (all.isEmpty) {
      return EmptyIllustration(
        icon: Icons.receipt_long_outlined,
        title: 'No ${isSale ? 'sales' : 'purchases'} in this period',
        message: 'Pick another period above, or create a ${isSale ? 'sale invoice' : 'purchase bill'}.',
        action: FilledButton.icon(
          onPressed: () => openNewTxn(context, main),
          icon: const Icon(Icons.add_rounded),
          label: Text(isSale ? 'New sale' : 'New purchase'),
        ),
      );
    }
    PayStatus? st(Txn t) => typeOf(t) == main ? payStatus(t, d.books.dueOf(t)) : null;
    final docs = all.where((t) => _passes(d, t, filter)).toList();
    final gross = all.where((t) => typeOf(t) == main).map((t) => t.total).sum;
    final returns = all.where((t) => typeOf(t) != main).map((t) => t.total).sum;
    final due = all.where((t) => typeOf(t) == main).map(d.books.dueOf).sum;
    final narrow = _narrow(context);
    final color = isSale ? AppColors.positive : AppColors.brand;

    return ReportList(
      top: [
        StatStrip([
          (isSale ? 'Sales' : 'Purchases', gross, color),
          (isSale ? 'Credit notes' : 'Debit notes', returns, AppColors.warning),
          ('Net', gross - returns, null),
          (isSale ? 'Still to collect' : 'Still to pay', due, AppColors.negative),
        ]),
        ReportSection(
          title: isSale ? 'Sales trend' : 'Purchase trend',
          subtitle: 'Net of ${isSale ? 'credit' : 'debit'} notes, with tax',
          child: AreaChart(
            points: trendPoints(all, p, (t) => typeOf(t) == main ? t.total : -t.total),
            color: color,
            height: 180,
          ),
        ),
        FilterChipBar<RegisterFilter>(
          options: [
            for (final f in RegisterFilter.values)
              FilterOption(f, switch (f) {
                RegisterFilter.all => 'All',
                RegisterFilter.unpaid => 'Unpaid',
                RegisterFilter.overdue => 'Overdue',
                RegisterFilter.paid => 'Paid',
              }, count: all.where((t) => _passes(d, t, f)).length),
          ],
          selected: filter,
          onSelected: onFilter,
        ),
      ],
      table: ReportTable(
        columns: narrow
            ? const [ReportCol('Party / number', flex: 5), ReportCol('Amount', flex: 3, numeric: true), ReportCol('Status', flex: 2, numeric: true)]
            : const [
                ReportCol('Date', flex: 2),
                ReportCol('Party / number', flex: 5),
                ReportCol('Taxable', flex: 3, numeric: true),
                ReportCol('Total', flex: 3, numeric: true),
                ReportCol('Due', flex: 3, numeric: true),
                ReportCol('Status', flex: 2, numeric: true),
              ],
        rows: [
          for (final t in docs)
            narrow
                ? [
                    '${_partyOr(t)}\n${typeOf(t).shortLabel} ${docNumber(t)} · ${dateFmt(t.date)}',
                    inrPlain(t.total),
                    st(t) == null ? 'Note' : _status(st(t)!),
                  ]
                : [
                    dateShort(t.date),
                    '${_partyOr(t)}\n${typeOf(t).shortLabel} ${docNumber(t)}',
                    inrPlain(t.taxable),
                    inrPlain(t.total),
                    st(t) == null ? '' : inrPlain(d.books.dueOf(t)),
                    st(t) == null ? 'Note' : _status(st(t)!),
                  ],
        ],
        footer: narrow
            ? ['${docs.length} documents', inrPlain(docs.map((t) => typeOf(t) == main ? t.total : -t.total).sum), '']
            : [
                'Total',
                '${docs.length} documents',
                inrPlain(docs.map((t) => typeOf(t) == main ? t.taxable : -t.taxable).sum),
                inrPlain(docs.map((t) => typeOf(t) == main ? t.total : -t.total).sum),
                inrPlain(docs.where((t) => typeOf(t) == main).map(d.books.dueOf).sum),
                '',
              ],
        onTap: (i) => openTxn(context, docs[i]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Day book

/// Every transaction in the period with money in and out.
class DayBookReport extends StatelessWidget {
  const DayBookReport({super.key});

  static double _cash(Txn t) => cashEffect(t);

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
          ..._cashTotals(d, p),
        ],
        builder: (context, d, p) {
          final docs = _docs(d, p, TxnType.values.toSet());
          if (docs.isEmpty) {
            return ReportList(top: [
              _CashBalances(d: d, p: p),
              const EmptyIllustration(
                icon: Icons.menu_book_outlined,
                title: 'No entries in this period',
                message: 'Pick another period to see every sale, payment and expense.',
              ),
            ]);
          }
          final moneyIn = docs.map(_cash).where((v) => v > 0).sum;
          final moneyOut = -docs.map(_cash).where((v) => v < 0).sum;
          final narrow = _narrow(context);
          String who(Txn t) => t.partyName.isNotEmpty ? t.partyName : (t.category.isNotEmpty ? t.category : typeOf(t).label);
          return ReportList(
            top: [
              StatStrip([
                ('Money in', moneyIn, AppColors.positive),
                ('Money out', moneyOut, AppColors.negative),
              ]),
              _CashBalances(d: d, p: p),
            ],
            table: ReportTable(
              columns: narrow
                  ? const [ReportCol('Entry', flex: 5), ReportCol('In', flex: 3, numeric: true), ReportCol('Out', flex: 3, numeric: true)]
                  : const [
                      ReportCol('Date', flex: 2),
                      ReportCol('Entry', flex: 5),
                      ReportCol('Total', flex: 3, numeric: true),
                      ReportCol('Money in', flex: 3, numeric: true),
                      ReportCol('Money out', flex: 3, numeric: true),
                    ],
              rows: [
                for (final t in docs)
                  narrow
                      ? [
                          [
                            '${who(t)}\n${typeOf(t).shortLabel} ${docNumber(t)}',
                            dateFmt(t.date),
                            // A sale on credit moves no money, so its amount would be nowhere.
                            if ((_cash(t).abs() - t.total).abs() > 0.009) 'Total ${inr(t.total)}',
                          ].join(' · '),
                          _cash(t) > 0 ? inrPlain(_cash(t)) : '',
                          _cash(t) < 0 ? inrPlain(-_cash(t)) : '',
                        ]
                      : [
                          dateShort(t.date),
                          '${who(t)}\n${typeOf(t).shortLabel} ${docNumber(t)}',
                          inrPlain(t.total),
                          _cash(t) > 0 ? inrPlain(_cash(t)) : '',
                          _cash(t) < 0 ? inrPlain(-_cash(t)) : '',
                        ],
              ],
              footer: narrow
                  ? ['Total', inrPlain(moneyIn), inrPlain(moneyOut)]
                  : ['Total', '${docs.length} entries', '', inrPlain(moneyIn), inrPlain(moneyOut)],
              onTap: (i) => openTxn(context, docs[i]),
            ),
          );
        },
      );
}

/// The last rows of a day book or cash flow export: cash and bank at both
/// ends, and the money that moved.
List<List<Object?>> _cashTotals(ReportData d, Period p) {
  final c = cashBetween(d.books.allAccounts, d.books.txns, from: p.from, to: p.to);
  final moves = d.books.txns.where((t) => inRange(t.date, p.from, p.to)).map(cashEffect);
  List<Object?> row(String label, double a, [double? b]) => [label, '', '', '', '', n2(a), b == null ? '' : n2(b)];
  return [
    row('Cash and bank at the start', c.opening),
    row('Cash and bank at the end', c.closing),
    row('Total', moves.where((v) => v > 0).sum, -moves.where((v) => v < 0).sum),
  ];
}

/// Cash and bank at the start and the end of a period, and with [byAccount]
/// where the money is. Removed accounts that still hold money count too.
class _CashBalances extends StatelessWidget {
  const _CashBalances({required this.d, required this.p, this.byAccount = false});
  final ReportData d;
  final Period p;
  final bool byAccount;

  @override
  Widget build(BuildContext context) {
    final c = cashBetween(d.books.allAccounts, d.books.txns, from: p.from, to: p.to);
    final first = DateTime(1900);
    final until = !byAccount
        ? const <Txn>[]
        : d.books.txns.where((t) => inRange(t.date, first, p.to)).toList();
    final at = byAccount ? accountBalances(d.books.allAccounts, until) : const <int, double>{};
    final loose = byAccount ? round2(c.closing - at.values.sum) : 0.0;
    return ReportSection(
      key: const Key('cash-balances'),
      title: 'Cash and bank',
      child: Column(children: [
        StatementRow('At the start', c.opening),
        StatementRow('At the end', c.closing, strong: true),
        for (final a in d.books.allAccounts)
          if (byAccount && (a.isActive || at[a.id]!.abs() > 0.009))
            StatementRow(shownName(a.name, a.isActive), at[a.id]!, indent: true),
        if (loose.abs() > 0.009) StatementRow('Entries without an account', loose, indent: true),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Expenses and other income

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
    final isExpense = type == TxnType.expense;
    final title = isExpense ? 'Expense report' : 'Other income report';
    return ReportPage(
      title: title,
      csv: (d, p) => [
        ['Date', 'Number', 'Category', 'Party', 'Mode', 'Amount', 'Notes'],
        for (final t in _docs(d, p, {type}))
          [dateShort(t.date), docNumber(t), t.category, t.partyName, t.paymentMode, n2(t.total), t.notes],
        ['Total', '', '', '', '', n2(_docs(d, p, {type}).map((t) => t.total).sum), ''],
      ],
      builder: (context, d, p) {
        final docs = _docs(d, p, {type});
        if (docs.isEmpty) {
          return EmptyIllustration(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Nothing recorded in this period',
            message: isExpense ? 'Record rent, salary, bills and other spending to see where money goes.' : null,
            action: FilledButton.icon(
              onPressed: () => openNewTxn(context, type),
              icon: const Icon(Icons.add_rounded),
              label: Text(isExpense ? 'Add expense' : 'Add income'),
            ),
          );
        }
        final groups = _group(docs);
        final total = groups.values.sum;
        final entries = groups.entries.toList();
        final slices = [
          for (var i = 0; i < entries.length && i < 6; i++)
            ChartSlice(entries[i].key, entries[i].value, AppColors.series[i % AppColors.series.length]),
          if (entries.length > 6) ChartSlice('Others', entries.skip(6).map((e) => e.value).sum, AppColors.muted),
        ];
        final narrow = _narrow(context);
        final donut = DonutChart(
          slices: slices,
          size: 170,
          thickness: 20,
          center: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Total', style: context.tt.labelSmall),
            Text(inrShort(total), style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          ]),
        );
        final legend = Column(children: [
          for (final s in slices)
            ChartLegend(color: s.color, label: '${s.label}  ·  ${(s.value / total * 100).round()}%', value: inr(s.value)),
        ]);
        return ReportList(
          top: [
            StatStrip([
              ('Total', total, isExpense ? AppColors.negative : AppColors.positive),
              ('Entries', '${docs.length}', null),
              ('Largest category', entries.first.value, null),
            ]),
            ReportSection(
              title: 'By category',
              subtitle: 'Largest is ${entries.first.key}',
              child: narrow
                  ? Column(children: [donut, const SizedBox(height: Space.lg), legend])
                  : Row(children: [donut, const SizedBox(width: Space.xxl), Expanded(child: legend)]),
            ),
            ReportSection(
              title: 'Trend',
              child: BarChart(
                points: trendPoints(docs, p, (t) => t.total),
                color: isExpense ? AppColors.negative : AppColors.positive,
                height: 160,
              ),
            ),
          ],
          table: ReportTable(
            columns: const [
              ReportCol('Category / date', flex: 5),
              ReportCol('Paid via', flex: 3),
              ReportCol('Amount', flex: 3, numeric: true),
            ],
            rows: [
              for (final t in docs)
                [
                  '${t.category.isEmpty ? type.label : t.category}\n${[dateFmt(t.date), if (t.partyName.isNotEmpty) t.partyName, if (t.notes.isNotEmpty) t.notes].join(' · ')}',
                  t.paymentMode,
                  inrPlain(t.total),
                ],
            ],
            footer: ['Total', '', inrPlain(total)],
            onTap: (i) => openTxn(context, docs[i]),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Parties

enum _BalanceFilter { all, collect, pay }

/// Receivable and payable for every party.
class PartyBalancesReport extends StatefulWidget {
  const PartyBalancesReport({super.key});

  @override
  State<PartyBalancesReport> createState() => _PartyBalancesReportState();
}

class _PartyBalancesReportState extends State<PartyBalancesReport> {
  _BalanceFilter _filter = _BalanceFilter.all;

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'All parties balance',
        usePeriod: false,
        csv: (d, p) => partyBalanceRows(d, [for (final x in _balanceParties(d)) if (_balancePasses(d, x, _filter)) x]),
        builder: (context, d, p) =>
            _PartyBalancesBody(d: d, filter: _filter, onFilter: (f) => setState(() => _filter = f)),
      );
}

double _partyBalance(ReportData d, Party x) => d.books.partyBalance[x.id] ?? 0;

/// Every party in use, and removed ones that still owe or are owed.
List<Party> _balanceParties(ReportData d) => d.books.allParties
    .where((x) => x.isActive || _partyBalance(d, x).abs() > 0.009)
    .sorted((a, b) => _partyBalance(d, b).abs().compareTo(_partyBalance(d, a).abs()));

bool _balancePasses(ReportData d, Party x, _BalanceFilter f) => switch (f) {
      _BalanceFilter.all => true,
      _BalanceFilter.collect => _partyBalance(d, x) > 0.009,
      _BalanceFilter.pay => _partyBalance(d, x) < -0.009,
    };

List<List<Object?>> partyBalanceRows(ReportData d, [List<Party>? shown]) {
  final parties = shown ?? _balanceParties(d);
  final balances = parties.map((x) => _partyBalance(d, x));
  return [
    ['Party', 'Type', 'Phone', 'GSTIN', 'Receivable', 'Payable'],
    for (final x in parties)
      [
        shownName(x.name, x.isActive),
        x.partyType,
        x.phone,
        x.gstin,
        _partyBalance(d, x) > 0 ? n2(_partyBalance(d, x)) : '',
        _partyBalance(d, x) < 0 ? n2(-_partyBalance(d, x)) : '',
      ],
    ['Total', '', '', '', n2(balances.where((v) => v > 0).sum), n2(-balances.where((v) => v < 0).sum)],
  ];
}

class _PartyBalancesBody extends StatelessWidget {
  const _PartyBalancesBody({required this.d, required this.filter, required this.onFilter});
  final ReportData d;
  final _BalanceFilter filter;
  final ValueChanged<_BalanceFilter> onFilter;

  @override
  Widget build(BuildContext context) {
    double bal(Party x) => _partyBalance(d, x);
    final all = _balanceParties(d);
    if (all.isEmpty) {
      return EmptyIllustration(
        icon: Icons.people_outline,
        title: 'No parties yet',
        message: 'Add customers and suppliers to track who owes what.',
        action: FilledButton.icon(
          onPressed: () => openNewParty(context),
          icon: const Icon(Icons.person_add_alt_1_rounded),
          label: const Text('Add party'),
        ),
      );
    }
    final receivable = all.map(bal).where((v) => v > 0).sum;
    final payable = -all.map(bal).where((v) => v < 0).sum;
    final parties = all.where((x) => _balancePasses(d, x, filter)).toList();
    final sum = receivable + payable;
    return ReportList(
      top: [
        StatStrip([
          ('To collect', receivable, AppColors.positive),
          ('To pay', payable, AppColors.negative),
          ('Net position', receivable - payable, null),
        ]),
        if (sum > 0)
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Collect vs pay', style: context.tt.titleSmall),
              const SizedBox(height: Space.md),
              ClipRRect(
                borderRadius: BorderRadius.circular(Radii.pill),
                child: SizedBox(
                  height: 12,
                  child: Row(children: [
                    if (receivable > 0)
                      Expanded(flex: (receivable / sum * 1000).round().clamp(1, 1000), child: Container(color: AppColors.positive)),
                    if (payable > 0)
                      Expanded(flex: (payable / sum * 1000).round().clamp(1, 1000), child: Container(color: AppColors.negative)),
                  ]),
                ),
              ),
              const SizedBox(height: Space.sm),
              Row(children: [
                Expanded(child: ChartLegend(color: AppColors.positive, label: 'To collect', value: inrShort(receivable))),
                const SizedBox(width: Space.lg),
                Expanded(child: ChartLegend(color: AppColors.negative, label: 'To pay', value: inrShort(payable))),
              ]),
            ]),
          ),
        FilterChipBar<_BalanceFilter>(
          options: [
            FilterOption(_BalanceFilter.all, 'All', count: all.length),
            FilterOption(_BalanceFilter.collect, 'To collect', count: all.where((x) => bal(x) > 0.009).length),
            FilterOption(_BalanceFilter.pay, 'To pay', count: all.where((x) => bal(x) < -0.009).length),
          ],
          selected: filter,
          onSelected: onFilter,
        ),
      ],
      table: ReportTable(
        columns: const [ReportCol('Party', flex: 5), ReportCol('Balance', flex: 3, numeric: true), ReportCol('', flex: 2, numeric: true)],
        rows: [
          for (final x in parties)
            [
              '${shownName(x.name, x.isActive)}\n${[x.partyType, if (x.phone.isNotEmpty) x.phone].join(' · ')}',
              inrPlain(bal(x).abs()),
              bal(x) > 0.009 ? 'Collect' : bal(x) < -0.009 ? 'Pay' : 'Settled',
            ],
        ],
        onTap: (i) => openParty(context, parties[i].id),
      ),
    );
  }
}

/// What customers owe, or what is owed to suppliers, by how old it is. The
/// total is the "To collect" or "To pay" shown on the home screen.
class AgeingReport extends StatelessWidget {
  const AgeingReport({super.key, this.side = TxnSide.sale});
  final TxnSide side;

  List<AgeingRow> _rows(ReportData d) =>
      partyAgeing(d.books.allParties, d.books.txns, d.books.dues, d.books.partyBalance, side: side);

  @override
  Widget build(BuildContext context) {
    final isSale = side == TxnSide.sale;
    final today = DateTime.now();
    return ReportPage(
      title: isSale ? 'Receivable ageing' : 'Supplier dues ageing',
      usePeriod: false,
      csv: (d, p) {
        final rows = _rows(d);
        return [
          ['Party', 'Number', if (!isSale) 'Supplier bill no.', 'Date', 'Due date', 'Age (days)', 'Balance due'],
          for (final r in rows)
            [
              shownName(r.party.name, r.party.isActive),
              r.label,
              if (!isSale) r.txn?.refNo ?? '',
              dateShort(r.date),
              r.txn?.dueDate == null ? '' : dateShort(r.txn!.dueDate!),
              r.age(today),
              n2(r.amount),
            ],
          ['Total', '', if (!isSale) '', '', '', '', n2(rows.map((r) => r.amount).sum)],
        ];
      },
      builder: (context, d, p) {
        final rows = _rows(d);
        if (rows.isEmpty) {
          return EmptyIllustration(
            icon: Icons.verified_rounded,
            color: AppColors.positive,
            title: isSale ? 'Every invoice is paid' : 'Every bill is paid',
            message: isSale ? 'Nothing is waiting to be collected.' : 'You owe your suppliers nothing.',
          );
        }
        final buckets = ageingBuckets(rows, now: today);
        final total = round2(rows.map((r) => r.amount).sum);
        const colors = [AppColors.positive, AppColors.sky, AppColors.warning, AppColors.negative];
        return ReportList(
          top: [
            StatStrip([
              (isSale ? 'To collect' : 'To pay', total, isSale ? AppColors.positive : AppColors.negative),
              ('Over 60 days', buckets[2].amount + buckets[3].amount, AppColors.negative),
            ]),
            ReportSection(
              title: isSale ? 'How old are your dues?' : 'How old is what you owe?',
              subtitle: 'Days since the ${isSale ? 'invoice' : 'bill'} date',
              child: Column(children: [
                for (var i = 0; i < buckets.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      SizedBox(width: 96, child: Text(buckets[i].label, style: context.tt.bodySmall)),
                      Expanded(child: ProgressBar(value: total <= 0 ? 0 : buckets[i].amount / total, color: colors[i], height: 10)),
                      SizedBox(
                        width: 120,
                        child: Text('${inrRound(buckets[i].amount)} · ${buckets[i].count}',
                            textAlign: TextAlign.right, style: context.tt.labelMedium?.copyWith(fontFeatures: tabular)),
                      ),
                    ]),
                  ),
              ]),
            ),
          ],
          table: ReportTable(
            columns: [
              ReportCol(isSale ? 'Party / invoice' : 'Supplier / bill', flex: 5),
              const ReportCol('Age', flex: 2, numeric: true),
              const ReportCol('Due', flex: 3, numeric: true),
            ],
            rows: [
              for (final r in rows)
                [
                  '${shownName(r.party.name, r.party.isActive)}\n${r.label} · ${dateFmt(r.date)}',
                  r.amount < 0 ? '' : '${r.age(today)}d',
                  inrPlain(r.amount),
                ],
            ],
            footer: ['Total', '', inrPlain(total)],
            onTap: (i) => switch (rows[i].txn) {
              final t? => openTxn(context, t),
              null => openParty(context, rows[i].party.id),
            },
          ),
          after: [
            ReportNote('A payment counts on the ${isSale ? 'invoice' : 'bill'} you put it on. Opening balances are included, and '
                '${isSale ? 'advances' : 'advances you paid'} are taken off, so the total matches the party balances.'),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Stock and items

/// Stock quantity and value per item.
class StockSummaryReport extends StatelessWidget {
  const StockSummaryReport({super.key, this.lowOnly = false});
  final bool lowOnly;

  static bool _isLow(ReportData d, Item i) => i.lowStockAlert > 0 && (d.books.stock[i.id] ?? 0) <= i.lowStockAlert;

  List<Item> _items(ReportData d) => d.books.items
      .where((i) => i.itemType == 'product')
      .where((i) => !lowOnly || _isLow(d, i))
      .sorted((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  @override
  Widget build(BuildContext context) => ReportPage(
        title: lowOnly ? 'Low stock' : 'Stock summary',
        usePeriod: false,
        csv: (d, p) => [
          ['Item', 'HSN', 'Unit', 'Stock qty', d.business.isGstRegistered ? 'Purchase price (ex-tax)' : 'Purchase price', 'Stock value', 'Sale price', 'Low stock level'],
          for (final i in _items(d))
            [
              i.name,
              i.hsn,
              i.unit,
              qtyPlain(d.books.stock[i.id] ?? 0),
              n2(_cost(d, i)),
              n2(_stockValue(d, [i])),
              n2(i.salePrice),
              qtyPlain(i.lowStockAlert),
            ],
          ['Total', '', '', '', '', n2(_stockValue(d, _items(d))), '', ''],
        ],
        builder: (context, d, p) {
          final items = _items(d);
          if (items.isEmpty) {
            return EmptyIllustration(
              icon: lowOnly ? Icons.verified_rounded : Icons.inventory_2_outlined,
              color: lowOnly ? AppColors.positive : null,
              title: lowOnly ? 'No items are low on stock' : 'No products yet',
              message: lowOnly ? 'Set a low stock level on an item to get alerts here.' : 'Add products to track stock and value.',
            );
          }
          double qty(Item i) => d.books.stock[i.id] ?? 0;
          double value(Item i) => _stockValue(d, [i]);
          final total = _stockValue(d, items);
          final saleValue = stockValueAtSale(items, d.books.stock, registered: d.business.isGstRegistered);
          final below = items.where((i) => qty(i) < 0).toList();
          final noCost = items.where((i) => qty(i) > 0 && _cost(d, i) <= 0).length;
          final low = items.where((i) => _isLow(d, i)).length;
          final out = items.where((i) => qty(i) <= 0).length;
          final top = items.sorted((a, b) => value(b).compareTo(value(a))).take(5).toList();
          return ReportList(
            top: [
              StatStrip([
                ('Stock value (cost)', total, AppColors.brand),
                ('At sale price', saleValue, AppColors.positive),
              ]),
              Row(children: [
                Expanded(child: _CountTile(label: 'Products', value: items.length, color: AppColors.brand)),
                const SizedBox(width: Space.md),
                Expanded(child: _CountTile(label: 'Low', value: low, color: AppColors.warning)),
                const SizedBox(width: Space.md),
                Expanded(child: _CountTile(label: 'Out', value: out, color: AppColors.negative)),
              ]),
              if (noCost > 0)
                NoCostWarning(
                  noCost == 1
                      ? '1 item in stock has no purchase price, so your stock is worth more than this.'
                      : '$noCost items in stock have no purchase price, so your stock is worth more than this.',
                  ids: (d) => {
                    for (final i in d.books.items)
                      if (i.itemType == 'product' && (d.books.stock[i.id] ?? 0) > 0 && _cost(d, i) <= 0) i.id,
                  },
                ),
              if (below.isNotEmpty)
                ReportSection(
                  key: const Key('below-zero-stock'),
                  title: 'Below zero',
                  subtitle: 'More was sold than you had. These count as no stock. Enter the missing purchase or correct the stock.',
                  child: Column(children: [
                    for (final i in below)
                      ListRow(
                        dense: true,
                        title: i.name,
                        trailing: '${qtyFmt(qty(i))} ${i.unit}',
                        onTap: () => openItem(context, i.id),
                      ),
                  ]),
                ),
              if (!lowOnly && total > 0)
                ReportSection(
                  title: 'Where your stock value sits',
                  child: Column(children: [
                    for (var k = 0; k < top.length; k++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(children: [
                          Expanded(flex: 3, child: Text(top[k].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall)),
                          Expanded(flex: 5, child: ProgressBar(value: value(top[k]) / total, color: AppColors.series[k], height: 8)),
                          SizedBox(
                            width: 90,
                            child: Text(inrShort(value(top[k])),
                                textAlign: TextAlign.right, style: context.tt.labelMedium?.copyWith(fontFeatures: tabular)),
                          ),
                        ]),
                      ),
                  ]),
                ),
            ],
            table: ReportTable(
              columns: const [
                ReportCol('Item', flex: 5),
                ReportCol('Stock', flex: 3, numeric: true),
                ReportCol('Value', flex: 3, numeric: true),
              ],
              rows: [
                for (final i in items)
                  [
                    '${i.name}\n${[if (_isLow(d, i)) qty(i) <= 0 ? 'Out of stock' : 'Low stock', if (i.hsn.isNotEmpty) 'HSN ${i.hsn}', if (i.code.isNotEmpty) i.code].join(' · ')}',
                    '${qtyFmt(qty(i))} ${i.unit}',
                    inrPlain(value(i)),
                  ],
              ],
              footer: ['${items.length} items', '', inrPlain(total)],
              onTap: (k) => openItem(context, items[k].id),
            ),
          );
        },
      );
}

class _CountTile extends StatelessWidget {
  const _CountTile({required this.label, required this.value, required this.color});
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.labelMedium?.copyWith(color: context.cs.onSurfaceVariant)),
          const SizedBox(height: 4),
          Text('$value', style: context.tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: value == 0 ? null : color)),
        ]),
      );
}

/// Row for lines typed in on a bill without picking an item.
const _typedIn = 'Typed in, not in your items';

/// Quantity and taxable value per item for sales or purchases.
class ItemWiseReport extends StatelessWidget {
  const ItemWiseReport({super.key, required this.side});
  final TxnSide side;

  List<(Item?, ItemMovement)> _rows(ReportData d, Period p) {
    final m = itemWiseTotals(d.books.txns, d.lines, side: side, from: p.from, to: p.to);
    return [
      for (final e in m.entries)
        (d.books.itemById[e.key], e.value),
    ].sorted((a, b) => b.$2.amount.compareTo(a.$2.amount));
  }

  @override
  Widget build(BuildContext context) {
    final isSale = side == TxnSide.sale;
    return ReportPage(
      title: isSale ? 'Item-wise sales' : 'Item-wise purchases',
      csv: (d, p) => [
        ['Item', 'HSN', 'Unit', 'Quantity', 'Taxable value'],
        for (final r in _rows(d, p))
          r.$1 == null
              ? [_typedIn, '', '', '', n2(r.$2.amount)]
              : [r.$1!.name, r.$1!.hsn, r.$1!.unit, qtyPlain(r.$2.qty), n2(r.$2.amount)],
        ['Total', '', '', '', n2(_rows(d, p).map((r) => r.$2.amount).sum)],
      ],
      builder: (context, d, p) {
        final rows = _rows(d, p);
        if (rows.isEmpty) {
          return const EmptyIllustration(
            icon: Icons.bar_chart_rounded,
            title: 'No item movement in this period',
            message: 'Pick another period above.',
          );
        }
        final total = rows.map((r) => r.$2.amount).sum;
        final items = rows.where((r) => r.$1 != null).toList();
        final top = items.take(8).toList();
        final color = isSale ? AppColors.positive : AppColors.brand;
        return ReportList(
          top: [
            StatStrip([
              ('Taxable value', total, color),
              ('Items', '${items.length}', null),
            ]),
            if (top.isNotEmpty) ReportSection(
              title: isSale ? 'Best sellers' : 'Most bought',
              subtitle: 'By value, without GST',
              child: Column(children: [
                for (var k = 0; k < top.length; k++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(children: [
                      SizedBox(
                        width: 22,
                        child: Text('${k + 1}', style: context.tt.labelMedium?.copyWith(color: context.cs.onSurfaceVariant)),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(top[k].$1!.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
                      ),
                      Expanded(
                        flex: 5,
                        child: ProgressBar(
                            value: top.first.$2.amount <= 0 ? 0 : top[k].$2.amount / top.first.$2.amount,
                            color: AppColors.series[k % AppColors.series.length],
                            height: 8),
                      ),
                      SizedBox(
                        width: 84,
                        child: Text(inrShort(top[k].$2.amount),
                            textAlign: TextAlign.right, style: context.tt.labelMedium?.copyWith(fontFeatures: tabular)),
                      ),
                    ]),
                  ),
              ]),
            ),
          ],
          table: ReportTable(
            columns: const [ReportCol('Item', flex: 5), ReportCol('Qty', flex: 3, numeric: true), ReportCol('Value', flex: 3, numeric: true)],
            rows: [
              for (final r in rows)
                r.$1 == null
                    ? [_typedIn, '', inrPlain(r.$2.amount)]
                    : [
                        '${r.$1!.name}${r.$1!.hsn.isEmpty ? '' : '\nHSN ${r.$1!.hsn}'}',
                        '${qtyFmt(r.$2.qty)} ${r.$1!.unit}',
                        inrPlain(r.$2.amount),
                      ],
            ],
            footer: ['Total', '', inrPlain(total)],
            onTap: (i) {
              if (rows[i].$1 case final item?) openItem(context, item.id);
            },
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Profit and loss

/// Cost of one unit: without GST the business can claim back.
double _cost(ReportData d, Item i) => unitCostOf(i, registered: d.business.isGstRegistered);

double _stockValue(ReportData d, Iterable<Item> items, [Map<int, double>? stock]) =>
    stockValueAtCost(items, stock ?? d.books.stock, registered: d.business.isGstRegistered);

ProfitLoss _profitLoss(ReportData d, DateTime from, DateTime to) => buildProfitLoss(d.books.txns, d.lines, d.books.allItems,
    registered: d.business.isGstRegistered, adjustments: d.adjustments, from: from, to: to);

/// Says that a figure is off because items have no purchase price, and opens
/// the list of them.
class NoCostWarning extends StatelessWidget {
  const NoCostWarning(this.text, {super.key, required this.ids});
  final String text;
  final Set<int> Function(ReportData d) ids;

  @override
  Widget build(BuildContext context) => Panel(
        key: const Key('no-cost-warning'),
        elevated: false,
        color: AppColors.warning.withValues(alpha: 0.08),
        onTap: () => push(context, NoCostItemsPage(ids: ids)),
        child: Row(children: [
          const Icon(Icons.warning_amber_rounded, color: AppColors.warning),
          const SizedBox(width: Space.md),
          Expanded(child: Text(text, style: context.tt.bodyMedium)),
          const Icon(Icons.chevron_right_rounded),
        ]),
      );
}

String soldWithoutCost(int n) => n == 1
    ? '1 item sold has no purchase price, so profit looks higher than it is.'
    : '$n items sold have no purchase price, so profit looks higher than it is.';

/// Items to fill in the purchase price of. One leaves the list once it has a
/// price.
class NoCostItemsPage extends StatelessWidget {
  const NoCostItemsPage({super.key, required this.ids});
  final Set<int> Function(ReportData d) ids;

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'No purchase price',
        usePeriod: false,
        builder: (context, d, p) {
          final items = [for (final id in ids(d)) ?d.books.itemById[id]].sortedBy((i) => i.name.toLowerCase());
          if (items.isEmpty) {
            return const EmptyIllustration(
              icon: Icons.verified_rounded,
              color: AppColors.positive,
              title: 'Every item has a purchase price',
            );
          }
          return ReportList(
            top: const [ReportNote('Open an item and enter what you pay for it. Past sales without a cost use it too.')],
            table: ReportTable(
              columns: const [ReportCol('Item', flex: 5), ReportCol('Sale price', flex: 3, numeric: true)],
              rows: [for (final i in items) [shownName(i.name, i.isActive), inrPlain(i.salePrice)]],
              onTap: (k) => openItem(context, items[k].id),
            ),
          );
        },
      );
}

/// Profit and loss statement.
class ProfitLossReport extends StatelessWidget {
  const ProfitLossReport({super.key});

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'Profit & Loss',
        initialPeriod: PeriodPreset.thisFy,
        csv: (d, p) {
          final pl = _profitLoss(d, p.from, p.to);
          return [
            ['Particulars', 'Amount'],
            [d.business.isGstRegistered ? 'Sales (taxable value)' : 'Sales', n2(pl.sales)],
            ['Less: sale returns', n2(pl.saleReturns)],
            ['Add: other charges on invoices', n2(pl.otherCharges)],
            ['Net sales', n2(pl.netSales)],
            ['Cost of goods sold', n2(pl.costOfGoodsSold)],
            ['Services and non-stock purchases', n2(pl.directCosts)],
            ['Extra charges on purchase bills', n2(pl.purchaseCharges)],
            ['Damaged, lost and expired stock', n2(pl.stockWrittenOff)],
            ['Gross profit', n2(pl.grossProfit)],
            for (final e in pl.expenses.entries) ['Expense: ${e.key}', n2(e.value)],
            ['Discount given on payments', n2(pl.discountGiven)],
            for (final e in pl.otherIncome.entries) ['Other income: ${e.key}', n2(e.value)],
            ['Discount received on payments', n2(pl.discountReceived)],
            ['Net profit', n2(pl.netProfit)],
            [],
            ['Purchases in period (for reference)', n2(pl.purchases)],
            ['Purchase returns in period', n2(pl.purchaseReturns)],
          ];
        },
        builder: (context, d, p) {
          final pl = _profitLoss(d, p.from, p.to);
          final registered = d.business.isGstRegistered;
          final profit = pl.netProfit;
          final margin = pl.netSales == 0 ? null : profit / pl.netSales * 100;
          final good = profit >= 0;

          // Month by month when the period covers more than one month.
          final months = <DateTime>[];
          for (var m = DateTime(p.from.year, p.from.month); !m.isAfter(p.to); m = DateTime(m.year, m.month + 1)) {
            months.add(m);
          }
          // Months still to come are left out unless something is dated in them.
          final soFar = _monthsUntilNow(p.from);
          final monthly = months.length < 2
              ? const <(DateTime, ProfitLoss)>[]
              : [
                  for (final (i, m) in months.indexed)
                    if ((
                      m,
                      _profitLoss(d, m.isBefore(p.from) ? p.from : m,
                          DateTime(m.year, m.month + 1, 0).isAfter(p.to) ? p.to : DateTime(m.year, m.month + 1, 0)),
                    ) case final x when i < soFar || x.$2.netSales != 0 || x.$2.netProfit != 0)
                      x,
                ];

          final waterfall = [
            ('Net sales', pl.netSales, AppColors.brand),
            ('Cost of goods', pl.costOfGoodsSold, AppColors.warning),
            if (pl.totalDirectCosts != pl.costOfGoodsSold)
              ('Other direct costs', round2(pl.totalDirectCosts - pl.costOfGoodsSold), AppColors.warning),
            ('Expenses', round2(pl.totalExpenses + pl.discountGiven), AppColors.negative),
            if (pl.totalOtherIncome + pl.discountReceived != 0)
              ('Other income', round2(pl.totalOtherIncome + pl.discountReceived), AppColors.accent),
            (good ? 'Net profit' : 'Net loss', profit.abs(), good ? AppColors.positive : AppColors.negative),
          ];
          final top = waterfall.map((w) => w.$2.abs()).fold<double>(0, (a, b) => a > b ? a : b);

          return ReportList(
            top: [
              HeroCard(
                gradient: good ? AppGradients.brand : AppGradients.tint(AppColors.negative),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(good ? 'Net profit' : 'Net loss',
                          style: const TextStyle(color: Color(0xCCFFFFFF), fontWeight: FontWeight.w600)),
                      const SizedBox(height: Space.sm),
                      AnimatedNumber(
                        value: profit.abs(),
                        format: inr,
                        builder: (_, v) => MoneyText(v, size: 32, color: Colors.white),
                      ),
                      const SizedBox(height: Space.sm),
                      Text(
                        margin == null ? 'No sales in this period' : '${margin.toStringAsFixed(1)}% of net sales${d.business.isGstRegistered ? ' · before GST' : ''}',
                        style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 12),
                      ),
                    ]),
                  ),
                  if (margin != null)
                    SizedBox.square(
                      dimension: 84,
                      child: Stack(alignment: Alignment.center, children: [
                        CircularProgressIndicator(
                          value: (margin.abs() / 100).clamp(0.0, 1.0),
                          strokeWidth: 8,
                          color: Colors.white,
                          backgroundColor: Colors.white.withValues(alpha: 0.18),
                          constraints: const BoxConstraints.tightFor(width: 84, height: 84),
                        ),
                        Text('${margin.round()}%', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      ]),
                    ),
                ]),
              ),
              if (pl.noCostItems.isNotEmpty)
                NoCostWarning(soldWithoutCost(pl.noCostItems.length), ids: (d) => _profitLoss(d, p.from, p.to).noCostItems),
              StatStrip([
                ('Net sales', pl.netSales, AppColors.brand),
                ('Gross profit', pl.grossProfit, AppColors.accent),
                ('Expenses', round2(pl.totalExpenses + pl.discountGiven), AppColors.negative),
              ]),
              ReportSection(
                title: 'From sales to profit',
                child: Column(children: [
                  for (final w in waterfall)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(children: [
                        SizedBox(width: 110, child: Text(w.$1, style: context.tt.bodySmall)),
                        Expanded(child: ProgressBar(value: top == 0 ? 0 : w.$2.abs() / top, color: w.$3, height: 10)),
                        SizedBox(
                          width: 100,
                          child: Text(inrShort(w.$2),
                              textAlign: TextAlign.right, style: context.tt.labelMedium?.copyWith(fontFeatures: tabular)),
                        ),
                      ]),
                    ),
                ]),
              ),
              if (monthly.isNotEmpty)
                ReportSection(
                  title: 'Month by month',
                  subtitle: 'Net sales against net profit',
                  child: Column(children: [
                    BarChart(
                      points: [for (final m in monthly) ChartPoint(_mon.format(m.$1), m.$2.netSales)],
                      second: [for (final m in monthly) ChartPoint(_mon.format(m.$1), m.$2.netProfit)],
                      color: AppColors.brand,
                      secondColor: AppColors.positive,
                      height: 180,
                      highlightLast: false,
                    ),
                    const SizedBox(height: Space.sm),
                    const Row(children: [
                      Expanded(child: ChartLegend(color: AppColors.brand, label: 'Net sales')),
                      Expanded(child: ChartLegend(color: AppColors.positive, label: 'Net profit')),
                    ]),
                  ]),
                ),
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Statement', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: Space.sm),
                  _StatementHead('Income'),
                  StatementRow(d.business.isGstRegistered ? 'Sales (taxable value)' : 'Sales', pl.sales, indent: true),
                  if (pl.saleReturns != 0) StatementRow('Sale returns', pl.saleReturns, minus: true, indent: true),
                  if (pl.otherCharges != 0) StatementRow('Other charges on invoices', pl.otherCharges, indent: true),
                  StatementRow('Net sales', pl.netSales, strong: true),
                  _StatementHead('Direct costs'),
                  StatementRow('Cost of items sold', pl.costOfGoodsSold, minus: true, indent: true),
                  if (pl.directCosts != 0)
                    StatementRow('Services and non-stock purchases', pl.directCosts, minus: true, indent: true),
                  if (pl.purchaseCharges != 0)
                    StatementRow('Extra charges on purchase bills', pl.purchaseCharges, minus: true, indent: true),
                  if (pl.stockWrittenOff != 0)
                    StatementRow('Damaged, lost and expired stock', pl.stockWrittenOff, minus: true, indent: true),
                  StatementRow('Gross profit', pl.grossProfit, strong: true),
                  if (pl.expenses.isNotEmpty || pl.discountGiven != 0) ...[
                    _StatementHead('Expenses'),
                    for (final e in pl.expenses.entries) StatementRow(e.key, e.value, minus: true, indent: true),
                    if (pl.discountGiven != 0) StatementRow('Discount given on payments', pl.discountGiven, minus: true, indent: true),
                    StatementRow('Total expenses', round2(pl.totalExpenses + pl.discountGiven), strong: true),
                  ],
                  if (pl.otherIncome.isNotEmpty || pl.discountReceived != 0) ...[
                    _StatementHead('Other income'),
                    for (final e in pl.otherIncome.entries) StatementRow(e.key, e.value, indent: true),
                    if (pl.discountReceived != 0) StatementRow('Discount received on payments', pl.discountReceived, indent: true),
                  ],
                  Divider(height: Space.xl, color: context.line),
                  StatementRow(good ? 'Net profit' : 'Net loss', profit.abs(),
                      strong: true, color: good ? AppColors.positive : AppColors.negative),
                ]),
              ),
              ReportNote('${registered ? 'Amounts are without GST, except GST you can\'t claim back, which counts as a cost. ' : 'Amounts are what you billed and paid, GST you paid included. '}'
                  'An item costs what its purchase price was when you sold it; stock written off uses today\'s price. '
                  'Services and lines without a saved item count as a cost on the bill date; '
                  'stock counts when it is sold. '
                  'Purchases in this period: ${inr(pl.purchases)}.'),
            ],
          );
        },
      );
}

class _StatementHead extends StatelessWidget {
  const _StatementHead(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Space.md, bottom: 2),
        child: Text(text.toUpperCase(),
            style: context.tt.labelSmall?.copyWith(letterSpacing: 0.6, color: context.cs.primary, fontWeight: FontWeight.w700)),
      );
}

// ---------------------------------------------------------------------------
// Cash flow

/// Money in and out of cash and bank, by month and by payment mode.
class CashFlowReport extends StatelessWidget {
  const CashFlowReport({super.key});

  static List<Txn> _moving(ReportData d, Period p) => d.books.txns
      .where((t) => cashEffect(t) != 0 && inRange(t.date, p.from, p.to))
      .sorted((a, b) => b.date.compareTo(a.date));

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'Cash flow',
        initialPeriod: PeriodPreset.thisFy,
        csv: (d, p) => [
          ['Date', 'Type', 'Number', 'Party / category', 'Mode', 'Money in', 'Money out'],
          for (final t in _moving(d, p))
            [
              dateShort(t.date),
              typeOf(t).label,
              docNumber(t),
              t.partyName.isNotEmpty ? t.partyName : t.category,
              t.paymentMode,
              cashEffect(t) > 0 ? n2(cashEffect(t)) : '',
              cashEffect(t) < 0 ? n2(-cashEffect(t)) : '',
            ],
          ..._cashTotals(d, p),
        ],
        builder: (context, d, p) {
          final docs = _moving(d, p);
          if (docs.isEmpty) {
            return ReportList(top: [
              _CashBalances(d: d, p: p, byAccount: true),
              const EmptyIllustration(
                icon: Icons.swap_vert_rounded,
                title: 'No money moved in this period',
                message: 'Payments, paid invoices and expenses show up here.',
              ),
            ]);
          }
          final moneyIn = docs.map(cashEffect).where((v) => v > 0).sum;
          final moneyOut = -docs.map(cashEffect).where((v) => v < 0).sum;
          final inPts = trendPoints(docs, p, (t) => cashEffect(t) > 0 ? cashEffect(t) : 0);
          final outPts = trendPoints(docs, p, (t) => cashEffect(t) < 0 ? -cashEffect(t) : 0);

          // By kind of entry.
          final byKind = <String, (double, double)>{};
          for (final t in docs) {
            final k = typeOf(t).shortLabel;
            final c = cashEffect(t);
            final cur = byKind[k] ?? (0, 0);
            byKind[k] = c > 0 ? (cur.$1 + c, cur.$2) : (cur.$1, cur.$2 - c);
          }
          final kinds = byKind.entries.sorted((a, b) => (b.value.$1 + b.value.$2).compareTo(a.value.$1 + a.value.$2));

          // By payment mode.
          final byMode = <String, double>{};
          for (final t in docs) {
            final k = t.paymentMode.isEmpty ? 'Other' : t.paymentMode;
            byMode[k] = (byMode[k] ?? 0) + cashEffect(t).abs();
          }
          final modes = byMode.entries.sorted((a, b) => b.value.compareTo(a.value)).toList();
          final modeTotal = modes.map((e) => e.value).sum;

          return ReportList(
            top: [
              StatStrip([
                ('Money in', moneyIn, AppColors.positive),
                ('Money out', moneyOut, AppColors.negative),
                ('Net cash flow', moneyIn - moneyOut, null),
              ]),
              _CashBalances(d: d, p: p, byAccount: true),
              ReportSection(
                title: 'In and out',
                child: Column(children: [
                  BarChart(
                    points: inPts,
                    second: outPts,
                    color: AppColors.positive,
                    secondColor: AppColors.negative.withValues(alpha: 0.75),
                    height: 190,
                    highlightLast: false,
                  ),
                  const SizedBox(height: Space.sm),
                  const Row(children: [
                    Expanded(child: ChartLegend(color: AppColors.positive, label: 'Money in')),
                    Expanded(child: ChartLegend(color: AppColors.negative, label: 'Money out')),
                  ]),
                ]),
              ),
              if (modes.isNotEmpty)
                ReportSection(
                  title: 'By payment mode',
                  child: Row(children: [
                    DonutChart(
                      size: 130,
                      thickness: 16,
                      slices: [
                        for (var i = 0; i < modes.length; i++)
                          ChartSlice(modes[i].key, modes[i].value, AppColors.series[i % AppColors.series.length]),
                      ],
                    ),
                    const SizedBox(width: Space.xl),
                    Expanded(
                      child: Column(children: [
                        for (var i = 0; i < modes.length; i++)
                          ChartLegend(
                            color: AppColors.series[i % AppColors.series.length],
                            label: '${modes[i].key}  ·  ${(modes[i].value / modeTotal * 100).round()}%',
                            value: inrShort(modes[i].value),
                          ),
                      ]),
                    ),
                  ]),
                ),
            ],
            table: ReportTable(
              columns: const [
                ReportCol('Kind of entry', flex: 4),
                ReportCol('In', flex: 3, numeric: true),
                ReportCol('Out', flex: 3, numeric: true),
              ],
              rows: [
                for (final k in kinds)
                  [k.key, k.value.$1 == 0 ? '' : inrPlain(k.value.$1), k.value.$2 == 0 ? '' : inrPlain(k.value.$2)],
              ],
              footer: ['Total', inrPlain(moneyIn), inrPlain(moneyOut)],
            ),
            after: const [
              ReportNote('Counts money received or paid into cash and bank accounts, including amounts paid on invoices and bills. '
                  'Transfers between your own accounts are left out.'),
            ],
          );
        },
      );
}
