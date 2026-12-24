import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sections.dart';
import '../../core/format.dart';
import '../../core/gst.dart';
import '../../core/indian_states.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/gst_filing.dart';
import '../../data/gst_reports.dart';
import '../../data/insights.dart';
import '../../data/providers.dart';
import '../../data/report_figures.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/period.dart';
import '../nav.dart';
import 'report_kit.dart';

// GST returns: GSTR-1 (outward supplies) and GSTR-3B (summary and tax to pay).
// The figures come from gst_reports.dart; these pages only present them.

String _pos(String code) => code.isEmpty ? '' : '$code-${stateName(code)}';

Gstr1Report _g1(ReportData d, Period p) =>
    buildGstr1(d.books.txns, d.lines, from: p.from, to: p.to, businessState: d.business.stateCode, deleted: d.books.deleted);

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
  List<List<Object?>> hsnRows(String title, HsnTotals hsn) => [
        [title],
        ['HSN/SAC', 'UQC', 'Rate', 'Total quantity', 'Taxable value', 'IGST', 'CGST', 'SGST', 'Total value'],
        for (final e in hsn.entries)
          [
            e.key.$1,
            e.key.$2,
            n2(e.key.$3),
            qtyPlain(e.value.qty),
            n2(e.value.taxable),
            n2(e.value.igst),
            n2(e.value.cgst),
            n2(e.value.sgst),
            n2(e.value.value),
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
    ['Credit notes to unregistered against B2C large invoices'],
    docHead,
    ...docRows(r.cdnur),
    [],
    ['Nil rated / exempt'],
    ['Supply', 'Taxable value'],
    for (final e in r.nil.entries) [e.key.label, n2(e.value)],
    ['Total', n2(r.nilTotal)],
    [],
    ...hsnRows('HSN summary: B2B', r.hsnB2b),
    [],
    ...hsnRows('HSN summary: B2C', r.hsnB2c),
    [],
    ['Documents issued'],
    ['Document', 'From', 'To', 'Total', 'Cancelled', 'Net issued'],
    for (final x in r.series) [x.label, x.firstNumber, x.lastNumber, x.total, x.cancelled, x.net],
  ];
}

/// Banner with the filing due date of the return for the chosen period, and
/// the button that marks it as filed.
class _DueBanner extends ConsumerWidget {
  const _DueBanner({required this.ret, required this.settings, required this.p});
  final GstReturn ret;
  final Map<String, String> settings;
  final Period p;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quarterly = filesQuarterly(settings);
    final months = filingMonths(p.from, p.to, quarterly: quarterly);
    if (months.isEmpty) return _NotOneReturn(quarterly: quarterly);
    final filed = [for (final m in months) ?filedOn(settings, ret, m)];
    final done = filed.length == months.length;
    final due = returnDueDate(ret, months.first, settings);
    final dueText = dueDateText(due.date, either: due.either);
    final today = dateOnly(DateTime.now());
    final left = due.date.difference(today).inDays;
    final ended = p.to.isBefore(today);
    final color = done
        ? AppColors.positive
        : left <= 3
            ? AppColors.negative
            : left <= 7
                ? AppColors.warning
                : AppColors.brand;
    final name = '${ret.label} for ${returnPeriodText(months.first, quarterly: quarterly)}';
    final text = done
        ? '$name is marked as filed on ${dateFmt(filed.last)}.'
        : left < 0
            ? '$name is overdue. It was due $dueText.'
            : due.either
                ? '$name is due $dueText, depending on your state.'
                : left == 0
                    ? '$name is due today.'
                    : '$name is due $dueText, in $left ${left == 1 ? 'day' : 'days'}.';
    Future<void> mark(bool on) => ref.read(settingsRepoProvider).setMany({
          for (final m in months) ret.key(m): on ? today.toIso8601String().substring(0, 10) : '',
        });
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
      child: Row(children: [
        IconBadge(done ? Icons.task_alt_rounded : Icons.event_rounded, color: color),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(text, style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
            if (done || ended)
              TextButton(
                key: const Key('mark-filed'),
                style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 40)),
                onPressed: () => mark(!done),
                child: Text(done ? 'Not filed yet? Undo' : 'I have filed it'),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// Shown when the chosen dates are not those of one return.
class _NotOneReturn extends StatelessWidget {
  const _NotOneReturn({required this.quarterly});
  final bool quarterly;

  @override
  Widget build(BuildContext context) => Panel(
        key: const Key('not-one-return'),
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
        child: Row(children: [
          const IconBadge(Icons.date_range_rounded, color: AppColors.sky),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(
              quarterly
                  ? 'These are totals only. You file every 3 months, so pick a quarter to see one return and its due date.'
                  : 'These are totals only. Pick one month to see one return and its due date.',
              style: context.tt.bodyMedium,
            ),
          ),
        ]),
      );
}

/// Whether the business files monthly or quarterly.
class _QuarterlySwitch extends ConsumerWidget {
  const _QuarterlySwitch(this.settings);
  final Map<String, String> settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Panel(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            key: const Key('gst-quarterly'),
            contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg),
            title: Text('I file every 3 months', style: context.tt.titleSmall),
            subtitle: Text('Turn this on if you chose the quarterly (QRMP) scheme on the GST portal',
                style: context.tt.bodySmall),
            value: filesQuarterly(settings),
            onChanged: (v) => ref.read(settingsRepoProvider).set(quarterlyKey, v ? '1' : '0'),
          ),
        ),
      );
}

