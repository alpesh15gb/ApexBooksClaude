import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/business.dart';
import '../../data/db.dart';
import '../../data/gst_filing.dart';
import '../../data/item_costs.dart';
import '../../data/providers.dart';
import '../../pdf/pdf_actions.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/period.dart';
import 'report_pdf.dart';
import 'reports_screen.dart' show ReportDef, reportCatalog;

/// Everything a report needs, loaded together.
class ReportData {
  ReportData(this.books, this.lines, this.business, [this.settings = const {}, this.adjustments = const []]);
  final BooksSnapshot books;
  final List<TxnLine> lines;
  final BusinessProfile business;
  final Map<String, String> settings;

  /// Stock changes made by hand.
  final List<StockAdjustment> adjustments;

  /// What the goods cost, from the bills they came on.
  late final ItemCosts costs = costsUntil(null);

  /// The same at the end of [day].
  ItemCosts costsUntil(DateTime? day) => ItemCosts.fromBooks(books.txns, lines, books.allItems,
      registered: business.isGstRegistered, adjustments: adjustments, until: day);
}

final reportDataProvider = FutureProvider<ReportData>((ref) async => ReportData(
      await ref.watch(snapshotProvider.future),
      await ref.watch(allLinesProvider.future),
      await ref.watch(businessProvider.future),
      await ref.watch(settingsMapProvider.future),
      await ref.watch(stockAdjustmentsProvider.future),
    ));

/// Standard report page: title with the period underneath, period chips,
/// and an Export menu (CSV and PDF built from the same rows).
///
/// [builder] returns the report body; use [ReportList] for the usual
/// scrolling layout.
class ReportPage extends ConsumerStatefulWidget {
  const ReportPage({
    super.key,
    required this.title,
    required this.builder,
    this.csv,
    this.usePeriod = true,
    this.initialPeriod = PeriodPreset.thisMonth,
    this.openingPeriod,
    this.asOn,
    this.onAsOn,
  });

  final String title;
  final bool usePeriod;
  final PeriodPreset initialPeriod;

  /// Date of a report without a period; today when null. With [onAsOn] the
  /// user can pick another one.
  final DateTime? asOn;
  final ValueChanged<DateTime>? onAsOn;

  /// Picks the first period shown once the books are loaded, in place of
  /// [initialPeriod]. Asked again when the business changes how often it
  /// files GST returns.
  final PeriodPreset Function(ReportData data)? openingPeriod;
  final Widget Function(BuildContext context, ReportData data, Period period) builder;

  /// Rows (first row = header) to export as CSV or PDF.
  final List<List<Object?>> Function(ReportData data, Period period)? csv;

  @override
  ConsumerState<ReportPage> createState() => _ReportPageState();
}

enum _Export { csv, pdf }

class _ReportPageState extends ConsumerState<ReportPage> {
  late Period _period = Period.of(widget.initialPeriod);
  bool? _openedFor;

  DateTime get _asOn => widget.asOn ?? DateTime.now();

  Future<void> _pickAsOn() async {
    final d = await showDatePicker(
        context: context, initialDate: _asOn, firstDate: DateTime(2015), lastDate: DateTime.now());
    if (d != null) widget.onAsOn!(d);
  }

  String get _fileBase =>
      '${widget.title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}'
      '${widget.usePeriod ? '_${_stamp(_period.from)}_${_stamp(_period.to)}' : widget.asOn == null ? '' : '_${_stamp(_asOn)}'}';

