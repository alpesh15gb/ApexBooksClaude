import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sections.dart';
import '../../core/format.dart';
import '../../core/gst.dart';
import '../../core/indian_states.dart';
import '../../data/books.dart';
import '../../data/gst_reports.dart';
import '../../data/insights.dart';
import '../../ui/ui.dart';
import '../../widgets/period.dart';
import '../nav.dart';
import 'report_kit.dart';

// GST returns: GSTR-1 (outward supplies) and GSTR-3B (summary and tax to pay).
// The figures come from gst_reports.dart; these pages only present them.

String _pos(String code) => code.isEmpty ? '' : '$code-${stateName(code)}';

Gstr1Report _g1(ReportData d, Period p) =>
    buildGstr1(d.books.txns, d.lines, from: p.from, to: p.to, businessState: d.business.stateCode);

/// Every GSTR-1 section as CSV rows, in the order the portal lists them.
List<List<Object?>> gstr1Csv(Gstr1Report r) {
  List<List<Object?>> docRows(List<Gstr1DocRow> rows) => [
        for (final row in rows)
          for (final e in row.byRate.entries)
            [
              row.txn.partyGstin,
              row.txn.partyName,
              docNumber(row.txn),
              dateShort(row.txn.date),
              n2(row.txn.total),
              _pos(row.txn.placeOfSupply),
              n2(e.key),
              n2(e.value.taxable),
              n2(e.value.igst),
              n2(e.value.cgst),
              n2(e.value.sgst),
            ],
      ];
  const docHead = ['GSTIN/UIN', 'Party', 'Number', 'Date', 'Invoice value', 'Place of supply', 'Rate', 'Taxable value', 'IGST', 'CGST', 'SGST'];
  return [
    ['B2B invoices'],
    docHead,
    ...docRows(r.b2b),
    [],
    ['B2C large invoices'],
    docHead,
    ...docRows(r.b2cl),
    [],
    ['B2C small (net of credit notes)'],
    ['Place of supply', 'Rate', 'Taxable value', 'IGST', 'CGST', 'SGST'],
    for (final e in r.b2cs.entries)
      [_pos(e.key.$1), n2(e.key.$2), n2(e.value.taxable), n2(e.value.igst), n2(e.value.cgst), n2(e.value.sgst)],
    [],
    ['Credit/debit notes (registered)'],
    docHead,
    ...docRows(r.cdnr),
    [],
    ['Nil rated / exempt'],
    ['Taxable value', n2(r.nilRated.taxable)],
    [],
    ['HSN summary'],
    ['HSN/SAC', 'UQC', 'Rate', 'Total quantity', 'Taxable value', 'IGST', 'CGST', 'SGST', 'Total value'],
    for (final e in r.hsn.entries)
      [
        e.key.$1,
        e.key.$2,
        n2(e.key.$3),
        qtyFmt(e.value.qty),
        n2(e.value.taxable),
        n2(e.value.igst),
        n2(e.value.cgst),
        n2(e.value.sgst),
        n2(e.value.value),
      ],
    [],
    ['Documents issued', r.docCount],
  ];
}

/// Banner with the filing due date of the return for the chosen period.
class _DueBanner extends StatelessWidget {
  const _DueBanner({required this.title, required this.day, required this.p});
  final String title;
  final int day;
  final Period p;