/// What to look at before filing GSTR-1: missing details, and whether the
/// sections add up to the invoices.
class _Gstr1Checks extends StatelessWidget {
  const _Gstr1Checks({required this.r, required this.issues});
  final Gstr1Report r;
  final List<GstIssue> issues;

  @override
  Widget build(BuildContext context) {
    Widget line(bool ok, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(ok ? Icons.check_circle_rounded : Icons.error_rounded,
                size: 18, color: ok ? AppColors.positive : AppColors.warning),
            const SizedBox(width: Space.sm),
            Expanded(child: Text(text, style: context.tt.bodyMedium)),
          ]),
        );
    return ReportSection(
      title: 'Check before filing',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        line(
            r.matchesBooks,
            r.matchesBooks
                ? 'The sections add up to your sales for the period: ${inr(r.booksTaxable)} and ${inr(r.booksTax)} GST.'
                : 'The sections come to ${inr(r.total.taxable)} and ${inr(r.total.tax)} GST, but your invoices come to '
                    '${inr(r.booksTaxable)} and ${inr(r.booksTax)} GST. Open and save the invoices of this period again.'),
        if (issues.isEmpty) line(true, 'Every item has an HSN or SAC code, and every GSTIN looks right.'),
        if (r.untaxedCharges.abs() > 0.009)
          line(false,
              'Extra charges of ${inr(r.untaxedCharges)} were billed without GST and are not in this return. '
              'GST usually applies to charges like delivery and packing.'),
        for (final i in issues.take(8))
          ListRow(
            title: '${docNumber(i.txn)} · ${i.txn.partyName.isEmpty ? 'Cash sale' : i.txn.partyName}',
            subtitle: i.problem,
            subtitleLines: MediaQuery.textScalerOf(context).scale(1) > 1.15 ? 3 : 2,
            onTap: () => openTxn(context, i.txn),
          ),
        if (issues.length > 8)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Text('And ${issues.length - 8} more.', style: context.tt.bodySmall),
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

/// GST returns open on last month (or last quarter), the one being filed.
/// When it has no sales or purchases but the current one does, they open on
/// the current one.
PeriodPreset gstOpeningPeriod(ReportData d) {
  bool busy(PeriodPreset preset) {
    final p = Period.of(preset);
    return d.books.txns.any((t) => isActive(t) && typeOf(t).hasItems && inRange(t.date, p.from, p.to));
  }

  final (last, current) = filesQuarterly(d.settings)
      ? (PeriodPreset.lastQuarter, PeriodPreset.thisQuarter)
      : (PeriodPreset.lastMonth, PeriodPreset.thisMonth);
  return !busy(last) && busy(current) ? current : last;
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
          final issues = gstr1Issues(d.books.txns, d.lines, from: p.from, to: p.to);

          ReportTable docTable(List<Gstr1DocRow> rows) => ReportTable(
                columns: const [
                  ReportCol('Party / number', flex: 5),
                  ReportCol('Taxable', flex: 3, numeric: true),
                  ReportCol('Tax', flex: 3, numeric: true),
                ],
                rows: [
                  for (final row in rows)
                    [
                      '${row.txn.partyName}\n${[docNumber(row.txn), dateFmt(row.txn.date), if (row.txn.partyGstin.isNotEmpty) row.txn.partyGstin].join(' · ')}',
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
            ('9B', 'Credit notes', r.cdnr.length + r.cdnur.length, -tx(r.cdnr) - tx(r.cdnur), AppColors.warning),
            ('8', 'Nil rated / exempt', null, r.nilTotal, AppColors.muted),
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
                      _DueBanner(ret: GstReturn.gstr1, settings: d.settings, p: p),
                      _QuarterlySwitch(d.settings),
                      _Gstr1Checks(r: r, issues: issues),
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
                      footer: ['Total', '', inrPlain(total.taxable)],
                    ),
                    after: [
                      if (r.series.isNotEmpty)
                        ReportSection(
                          title: 'Documents issued',
                          subtitle: 'Cancelled counts documents you cancelled or deleted',
                          child: ReportTable(
                            columns: [
                              const ReportCol('Numbers', flex: 5),
                              if (!isPhone(context)) const ReportCol('Total', flex: 2, numeric: true),
                              const ReportCol('Cancelled', flex: 4, numeric: true),
                              const ReportCol('Net', flex: 2, numeric: true),
                            ],
                            rows: [
                              for (final x in r.series)
                                [
                                  '${x.label}\n${x.firstNumber} to ${x.lastNumber}${isPhone(context) ? ' · ${x.total} in all' : ''}',
                                  if (!isPhone(context)) '${x.total}',
                                  '${x.cancelled}',
                                  '${x.net}',
                                ],
                            ],
                          ),
                        ),
                      const ReportNote('Use Export to download every section as CSV or PDF. '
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
                  docTab([...r.cdnr, ...r.cdnur], 'No credit notes to list',
                      note: 'Credit notes to unregistered buyers are taken out of B2C small, unless they are against a B2C large invoice.'),
                  // HSN
                  r.hsnB2b.isEmpty && r.hsnB2c.isEmpty
                      ? const EmptyIllustration(icon: Icons.qr_code_2_rounded, title: 'No outward supplies in this period')
                      : ReportList(
                          top: [
                            const ReportNote('The portal asks for sales to registered (B2B) and other buyers (B2C) separately.'),
                            if (r.hsnB2b.isNotEmpty) ...[
                              const SectionHeader('B2B'),
                              _hsnTable(r.hsnB2b),
                            ],
                            if (r.hsnB2c.isNotEmpty) const SectionHeader('B2C'),
                          ],
                          table: r.hsnB2c.isEmpty ? null : _hsnTable(r.hsnB2c),
                        ),
                ]),
              ),
            ]),
          );
        },
      );
}