  Future<void> _export(ReportData data, _Export kind) async {
    final rows = widget.csv!(data, _period);
    try {
      if (kind == _Export.csv) {
        await shareTextFile('$_fileBase.csv', toCsv(rows));
      } else {
        final bytes = await buildReportPdf(
          business: data.business,
          title: widget.title,
          period: widget.usePeriod ? '${_period.label}: ${_period.rangeText}' : 'As on ${dateFmt(_asOn)}',
          rows: rows,
          fonts: await loadPdfFonts(),
        );
        await deliverFile(bytes, '$_fileBase.pdf', 'application/pdf');
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Could not export: $e');
    }
  }

  static String _stamp(DateTime d) =>
      '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickPeriod() async {
    final picked = await showChoiceSheet<PeriodPreset>(
      context,
      title: 'Period',
      selected: _period.preset,
      options: [
        for (final p in PeriodChips._presets)
          ChoiceOption(
            p,
            PeriodChips._short(p),
            subtitle: switch (p) {
              PeriodPreset.custom => 'Pick a start and end date',
              PeriodPreset.month => 'Any month of any year',
              _ => Period.of(p).rangeText,
            },
            icon: p == PeriodPreset.custom ? Icons.date_range_rounded : null,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    final period = await resolvePeriod(context, picked, _period);
    if (period != null && mounted) setState(() => _period = period);
  }

  void _share(ReportData data) => showActionSheet(context, title: 'Share ${widget.title}', actions: [
        SheetAction(Icons.picture_as_pdf_outlined, 'Share PDF', () => _export(data, _Export.pdf)),
        SheetAction(Icons.table_view_outlined, 'Share CSV', () => _export(data, _Export.csv)),
      ]);

  /// Phones: plain title, Share in the app bar, and the period as one row
  /// that opens a choice sheet instead of a strip of chips.
  Widget _phone(BuildContext context, AsyncValue<ReportData> data) => Scaffold(
        appBar: AppBar(
          titleSpacing: Navigator.of(context).canPop() ? 0 : kPhonePad,
          title: Text(widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          actions: [
            if (widget.csv != null && data.value != null)
              IconButton(
                key: const Key('report-share'),
                tooltip: 'Share',
                icon: const Icon(Icons.ios_share_rounded),
                onPressed: () => _share(data.value!),
              ),
            const SizedBox(width: Space.xs),
          ],
        ),
        body: Column(children: [
          if (widget.usePeriod)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: Material(
                color: context.panel,
                child: FieldTile(
                  key: const Key('report-period'),
                  label: 'Period',
                  value: _period.preset == PeriodPreset.month ? _period.label : PeriodChips._short(_period.preset),
                  caption: _period.rangeText,
                  icon: Icons.expand_more_rounded,
                  leading: Icon(Icons.calendar_month_rounded, color: context.cs.primary),
                  onTap: _pickPeriod,
                ),
              ),
            )
          else if (widget.onAsOn != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: Material(
                color: context.panel,
                child: FieldTile(
                  key: const Key('report-as-on'),
                  label: 'Date',
                  value: dateFmt(_asOn),
                  icon: Icons.expand_more_rounded,
                  leading: Icon(Icons.calendar_month_rounded, color: context.cs.primary),
                  onTap: _pickAsOn,
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.sm),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('As on ${dateFmt(_asOn)}', style: context.tt.bodySmall),
              ),
            ),
          Expanded(child: AsyncBody(value: data, builder: (d) => widget.builder(context, d, _period))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(reportDataProvider);
    if (widget.openingPeriod != null && data.value != null) {
      final quarterly = filesQuarterly(data.value!.settings);
      if (_openedFor != quarterly) _period = Period.of(widget.openingPeriod!(data.value!));
      _openedFor = quarterly;
    }
    if (isPhone(context)) return _phone(context, data);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: Navigator.of(context).canPop() ? 0 : Space.lg,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ReportSwitcher(title: widget.title),
            Text(widget.usePeriod ? _period.rangeText : 'As on ${dateFmt(_asOn)}',
                style: context.tt.bodySmall),
          ],
        ),
        actions: [
          if (widget.onAsOn != null)
            TextButton.icon(
              key: const Key('report-as-on'),
              onPressed: _pickAsOn,
              icon: const Icon(Icons.calendar_month_rounded, size: 18),
              label: const Text('Change date'),
            ),
          if (widget.csv != null && data.value != null)
            PopupMenuButton<_Export>(
              tooltip: 'Export',
              onSelected: (k) => _export(data.value!, k),
              itemBuilder: (_) => const [
                PopupMenuItem(
                    value: _Export.pdf,
                    child: ListTile(leading: Icon(Icons.picture_as_pdf_outlined), title: Text('Export PDF'))),
                PopupMenuItem(
                    value: _Export.csv,
                    child: ListTile(leading: Icon(Icons.table_view_outlined), title: Text('Export CSV'))),
              ],
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: Space.sm),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: context.panel,
                  borderRadius: BorderRadius.circular(Radii.pill),
                  border: Border.all(color: context.line),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.ios_share_rounded, size: 16, color: context.cs.primary),
                  const SizedBox(width: 6),
                  Text('Export', style: context.tt.labelMedium),
                ]),
              ),
            ),
          const SizedBox(width: Space.sm),
        ],
      ),
      body: Column(
        children: [
          if (widget.usePeriod)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, Space.xs, 0, Space.md),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: PeriodChips(period: _period, onChanged: (p) => setState(() => _period = p)),
                ),
              ),
            ),
          Expanded(
            child: AsyncBody(
              value: data,
              builder: (d) => widget.builder(context, d, _period),
            ),
          ),
        ],
      ),
    );
  }
}