  @override
  Widget build(BuildContext context) {
    // A monthly return for month M is due on [day] of month M+1.
    final due = DateTime(p.to.year, p.to.month + 1, day);
    final today = dateOnly(DateTime.now());
    final left = due.difference(today).inDays;
    final color = left < 0
        ? context.cs.onSurfaceVariant
        : left <= 3
            ? AppColors.negative
            : left <= 7
                ? AppColors.warning
                : AppColors.positive;
    final when = left < 0
        ? 'was due ${dateFmt(due)}'
        : left == 0
            ? 'is due today'
            : 'is due ${dateFmt(due)}, in $left ${left == 1 ? 'day' : 'days'}';
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
      child: Row(children: [
        IconBadge(Icons.event_rounded, color: color),
        const SizedBox(width: Space.md),
        Expanded(
          child: Text('$title for ${monthYear(p.to)} $when.',
              style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
}

/// Coloured breakdown of IGST, CGST and SGST.
class _TaxSplit extends StatelessWidget {
  const _TaxSplit(this.t, {this.title = 'Tax by head'});
  final TaxAmounts t;
  final String title;

  @override
  Widget build(BuildContext context) {
    final parts = [('IGST', t.igst, AppColors.violet), ('CGST', t.cgst, AppColors.sky), ('SGST/UTGST', t.sgst, AppColors.accent)];
    final total = t.igst + t.cgst + t.sgst;
    return ReportSection(
      title: title,
      subtitle: 'Total ${inr(total)}',
      child: Column(children: [
        if (total > 0)
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.pill),
            child: SizedBox(
              height: 12,
              child: Row(children: [
                for (final x in parts)
                  if (x.$2 > 0) Expanded(flex: (x.$2 / total * 1000).round().clamp(1, 1000), child: Container(color: x.$3)),
              ]),
            ),
          ),
        const SizedBox(height: Space.sm),
        AutoGrid(minItemWidth: 150, maxColumns: 3, spacing: Space.sm, children: [
          for (final x in parts) ChartLegend(color: x.$3, label: x.$1, value: inr(x.$2)),
        ]),
      ]),
    );
  }
}

/// GST returns open on last month, the one being filed. When that month has
/// no sales or purchases but this month does, they open on this month.
PeriodPreset gstOpeningPeriod(ReportData d) {
  bool busy(PeriodPreset preset) {
    final p = Period.of(preset);
    return d.books.txns.any((t) => isActive(t) && typeOf(t).hasItems && inRange(t.date, p.from, p.to));
  }

  return !busy(PeriodPreset.lastMonth) && busy(PeriodPreset.thisMonth)
      ? PeriodPreset.thisMonth
      : PeriodPreset.lastMonth;
}

class Gstr1Screen extends StatelessWidget {
  const Gstr1Screen({super.key});

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'GSTR-1',
        initialPeriod: PeriodPreset.lastMonth,
        openingPeriod: gstOpeningPeriod,
        csv: (d, p) => gstr1Csv(_g1(d, p)),
        builder: (context, d, p) {
          if (!d.business.isGstRegistered) return const _NotRegistered();
          final r = _g1(d, p);
          final total = r.total;
          final b2cs = r.b2cs.entries.toList();
          final hsn = r.hsn.entries.toList();

          ReportTable docTable(List<Gstr1DocRow> rows) => ReportTable(
                columns: const [
                  ReportCol('Party / number', flex: 5),
                  ReportCol('Taxable', flex: 3, numeric: true),
                  ReportCol('Tax', flex: 3, numeric: true),
                ],
                rows: [
                  for (final row in rows)
                    [
                      '${row.txn.partyName}\n${[docNumber(row.txn), dateShort(row.txn.date), if (row.txn.partyGstin.isNotEmpty) row.txn.partyGstin].join(' · ')}',
                      inrPlain(row.byRate.values.map((a) => a.taxable).sum),
                      inrPlain(row.byRate.values.map((a) => a.tax).sum),
                    ],
                ],
                footer: [
                  '${rows.length} documents',
                  inrPlain(rows.expand((x) => x.byRate.values).map((a) => a.taxable).sum),
                  inrPlain(rows.expand((x) => x.byRate.values).map((a) => a.tax).sum),
                ],
                onTap: (i) => openTxn(context, rows[i].txn),
              );

          Widget docTab(List<Gstr1DocRow> rows, String empty, {String? note}) => rows.isEmpty
              ? EmptyIllustration(icon: Icons.description_outlined, title: empty)
              : ReportList(top: [if (note != null) ReportNote(note)], table: docTable(rows));

          double tx(List<Gstr1DocRow> rows) => rows.expand((x) => x.byRate.values).map((a) => a.taxable).sum;
          final sections = [
            ('4A', 'B2B invoices', r.b2b.length, tx(r.b2b), AppColors.brand),
            ('5A', 'B2C large', r.b2cl.length, tx(r.b2cl), AppColors.violet),
            ('7', 'B2C small', null, r.b2cs.values.map((a) => a.taxable).sum, AppColors.accent),
            ('9B', 'Credit/debit notes', r.cdnr.length, tx(r.cdnr), AppColors.warning),
            ('8', 'Nil rated / exempt', null, r.nilRated.taxable, AppColors.muted),
          ];

          return DefaultTabController(
            length: 5,
            child: Column(children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: const TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    dividerColor: Colors.transparent,
                    tabs: [Tab(text: 'Summary'), Tab(text: 'B2B'), Tab(text: 'B2C'), Tab(text: 'Notes'), Tab(text: 'HSN')],
                  ),
                ),
              ),
              Expanded(
                child: TabBarView(children: [
                  // Summary
                  ReportList(
                    top: [
                      _DueBanner(title: 'GSTR-1', day: 11, p: p),
                      StatStrip([
                        ('Taxable value', total.taxable, AppColors.brand),
                        ('Total tax', total.tax, AppColors.positive),
                      ]),
                      _TaxSplit(total, title: 'Output tax'),
                    ],
                    table: ReportTable(
                      columns: const [
                        ReportCol('Table / section', flex: 5),
                        ReportCol('Docs', flex: 2, numeric: true),
                        ReportCol('Taxable', flex: 3, numeric: true),
                      ],
                      rows: [
                        for (final s in sections) ['${s.$1}  ${s.$2}', s.$3 == null ? '' : '${s.$3}', inrPlain(s.$4)],
                        ['13  Documents issued', '${r.docCount}', ''],
                      ],
                    ),
                    after: const [
                      ReportNote('Use Export to download every section as CSV or PDF. '
                          'Check the figures against your books before filing on the GST portal.'),
                    ],
                  ),
                  docTab(r.b2b, 'No B2B invoices in this period'),
                  // B2C
                  b2cs.isEmpty && r.b2cl.isEmpty
                      ? const EmptyIllustration(icon: Icons.storefront_outlined, title: 'No B2C sales in this period')
                      : ReportList(
                          top: [
                            if (r.b2cl.isNotEmpty) ...[
                              ReportSection(
                                title: 'B2C large',
                                subtitle: 'Inter-state invoices to unregistered buyers above ₹1,00,000',
                                child: Column(children: [
                                  for (final row in r.b2cl)
                                    ListRow(
                                      title: row.txn.partyName.isEmpty ? 'Cash sale' : row.txn.partyName,
                                      subtitle: '${docNumber(row.txn)} · ${_pos(row.txn.placeOfSupply)}',
                                      trailing: Text(inr(row.byRate.values.map((a) => a.taxable).sum), style: context.tt.titleSmall?.copyWith(fontFeatures: tabular)),
                                      onTap: () => openTxn(context, row.txn),
                                    ),
                                ]),
                              ),
                            ],
                            if (b2cs.isNotEmpty)
                              const SectionHeader('B2C small by place of supply and rate'),
                          ],
                          table: b2cs.isEmpty
                              ? null
                              : ReportTable(
                                  columns: const [
                                    ReportCol('Place of supply', flex: 5),
                                    ReportCol('Rate', flex: 2, numeric: true),
                                    ReportCol('Taxable', flex: 3, numeric: true),
                                    ReportCol('Tax', flex: 3, numeric: true),
                                  ],
                                  rows: [
                                    for (final e in b2cs)
                                      [_pos(e.key.$1), rateLabel(e.key.$2), inrPlain(e.value.taxable), inrPlain(e.value.tax)],
                                  ],
                                  footer: [
                                    'Total',
                                    '',
                                    inrPlain(b2cs.map((e) => e.value.taxable).sum),
                                    inrPlain(b2cs.map((e) => e.value.tax).sum),
                                  ],
                                ),
                        ),
                  docTab(r.cdnr, 'No credit or debit notes to registered parties',
                      note: 'Credit notes to unregistered buyers are netted into B2C small.'),
                  // HSN
                  hsn.isEmpty
                      ? const EmptyIllustration(icon: Icons.qr_code_2_rounded, title: 'No outward supplies in this period')
                      : ReportList(
                          top: [
                            if (hsn.any((e) => e.key.$1.isEmpty))
                              const ReportNote('Some items have no HSN or SAC code. Add one on each item before filing.'),
                          ],
                          table: ReportTable(
                            columns: const [
                              ReportCol('HSN/SAC', flex: 3),
                              ReportCol('Qty', flex: 3, numeric: true),
                              ReportCol('Rate', flex: 2, numeric: true),
                              ReportCol('Taxable', flex: 3, numeric: true),
                              ReportCol('Tax', flex: 3, numeric: true),
                            ],
                            rows: [
                              for (final e in hsn)
                                [
                                  e.key.$1.isEmpty ? '(none)' : e.key.$1,
                                  '${qtyFmt(e.value.qty)} ${e.key.$2}',
                                  rateLabel(e.key.$3),
                                  inrPlain(e.value.taxable),
                                  inrPlain(e.value.tax),
                                ],
                            ],
                            footer: [
                              'Total',
                              '',
                              '',
                              inrPlain(hsn.map((e) => e.value.taxable).sum),
                              inrPlain(hsn.map((e) => e.value.tax).sum),
                            ],
                          ),
                        ),
                ]),
              ),
            ]),
          );
        },
      );
}