ReportTable _hsnTable(HsnTotals hsn) => ReportTable(
      columns: const [
        ReportCol('HSN/SAC', flex: 3),
        ReportCol('Qty', flex: 3, numeric: true),
        ReportCol('Rate', flex: 2, numeric: true),
        ReportCol('Taxable', flex: 3, numeric: true),
        ReportCol('Tax', flex: 3, numeric: true),
      ],
      rows: [
        for (final e in hsn.entries)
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
        inrPlain(hsn.values.map((e) => e.taxable).sum),
        inrPlain(hsn.values.map((e) => e.tax).sum),
      ],
    );

/// Lets the user type the credit brought forward into a month.
Future<void> _editOpeningCredit(BuildContext context, WidgetRef ref, DateTime month, TaxHeads now,
    {required bool typed}) async {
  final fields = [for (final v in [now.igst, now.cgst, now.sgst]) TextEditingController(text: numInput(v))];
  final repo = ref.read(settingsRepoProvider);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Credit brought forward'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Copy the balance of your electronic credit ledger on the GST portal at the start of ${monthYear(month)}. '
              'Later returns bring forward what is left over.'),
          for (final (i, l) in const ['IGST', 'CGST', 'SGST'].indexed)
            Padding(
              padding: const EdgeInsets.only(top: Space.md),
              child: AmountField(controller: fields[i], label: l),
            ),
        ]),
      ),
      actions: [
        if (typed)
          TextButton(
            onPressed: () {
              Navigator.pop(ctx, false);
              repo.set(openingCreditKey(month), '');
            },
            child: const Text('Work it out for me'),
          ),
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
      ],
    ),
  );
  if (ok == true) {
    final v = [for (final f in fields) parseAmount(f.text)];
    await repo.set(openingCreditKey(month), encodeCredit((igst: v[0], cgst: v[1], sgst: v[2])));
  }
}

class Gstr3bScreen extends StatelessWidget {
  const Gstr3bScreen({super.key});