/// The report's name; a click lists the other reports, to go straight from
/// one to the next.
class ReportSwitcher extends StatelessWidget {
  const ReportSwitcher({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final name = Text(title, style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w700));
    final nav = Navigator.of(context);
    if (!nav.canPop()) return name;
    final groups = {for (final r in reportCatalog) r.group};
    return PopupMenuButton<ReportDef>(
      key: const Key('report-switch'),
      tooltip: 'Other reports',
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(minWidth: 280, maxHeight: 520),
      onSelected: (r) {
        nav.pop();
        r.open(nav.context);
      },
      itemBuilder: (context) => [
        for (final g in groups) ...[
          PopupMenuItem(
            enabled: false,
            height: 32,
            child: Text(g, style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
          ),
          for (final r in reportCatalog.where((r) => r.group == g))
            PopupMenuItem(
              value: r,
              height: 40,
              child: Row(children: [
                Icon(r.icon, size: 18, color: r.color),
                const SizedBox(width: Space.md),
                Text(r.title,
                    style: context.tt.bodyMedium
                        ?.copyWith(fontWeight: r.title == title ? FontWeight.w800 : FontWeight.w500)),
              ]),
            ),
        ],
      ],
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: name),
        const Icon(Icons.arrow_drop_down_rounded),
      ]),
    );
  }
}

/// Period presets as chips, with a custom date range at the end.
class PeriodChips extends StatelessWidget {
  const PeriodChips({super.key, required this.period, required this.onChanged});
  final Period period;
  final ValueChanged<Period> onChanged;

  static const _presets = [
    PeriodPreset.thisMonth,
    PeriodPreset.lastMonth,
    PeriodPreset.month,
    PeriodPreset.thisQuarter,
    PeriodPreset.lastQuarter,
    PeriodPreset.thisFy,
    PeriodPreset.lastFy,
    PeriodPreset.today,
    PeriodPreset.custom,
  ];

  static String _short(PeriodPreset p) => switch (p) {
        PeriodPreset.thisFy => 'This FY',
        PeriodPreset.lastFy => 'Last FY',
        _ => presetName(p),
      };

  Future<void> _choose(BuildContext context, PeriodPreset p) async {
    final picked = await resolvePeriod(context, p, period);
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg),
        child: FilterChipBar<PeriodPreset>(
          options: [
            for (final p in _presets)
              FilterOption(p, p == PeriodPreset.month && p == period.preset ? period.label : _short(p),
                  icon: p == PeriodPreset.custom || p == PeriodPreset.month ? Icons.date_range_rounded : null),
          ],
          selected: period.preset,
          onSelected: (p) => _choose(context, p),
        ),
      );
}

/// Scrolling report body, centred on wide windows. Pass [table] to show a
/// table whose header stays pinned while its rows scroll.
class ReportList extends StatelessWidget {
  const ReportList({super.key, this.top = const [], this.table, this.after = const []});
  final List<Widget> top;
  final ReportTable? table;

  /// Widgets after the table.
  final List<Widget> after;

  @override
  Widget build(BuildContext context) {
    const pad = EdgeInsets.symmetric(horizontal: Space.lg);
    Widget box(Widget w) => SliverPadding(padding: pad, sliver: SliverToBoxAdapter(child: w));
    final view = CustomScrollView(
      slivers: [
        for (final c in top) box(Padding(padding: const EdgeInsets.only(bottom: Space.md), child: c)),
        if (table != null && table!.scrollsSideways(context)) box(table!),
        if (table != null && !table!.scrollsSideways(context)) SliverPadding(padding: pad, sliver: table!.sliver(context)),
        for (final c in after) box(Padding(padding: const EdgeInsets.only(top: Space.md), child: c)),
        const SliverToBoxAdapter(child: SizedBox(height: Space.xxxl + 40)),
      ],
    );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1100), child: view),
    );
  }
}

