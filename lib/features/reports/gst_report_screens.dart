import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../core/indian_states.dart';
import '../../data/books.dart';
import '../../data/gst_reports.dart';
import '../../widgets/common.dart';
import '../../widgets/period.dart';
import '../nav.dart';
import 'report_kit.dart';

const _kvPad = EdgeInsets.symmetric(horizontal: 16, vertical: 4);

String _pos(String code) => code.isEmpty ? '' : '$code-${stateName(code)}';

Gstr1Report _g1(ReportData d, Period p) =>
    buildGstr1(d.books.txns, d.lines, from: p.from, to: p.to, businessState: d.business.stateCode);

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

class Gstr1Screen extends StatelessWidget {
  const Gstr1Screen({super.key});

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'GSTR-1',
        initialPeriod: PeriodPreset.lastMonth,
        csv: (d, p) => gstr1Csv(_g1(d, p)),
        builder: (context, d, p) {
          if (!d.business.isGstRegistered) return const _NotRegistered();
          final r = _g1(d, p);
          final total = r.total;
          Widget docTable(List<Gstr1DocRow> rows, String empty) => rows.isEmpty
              ? Padding(padding: const EdgeInsets.all(16), child: Text(empty))
              : ReportTable(
                  columns: const [
                    ReportCol('Party / number', flex: 5),
                    ReportCol('Taxable', flex: 3, numeric: true),
                    ReportCol('Tax', flex: 3, numeric: true),
                  ],
                  rows: [
                    for (final row in rows)
                      [
                        '${row.txn.partyName}\n${docNumber(row.txn)} · ${dateShort(row.txn.date)}',
                        inrPlain(row.byRate.values.map((a) => a.taxable).sum),
                        inrPlain(row.byRate.values.map((a) => a.tax).sum),
                      ],
                  ],
                  onTap: (i) => openTxn(context, rows[i].txn),
                );
          return DefaultTabController(
            length: 5,
            child: Column(
              children: [
                const TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [Tab(text: 'Summary'), Tab(text: 'B2B'), Tab(text: 'B2C'), Tab(text: 'Notes'), Tab(text: 'HSN')],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      ListView(
                        children: [
                          StatStrip([('Taxable value', total.taxable, null), ('Total tax', total.tax, null)]),
                          ReportTable(
                            columns: const [
                              ReportCol('Section', flex: 4),
                              ReportCol('Docs', flex: 2, numeric: true),
                              ReportCol('Taxable', flex: 3, numeric: true),
                              ReportCol('Tax', flex: 3, numeric: true),
                            ],
                            rows: [
                              _summaryRow('4A B2B', r.b2b),
                              _summaryRow('5A B2C large', r.b2cl),
                              [
                                '7 B2C small',
                                '',
                                inrPlain(r.b2cs.values.map((a) => a.taxable).sum),
                                inrPlain(r.b2cs.values.map((a) => a.tax).sum)
                              ],
                              _summaryRow('9B Credit/debit notes', r.cdnr),
                              ['8 Nil rated', '', inrPlain(r.nilRated.taxable), '0.00'],
                            ],
                          ),
                          const SizedBox(height: 12),
                          KeyValueRow('IGST', inr(total.igst), padding: _kvPad),
                          KeyValueRow('CGST', inr(total.cgst), padding: _kvPad),
                          KeyValueRow('SGST/UTGST', inr(total.sgst), padding: _kvPad),
                          KeyValueRow('Documents issued (13)', '${r.docCount}', padding: _kvPad),
                          const _Note(
                              'Use Export to download every section as CSV. Check the figures against your books before filing on the GST portal.'),
                        ],
                      ),
                      ListView(children: [docTable(r.b2b, 'No B2B invoices in this period.')]),
                      ListView(
                        children: [
                          const SectionTitle('B2C large (inter-state, above ₹1,00,000)'),
                          docTable(r.b2cl, 'None in this period.'),
                          const SectionTitle('B2C small by place of supply and rate'),
                          if (r.b2cs.isEmpty)
                            const Padding(padding: EdgeInsets.all(16), child: Text('None in this period.'))
                          else
                            ReportTable(
                              columns: const [
                                ReportCol('Place of supply', flex: 5),
                                ReportCol('Rate', flex: 2, numeric: true),
                                ReportCol('Taxable', flex: 3, numeric: true),
                                ReportCol('Tax', flex: 3, numeric: true),
                              ],
                              rows: [
                                for (final e in r.b2cs.entries)
                                  [_pos(e.key.$1), rateLabel(e.key.$2), inrPlain(e.value.taxable), inrPlain(e.value.tax)],
                              ],
                            ),
                        ],
                      ),
                      ListView(children: [docTable(r.cdnr, 'No credit or debit notes to registered parties.')]),
                      ListView(
                        children: [
                          if (r.hsn.isEmpty)
                            const Padding(padding: EdgeInsets.all(16), child: Text('No outward supplies in this period.'))
                          else
                            ReportTable(
                              columns: const [
                                ReportCol('HSN/SAC', flex: 3),
                                ReportCol('Qty', flex: 3, numeric: true),
                                ReportCol('Rate', flex: 2, numeric: true),
                                ReportCol('Taxable', flex: 3, numeric: true),
                                ReportCol('Tax', flex: 3, numeric: true),
                              ],
                              rows: [
                                for (final e in r.hsn.entries)
                                  [
                                    e.key.$1.isEmpty ? '(none)' : e.key.$1,
                                    '${qtyFmt(e.value.qty)} ${e.key.$2}',
                                    rateLabel(e.key.$3),
                                    inrPlain(e.value.taxable),
                                    inrPlain(e.value.tax),
                                  ],
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );

  static List<String> _summaryRow(String label, List<Gstr1DocRow> rows) => [
        label,
        '${rows.length}',
        inrPlain(rows.expand((r) => r.byRate.values).map((a) => a.taxable).sum),
        inrPlain(rows.expand((r) => r.byRate.values).map((a) => a.tax).sum),
      ];
}

class Gstr3bScreen extends StatelessWidget {
  const Gstr3bScreen({super.key});

  static Gstr3bReport _build(ReportData d, Period p) =>
      buildGstr3b(d.books.txns, d.lines, from: p.from, to: p.to, businessState: d.business.stateCode);

  @override
  Widget build(BuildContext context) => ReportPage(
        title: 'GSTR-3B',
        initialPeriod: PeriodPreset.lastMonth,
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
          const cols = [
            ReportCol('Head', flex: 3),
            ReportCol('IGST', flex: 3, numeric: true),
            ReportCol('CGST', flex: 3, numeric: true),
            ReportCol('SGST', flex: 3, numeric: true),
          ];
          final cash = r.payable.igst + r.payable.cgst + r.payable.sgst;
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              StatStrip([
                ('Output tax', r.outward.tax, null),
                ('Input credit', r.itc.tax, null),
                ('Pay in cash', cash, null),
              ]),
              const SectionTitle('3.1 Outward supplies'),
              KeyValueRow('(a) Taxable value', inr(r.outward.taxable), padding: _kvPad),
              KeyValueRow('(c) Nil rated / exempt', inr(r.nilExempt.taxable), padding: _kvPad),
              ReportTable(columns: cols, rows: [
                ['Output tax', inrPlain(r.outward.igst), inrPlain(r.outward.cgst), inrPlain(r.outward.sgst)],
              ]),
              if (r.interStateUnregistered.isNotEmpty) ...[
                const SectionTitle('3.2 Inter-state supplies to unregistered persons'),
                ReportTable(
                  columns: const [ReportCol('Place of supply', flex: 5), ReportCol('Taxable', flex: 3, numeric: true), ReportCol('IGST', flex: 3, numeric: true)],
                  rows: [
                    for (final e in r.interStateUnregistered.entries)
                      [_pos(e.key), inrPlain(e.value.taxable), inrPlain(e.value.igst)],
                  ],
                ),
              ],
              const SectionTitle('4 Eligible ITC'),
              ReportTable(columns: cols, rows: [
                ['All other ITC', inrPlain(r.itc.igst), inrPlain(r.itc.cgst), inrPlain(r.itc.sgst)],
              ]),
              if (r.ineligibleItc.tax > 0)
                _Note('Tax of ${inr(r.ineligibleItc.tax)} on bills from suppliers without a GSTIN is not counted as input credit.'),
              const SectionTitle('6.1 Payment of tax'),
              ReportTable(columns: cols, rows: [
                ['Pay in cash', inrPlain(r.payable.igst), inrPlain(r.payable.cgst), inrPlain(r.payable.sgst)],
                ['Credit left', inrPlain(r.itcCarryForward.igst), inrPlain(r.itcCarryForward.cgst), inrPlain(r.itcCarryForward.sgst)],
              ]),
              const _Note(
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
  Widget build(BuildContext context) => const EmptyState(
        icon: Icons.verified_outlined,
        title: 'Add your GSTIN to see GST returns',
        message: 'Open Settings, then Business profile, and enter your GSTIN.',
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(text, style: Theme.of(context).textTheme.bodySmall),
      );
}