  static Gstr3bReport _build(ReportData d, Period p) {
    final o = _opening(d, p);
    return buildGstr3b(d.books.txns, d.lines,
        from: p.from, to: p.to, businessState: d.business.stateCode, opening: o.credit, openingOutput: o.output);
  }

  static bool _isReturn(ReportData d, Period p) =>
      filingMonths(p.from, p.to, quarterly: filesQuarterly(d.settings)).isNotEmpty;

  static ({TaxHeads credit, TaxHeads output, bool typed, DateTime? since}) _opening(ReportData d, Period p) =>
      !_isReturn(d, p)
          ? (credit: noCredit, output: noCredit, typed: false, since: null)
          : openingCredit(d.settings, p.from, d.books.txns, d.lines, businessState: d.business.stateCode);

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
            // Only one return has tax to pay and credit to carry on.
            if (_isReturn(d, p)) ...[
              ['Credit brought forward', '', n2(r.opening.igst), n2(r.opening.cgst), n2(r.opening.sgst)],
              if (sumHeads(r.openingOutput) > 0)
                ['Negative output tax brought forward', '', n2(r.openingOutput.igst), n2(r.openingOutput.cgst), n2(r.openingOutput.sgst)],
              ['6.1 Tax payable in cash', '', n2(r.payable.igst), n2(r.payable.cgst), n2(r.payable.sgst)],
              ['ITC carried forward', '', n2(r.itcCarryForward.igst), n2(r.itcCarryForward.cgst), n2(r.itcCarryForward.sgst)],
              if (sumHeads(r.outputCarryForward) > 0)
                ['Negative output tax carried forward', '', n2(r.outputCarryForward.igst), n2(r.outputCarryForward.cgst), n2(r.outputCarryForward.sgst)],
            ],
          ];
        },
        builder: (context, d, p) {
          if (!d.business.isGstRegistered) return const _NotRegistered();
          final r = _build(d, p);
          final oneReturn = _isReturn(d, p);
          final cash = oneReturn ? sumHeads(r.payable) : 0.0;
          final carry = sumHeads(r.itcCarryForward);
          final outCarry = sumHeads(r.outputCarryForward);
          final next = filesQuarterly(d.settings) ? 'quarter' : 'month';
          final out = r.outward.tax;
          final opening = _opening(d, p);
          final itc = r.itc.tax + sumHeads(r.opening);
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
                      child: Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(inrPlain(v),
                              style: context.tt.bodyMedium?.copyWith(
                                  fontFeatures: tabular, fontWeight: strong ? FontWeight.w700 : null, color: color)),
                        ),
                      ),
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
              _DueBanner(ret: GstReturn.gstr3b, settings: d.settings, p: p),
              _QuarterlySwitch(d.settings),
              if (oneReturn) HeroCard(
                gradient: cash > 0 ? AppGradients.brand : AppGradients.tint(AppColors.positive),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(cash > 0 ? 'GST to pay in cash' : 'Nothing to pay in cash',
                      style: const TextStyle(color: Color(0xCCFFFFFF), fontWeight: FontWeight.w600)),
                  const SizedBox(height: Space.sm),
                  AnimatedNumber(value: cash, format: inr, builder: (_, v) => MoneyText(v, size: 32, color: Colors.white)),
                  const SizedBox(height: Space.sm),
                  Text(
                    [
                      if (carry > 0) 'Input credit of ${inr(carry)} carries forward to next $next.',
                      if (outCarry > 0) 'Credit notes came to more than sales, so ${inr(outCarry)} comes off next $next\'s output tax.',
                      if (carry <= 0 && outCarry <= 0) 'Output tax after setting off input credit.',
                    ].join(' '),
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
                    if (oneReturn) ('Pay in cash', cash, AppColors.negative),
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
                  if (sumHeads(r.openingOutput) > 0) heads('Less: from before', r.openingOutput),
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
                  if (oneReturn) ...[
                    heads('Brought forward', r.opening),
                    if (opening.since == null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Brought forward is worked out from your books. If the GST portal shows another balance, change it.',
                          key: const Key('credit-from-books'),
                          style: context.tt.bodySmall,
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Consumer(
                        builder: (context, ref, _) => TextButton.icon(
                          key: const Key('opening-credit'),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Change credit brought forward'),
                          onPressed: () => _editOpeningCredit(context, ref, p.from, r.opening, typed: opening.typed),
                        ),
                      ),
                    ),
                  ],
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
              if (oneReturn) ReportSection(
                title: '6.1 Payment of tax',
                child: Column(children: [
                  headRow(),
                  heads('Pay in cash', r.payable, strong: true, color: AppColors.negative),
                  heads('Credit left', r.itcCarryForward),
                  if (outCarry > 0) heads('Output tax below zero', r.outputCarryForward),
                ]),
              ),
              ReportNote([
                'Input credit is set off in the order the GST law sets: IGST credit first, shared between CGST and SGST so you pay the least cash. CGST and SGST credit are not used against each other.',
                if (filesQuarterly(d.settings))
                  'In the quarterly scheme, tax for the first two months of a quarter is paid by the 25th of the next month with form PMT-06. Take off what you have already paid.',
                'This is a working summary and does not include reverse charge or imports.',
              ].join(' ')),
            ],
          );
        },
      );
}