/// Row of headline numbers.
class StatStrip extends StatelessWidget {
  const StatStrip(this.stats, {super.key});

  /// Label, figure and colour. A number is an amount of money; a count is
  /// passed as text ('12').
  final List<(String, Object, Color?)> stats;

  static String _show(Object v) => v is num ? inr(v) : '$v';

  @override
  Widget build(BuildContext context) {
    if (isPhone(context)) {
      // Phones: one card of label / amount lines instead of a grid of tiles.
      return Panel(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: Column(children: [
          for (final s in stats)
            AmountLine(
              s.$1,
              _show(s.$2),
              color: s.$3,
              trailing: s.$3 == null
                  ? null
                  : Text(_show(s.$2),
                      style: context.tt.bodyMedium?.copyWith(
                          fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: tabular, color: s.$3)),
            ),
        ]),
      );
    }
    return _grid(context);
  }

  Widget _grid(BuildContext context) => AutoGrid(
        minItemWidth: 150,
        maxColumns: stats.length.clamp(1, 4),
        spacing: Space.md,
        children: [
          for (final s in stats)
            Panel(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  if (s.$3 != null) ...[
                    Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: s.$3, borderRadius: BorderRadius.circular(2))),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(s.$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.labelMedium?.copyWith(color: context.cs.onSurfaceVariant)),
                  ),
                ]),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: MoneyText(_show(s.$2), size: 20, color: s.$3 ?? context.cs.onSurface),
                ),
              ]),
            ),
        ],
      );
}

/// A titled panel for a chart or a block of figures.
class ReportSection extends StatelessWidget {
  const ReportSection({super.key, required this.title, this.subtitle, this.trailing, required this.child});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                if (subtitle != null)
                  Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle!, style: context.tt.bodySmall)),
              ]),
            ),
            ?trailing,
          ]),
          const SizedBox(height: Space.lg),
          child,
        ]),
      );
}

/// Small explanatory note under a report.
class ReportNote extends StatelessWidget {
  const ReportNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xs),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline_rounded, size: 16, color: context.cs.onSurfaceVariant),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(text, style: context.tt.bodySmall?.copyWith(height: 1.45))),
        ]),
      );
}

/// Label on the left, amount on the right; used in statements.
class StatementRow extends StatelessWidget {
  const StatementRow(this.label, this.value,
      {super.key, this.strong = false, this.minus = false, this.color, this.indent = false});
  final String label;
  final double value;
  final bool strong;
  final bool minus;
  final Color? color;
  final bool indent;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(indent ? Space.lg : 0, 7, 0, 7),
        child: Row(children: [
          Expanded(
            child: Text(label,
                style: strong
                    ? context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)
                    : context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
          ),
          Text('${minus ? '− ' : ''}${inr(value)}',
              style: (strong ? context.tt.titleSmall : context.tt.bodyMedium)?.copyWith(
                  fontWeight: strong ? FontWeight.w800 : FontWeight.w600, fontFeatures: tabular, color: color)),
        ]),
      );
}

class ReportCol {
  const ReportCol(this.label, {this.flex = 2, this.numeric = false});
  final String label;
  final int flex;
  final bool numeric;
}

/// A clean table: tinted header, hairline rows, bold totals. Use it as a
/// normal widget inside a report, or through [ReportList.table] to keep the
/// header pinned while the rows scroll. A first-column cell with a line break
/// shows its second line smaller (e.g. "Party\nINV-12 · 02/12/2026").
class ReportTable extends StatelessWidget {
  const ReportTable({super.key, required this.columns, required this.rows, this.footer, this.onTap});
  final List<ReportCol> columns;
  final List<List<String>> rows;
  final List<String>? footer;
  final void Function(int index)? onTap;

  static const _radius = Radius.circular(Radii.lg);
  static const headerHeight = 38.0;