class Gstr3bScreen extends StatelessWidget {
  const Gstr3bScreen({super.key});

  static Gstr3bReport _build(ReportData d, Period p) =>
      buildGstr3b(d.books.txns, d.lines, from: p.from, to: p.to, businessState: d.business.stateCode);

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'GSTR-3B',
        initialPeriod: PeriodPreset.lastMonth,
        openingPeriod: gstOpeningPeriod,
        csv: (d, p) {
          final r = _build(d, p);
          return [
            ['Section', 'Taxable value', 'IGST', 'CGST', 'SGST'],
            ['3.1(a) Outward taxable supplies', n2(r.outward.taxable), n2(r.outward.igst), n2(r.outward.cgst), n2(r.outward.sgst)],
            ['3.1(c) Nil rated and exempted', n2(r.nilExempt.taxable), '0', '0', '0'],
            for (final e in r.interStateUnregistered.entries)
              ['3.2 Inter-state to unregistered: ${_pos(e.key)}', n2(e.value.taxable), n2(e.value.igst), '', ''],
            ['4(A)(5) All other ITC', '', n2(r.itc.igst), n2(r.itc.cgst), n2(r.itc.sgst)],
            ['Tax on purchases from unregistered suppliers (not claimed)', '', n2(r.ineligibleItc.igst), n2(r.ineligibleItc.cgst), n2(r.ineligibleItc.sgst)],
            ['6.1 Tax payable in cash', '', n2(r.payable.igst), n2(r.payable.cgst), n2(r.payable.sgst)],
            ['ITC carried forward', '', n2(r.itcCarryForward.igst), n2(r.itcCarryForward.cgst), n2(r.itcCarryForward.sgst)],
          ];
        },
        builder: (context, d, p) {
          if (!d.business.isGstRegistered) return const _NotRegistered();
          final r = _build(d, p);
          final cash = r.payable.igst + r.payable.cgst + r.payable.sgst;
          final carry = r.itcCarryForward.igst + r.itcCarryForward.cgst + r.itcCarryForward.sgst;
          final out = r.outward.tax;
          final itc = r.itc.tax;
          final top = [out, itc, cash].fold<double>(0, (a, b) => a > b ? a : b);

          Widget heads(String label, ({double igst, double cgst, double sgst}) t, {bool strong = false, Color? color}) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(
                      flex: 4,
                      child: Text(label,
                          style: strong ? context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700) : context.tt.bodyMedium)),
                  for (final v in [t.igst, t.cgst, t.sgst])
                    Expanded(
                      flex: 3,
                      child: Text(inrPlain(v),
                          textAlign: TextAlign.right,
                          style: context.tt.bodyMedium?.copyWith(
                              fontFeatures: tabular, fontWeight: strong ? FontWeight.w700 : null, color: color)),
                    ),
                ]),
              );
          Widget headRow() => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(children: [
                  const Expanded(flex: 4, child: SizedBox()),
                  for (final h in ['IGST', 'CGST', 'SGST'])
                    Expanded(
                      flex: 3,
                      child: Text(h,
                          textAlign: TextAlign.right,
                          style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant, letterSpacing: 0.5)),
                    ),
                ]),
              );

          return ReportList(
            top: [
              _DueBanner(title: 'GSTR-3B', day: 20, p: p),
              HeroCard(
                gradient: cash > 0 ? AppGradients.brand : AppGradients.tint(AppColors.positive),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(cash > 0 ? 'GST to pay in cash' : 'Nothing to pay in cash',
                      style: const TextStyle(color: Color(0xCCFFFFFF), fontWeight: FontWeight.w600)),
                  const SizedBox(height: Space.sm),
                  AnimatedNumber(value: cash, format: inr, builder: (_, v) => MoneyText(v, size: 32, color: Colors.white)),
                  const SizedBox(height: Space.sm),
                  Text(
                    carry > 0 ? 'Input credit of ${inr(carry)} carries forward to next month.' : 'Output tax after setting off input credit.',
                    style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 12),
                  ),
                ]),
              ),
              ReportSection(
                title: 'How it adds up',
                child: Column(children: [
                  for (final w in [
                    ('Output tax', out, AppColors.brand),
                    ('Input credit', itc, AppColors.accent),
                    ('Pay in cash', cash, AppColors.negative),
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(children: [
                        SizedBox(width: 100, child: Text(w.$1, style: context.tt.bodySmall)),
                        Expanded(child: ProgressBar(value: top == 0 ? 0 : w.$2 / top, color: w.$3, height: 10)),
                        SizedBox(
                          width: 100,
                          child: Text(inrShort(w.$2),
                              textAlign: TextAlign.right, style: context.tt.labelMedium?.copyWith(fontFeatures: tabular)),
                        ),
                      ]),
                    ),
                ]),
              ),
              ReportSection(
                title: '3.1 Outward supplies',
                child: Column(children: [
                  StatementRow('(a) Taxable value', r.outward.taxable),
                  StatementRow('(c) Nil rated / exempt', r.nilExempt.taxable),
                  const SizedBox(height: Space.sm),
                  headRow(),
                  heads('Output tax', (igst: r.outward.igst, cgst: r.outward.cgst, sgst: r.outward.sgst), strong: true),
                ]),
              ),
              if (r.interStateUnregistered.isNotEmpty)
                ReportSection(
                  title: '3.2 Inter-state supplies to unregistered persons',
                  child: Column(children: [
                    for (final e in r.interStateUnregistered.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(children: [
                          Expanded(child: Text(_pos(e.key), style: context.tt.bodyMedium)),
                          Text('${inrPlain(e.value.taxable)}  ·  IGST ${inrPlain(e.value.igst)}',
                              style: context.tt.bodyMedium?.copyWith(fontFeatures: tabular)),
                        ]),
                      ),
                  ]),
                ),
              ReportSection(
                title: '4 Eligible input credit',
                child: Column(children: [
                  headRow(),
                  heads('All other ITC', (igst: r.itc.igst, cgst: r.itc.cgst, sgst: r.itc.sgst), strong: true, color: AppColors.positive),
                  if (r.ineligibleItc.tax > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.sm),
                      child: Text(
                        'Tax of ${inr(r.ineligibleItc.tax)} on bills from suppliers without a GSTIN is not counted as input credit.',
                        style: context.tt.bodySmall?.copyWith(color: AppColors.warning),
                      ),
                    ),
                ]),
              ),
              ReportSection(
                title: '6.1 Payment of tax',
                child: Column(children: [
                  headRow(),
                  heads('Pay in cash', r.payable, strong: true, color: AppColors.negative),
                  heads('Credit left', r.itcCarryForward),
                ]),
              ),
              const ReportNote(
                  'Input credit is set off in the order the GST law sets: IGST first against IGST, then CGST and SGST; CGST and SGST credit are not used against each other. '
                  'This is a working summary and does not include reverse charge, imports or opening credit.'),
            ],
          );
        },
      );
}

class _NotRegistered extends StatelessWidget {
  const _NotRegistered();

  @override
  Widget build(BuildContext context) => EmptyIllustration(
        icon: Icons.verified_outlined,
        title: 'Add your GSTIN to see GST returns',
        message: 'Enter your GSTIN in the business profile and your GSTR-1 and GSTR-3B figures appear here.',
        action: FilledButton.icon(
          onPressed: () => goSection(context, AppSection.settings),
          icon: const Icon(Icons.settings_rounded),
          label: const Text('Open settings'),
        ),
      );
}

/// Exposed for the reports hub: next GSTR-1 and GSTR-3B due dates.
List<DueDate> gstDueDates([DateTime? now]) {
  final today = dateOnly(now ?? DateTime.now());
  return [nextReturnDue('GSTR-1', 11, today), nextReturnDue('GSTR-3B', 20, today)];
}