/// Sales and purchases at each GST rate.
class GstByRateReport extends StatelessWidget {
  const GstByRateReport({super.key});

  static List<MapEntry<double, TaxAmounts>> _sorted(Map<double, TaxAmounts> m) => m.entries.sortedBy<num>((e) => e.key);

  static TaxAmounts _sum(Iterable<TaxAmounts> all) {
    final t = TaxAmounts();
    for (final a in all) {
      t.add(1, taxable: a.taxable, igst: a.igst, cgst: a.cgst, sgst: a.sgst);
    }
    return t;
  }

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'GST by rate',
        initialPeriod: PeriodPreset.lastMonth,
        openingPeriod: gstOpeningPeriod,
        csv: (d, p) {
          final r = gstByRate(d.books.txns, d.lines, from: p.from, to: p.to);
          List<Object?> row(String label, TaxAmounts a) =>
              [label, n2(a.taxable), n2(a.igst), n2(a.cgst), n2(a.sgst), n2(a.tax)];
          return [
            for (final (title, m) in [
              ('Sales', r.sales),
              ('Purchases from suppliers with a GSTIN', r.purchases),
              ('Purchases from suppliers without a GSTIN', r.unclaimed),
            ]) ...[
              [title],
              ['Rate', 'Taxable value', 'IGST', 'CGST', 'SGST', 'Total GST'],
              for (final e in _sorted(m)) row(rateLabel(e.key), e.value),
              row('Total', _sum(m.values)),
              [],
            ],
          ];
        },
        builder: (context, d, p) {
          if (!d.business.isGstRegistered) return const _NotRegistered();
          final r = gstByRate(d.books.txns, d.lines, from: p.from, to: p.to);
          if (r.sales.isEmpty && r.purchases.isEmpty && r.unclaimed.isEmpty) {
            return const EmptyIllustration(
                icon: Icons.percent_rounded, title: 'No sales or purchases in this period', message: 'Pick another period above.');
          }
          Widget table(Map<double, TaxAmounts> m) {
            final total = _sum(m.values);
            return ReportTable(
              columns: const [
                ReportCol('Rate', flex: 2),
                ReportCol('Taxable', flex: 3, numeric: true),
                ReportCol('GST', flex: 3, numeric: true),
              ],
              rows: [
                for (final e in _sorted(m)) [rateLabel(e.key), inrPlain(e.value.taxable), inrPlain(e.value.tax)],
              ],
              footer: ['Total', inrPlain(total.taxable), inrPlain(total.tax)],
            );
          }

          return ReportList(top: [
            StatStrip([
              ('GST on sales', _sum(r.sales.values).tax, AppColors.brand),
              ('GST you can claim', _sum(r.purchases.values).tax, AppColors.positive),
            ]),
            if (r.sales.isNotEmpty) ...[const SectionHeader('Sales', subtitle: 'Less credit notes'), table(r.sales)],
            if (r.purchases.isNotEmpty) ...[
              const SectionHeader('Purchases', subtitle: 'From suppliers with a GSTIN, less debit notes'),
              table(r.purchases),
            ],
            if (r.unclaimed.isNotEmpty) ...[
              const SectionHeader('Purchases you can\'t claim GST on', subtitle: 'The supplier has no GSTIN'),
              table(r.unclaimed),
            ],
            const ReportNote('Export it for IGST, CGST and SGST at each rate.'),
          ]);
        },
      );
}

/// Purchases with GST, supplier by supplier, to tick off against GSTR-2B.
class PurchaseGstReport extends StatefulWidget {
  const PurchaseGstReport({super.key});

  @override
  State<PurchaseGstReport> createState() => _PurchaseGstReportState();
}

class _PurchaseGstReportState extends State<PurchaseGstReport> {
  bool _byBill = false;