  Widget _line(BuildContext context, List<String> cells, {bool head = false, bool foot = false}) {
    final base = head
        ? context.tt.labelSmall?.copyWith(
            fontWeight: FontWeight.w600, color: context.cs.onSurfaceVariant)
        : context.tt.bodyMedium?.copyWith(
            fontSize: 13,
            fontWeight: foot ? FontWeight.w800 : FontWeight.w500,
            fontFeatures: tabular,
            height: 1.35);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < columns.length; i++)
          Expanded(
            flex: columns[i].flex,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _cell(cells.length > i ? cells[i] : '', base, columns[i].numeric, head, i == 0),
            ),
          ),
      ],
    );
  }

  Widget _cell(String s, TextStyle? base, bool numeric, bool head, bool first) {
    final text = s;
    if (!head && first && text.contains('\n')) {
      final parts = text.split('\n');
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(parts.first, style: base?.copyWith(fontWeight: FontWeight.w600)),
        Text(parts.skip(1).join(' '),
            style: base?.copyWith(fontSize: 11.5, color: base.color?.withValues(alpha: 0.6))),
      ]);
    }
    // An amount is never broken over two lines; it shrinks to fit instead.
    if (!head && numeric && !text.contains(' ')) {
      return Align(
        alignment: Alignment.centerRight,
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(text, style: base)),
      );
    }
    return Text(text,
        textAlign: numeric ? TextAlign.right : TextAlign.left,
        maxLines: head ? 1 : null,
        overflow: head ? TextOverflow.ellipsis : null,
        style: base);
  }

  Widget _header(BuildContext context) => Container(
        height: headerHeight,
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: context.isDark ? AppColors.surfaceDark2 : const Color(0xFFF3F4F8),
          borderRadius: const BorderRadius.vertical(top: _radius),
          border: Border(bottom: BorderSide(color: context.line)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: Space.md),
        child: _line(context, [for (final c in columns) c.label], head: true),
      );

  Widget _row(BuildContext context, int r) => Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap == null ? null : () => onTap!(r),
          child: Container(
            decoration: BoxDecoration(
                border: r == rows.length - 1 && footer == null
                    ? null
                    : Border(bottom: BorderSide(color: context.line))),
            padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 11),
            child: _line(context, rows[r]),
          ),
        ),
      );

  Widget _footer(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: context.cs.primary.withValues(alpha: context.isDark ? 0.14 : 0.06),
          borderRadius: const BorderRadius.vertical(bottom: _radius),
        ),
        padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 12),
        child: _line(context, footer!, foot: true),
      );

  /// Width a column needs per unit of flex before a phone table scrolls.
  static const _phoneFlexWidth = 46.0;

  double get _minWidth => columns.fold<int>(0, (a, c) => a + c.flex) * _phoneFlexWidth;

  /// True on phones for tables with more than three columns: they keep their
  /// columns readable and scroll sideways inside the card.
  bool scrollsSideways(BuildContext context) => isPhone(context) && columns.length > 3;

  Widget _body(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _header(context),
        for (var r = 0; r < rows.length; r++) _row(context, r),
        if (footer != null) _footer(context),
      ]);

  @override
  Widget build(BuildContext context) {
    if (!scrollsSideways(context)) return Panel(padding: EdgeInsets.zero, child: _body(context));
    return Panel(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(builder: (context, box) {
        final width = math.max(box.maxWidth, _minWidth);
        if (width <= box.maxWidth) return _body(context);
        return ClipRRect(
          borderRadius: const BorderRadius.all(_radius),
          child: SingleChildScrollView(
            key: const Key('report-table-scroll'),
            scrollDirection: Axis.horizontal,
            child: SizedBox(width: width, child: _body(context)),
          ),
        );
      }),
    );
  }

  /// The table as slivers with a pinned header.
  Widget sliver(BuildContext context) => DecoratedSliver(
        decoration: BoxDecoration(
          color: context.panel,
          borderRadius: const BorderRadius.all(_radius),
          border: Border.all(color: context.line),
        ),
        sliver: SliverMainAxisGroup(slivers: [
          SliverPersistentHeader(pinned: true, delegate: _HeaderDelegate(_header(context), headerHeight)),
          SliverList.builder(itemCount: rows.length, itemBuilder: (context, r) => _row(context, r)),
          if (footer != null) SliverToBoxAdapter(child: _footer(context)),
        ]),
      );
}

class _HeaderDelegate extends SliverPersistentHeaderDelegate {
  _HeaderDelegate(this.child, this.height);
  final Widget child;
  final double height;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => child;

  @override
  bool shouldRebuild(covariant _HeaderDelegate old) => true;
}

String n2(double v) => v.toStringAsFixed(2);