  /// The supplier's own bill number, which is the one GSTR-2B shows.
  static String _billNo(Txn t) => t.refNo.trim();

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'Purchase GST by supplier',
        initialPeriod: PeriodPreset.lastMonth,
        openingPeriod: gstOpeningPeriod,
        csv: (d, p) {
          final all = purchaseGstBySupplier(d.books.txns, from: p.from, to: p.to);
          double total(double Function(TaxAmounts) of) => all.map((s) => of(s.total)).sum;
          return [
            ['GSTIN', 'Supplier', 'Supplier bill no.', 'Our number', 'Type', 'Date', 'Bill value', 'Taxable value', 'IGST', 'CGST', 'SGST'],
            for (final s in all)
              for (final t in s.docs)
                [
                  s.gstin,
                  t.partyName,
                  _billNo(t),
                  docNumber(t),
                  typeOf(t).shortLabel,
                  dateShort(t.date),
                  for (final v in [t.total, t.taxable, t.igst, t.cgst, t.sgst]) n2(gstSign(t) * v),
                ],
            [
              'Total', '', '', '', '', '',
              n2(all.expand((s) => s.docs).map((t) => gstSign(t) * t.total).sum),
              n2(total((a) => a.taxable)),
              n2(total((a) => a.igst)),
              n2(total((a) => a.cgst)),
              n2(total((a) => a.sgst)),
            ],
          ];
        },
        builder: (context, d, p) {
          if (!d.business.isGstRegistered) return const _NotRegistered();
          final all = purchaseGstBySupplier(d.books.txns, from: p.from, to: p.to);
          if (all.isEmpty) {
            return const EmptyIllustration(
              icon: Icons.fact_check_outlined,
              title: 'No purchases with GST in this period',
              message: 'Bills from suppliers with a GSTIN show here.',
            );
          }
          final docs = all.expand((s) => s.docs).toList();
          final taxable = all.map((s) => s.total.taxable).sum, tax = all.map((s) => s.total.tax).sum;
          final noNumber = docs.where((t) => _billNo(t).isEmpty).length;
          return ReportList(
            top: [
              StatStrip([
                ('GST to match', tax, AppColors.positive),
                ('Bills', '${docs.length}', null),
              ]),
              const ReportNote('Compare each supplier with your GSTR-2B on the GST portal. If a bill is missing there, '
                  'ask the supplier to file it, or you can\'t claim its GST.'),
              if (noNumber > 0)
                ReportNote('$noNumber ${noNumber == 1 ? 'bill has' : 'bills have'} no supplier bill number. '
                    'GSTR-2B lists bills by that number.'),
              FilterChipBar<bool>(
                options: [
                  FilterOption(false, 'By supplier', count: all.length),
                  FilterOption(true, 'Every bill', count: docs.length),
                ],
                selected: _byBill,
                onSelected: (v) => setState(() => _byBill = v),
              ),
            ],
            table: ReportTable(
              columns: const [
                ReportCol('Supplier', flex: 5),
                ReportCol('Taxable', flex: 3, numeric: true),
                ReportCol('GST', flex: 3, numeric: true),
              ],
              rows: _byBill
                  ? [
                      for (final t in docs)
                        [
                          '${t.partyName}\n${[
                            _billNo(t).isEmpty ? '${docNumber(t)} (no supplier number)' : _billNo(t),
                            dateFmt(t.date),
                          ].join(' · ')}',
                          inrPlain(gstSign(t) * t.taxable),
                          inrPlain(gstSign(t) * (t.igst + t.cgst + t.sgst)),
                        ],
                    ]
                  : [
                      for (final s in all)
                        [
                          '${s.name}\n${s.gstin} · ${s.docs.length} ${s.docs.length == 1 ? 'bill' : 'bills'}',
                          inrPlain(s.total.taxable),
                          inrPlain(s.total.tax),
                        ],
                    ],
              footer: ['Total', inrPlain(taxable), inrPlain(tax)],
              onTap: (i) {
                if (_byBill) {
                  openTxn(context, docs[i]);
                } else if (all[i].docs.first.partyId case final id?) {
                  openParty(context, id);
                }
              },
            ),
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
List<DueDate> gstDueDates(Map<String, String> settings, List<Txn> txns, [DateTime? now]) {
  final today = dateOnly(now ?? DateTime.now());
  return [for (final r in GstReturn.values) nextReturnDue(r, today, settings: settings, txns: txns)];
}
