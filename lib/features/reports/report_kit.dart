import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/business.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../pdf/pdf_actions.dart';
import '../../widgets/common.dart';
import '../../widgets/period.dart';

/// Everything a report needs, loaded together.
class ReportData {
  ReportData(this.books, this.lines, this.business);
  final BooksSnapshot books;
  final List<TxnLine> lines;
  final BusinessProfile business;
}

final reportDataProvider = FutureProvider<ReportData>((ref) async => ReportData(
      await ref.watch(snapshotProvider.future),
      await ref.watch(allLinesProvider.future),
      await ref.watch(businessProvider.future),
    ));

/// Standard report page: app bar with CSV export, optional period bar.
class ReportPage extends ConsumerStatefulWidget {
  const ReportPage({
    super.key,
    required this.title,
    required this.builder,
    this.csv,
    this.usePeriod = true,
    this.initialPeriod = PeriodPreset.thisMonth,
  });

  final String title;
  final bool usePeriod;
  final PeriodPreset initialPeriod;
  final Widget Function(BuildContext context, ReportData data, Period period) builder;

  /// Rows (first row = header) to export as CSV.
  final List<List<Object?>> Function(ReportData data, Period period)? csv;

  @override
  ConsumerState<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends ConsumerState<ReportPage> {
  late Period _period = Period.of(widget.initialPeriod);

  Future<void> _export(ReportData data) async {
    final rows = widget.csv!(data, _period);
    final name = '${widget.title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}'
        '${widget.usePeriod ? '_${_stamp(_period.from)}_${_stamp(_period.to)}' : ''}.csv';
    try {
      await shareTextFile(name, toCsv(rows));
    } catch (e) {
      if (mounted) showSnack(context, 'Could not export: $e');
    }
  }

  static String _stamp(DateTime d) =>
      '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(reportDataProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (widget.csv != null && data.value != null)
            IconButton(
              tooltip: 'Export CSV',
              icon: const Icon(Icons.file_download_outlined),
              onPressed: () => _export(data.value!),
            ),
        ],
      ),
      body: Column(
        children: [
          if (widget.usePeriod) PeriodBar(period: _period, onChanged: (p) => setState(() => _period = p)),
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

/// Row of headline numbers.
class StatStrip extends StatelessWidget {
  const StatStrip(this.stats, {super.key});
  final List<(String, double, Color?)> stats;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(
            children: [
              for (final s in stats)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.$1, style: Theme.of(context).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(inr(s.$2), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: s.$3)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
}

class ReportCol {
  const ReportCol(this.label, {this.flex = 2, this.numeric = false});
  final String label;
  final int flex;
  final bool numeric;
}

/// A compact table that fits a phone screen.
class ReportTable extends StatelessWidget {
  const ReportTable({super.key, required this.columns, required this.rows, this.footer, this.onTap});
  final List<ReportCol> columns;
  final List<List<String>> rows;
  final List<String>? footer;
  final void Function(int index)? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget line(List<String> cells, {bool head = false}) => Row(
          children: [
            for (var i = 0; i < columns.length; i++)
              Expanded(
                flex: columns[i].flex,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Text(
                    cells[i],
                    textAlign: columns[i].numeric ? TextAlign.right : TextAlign.left,
                    style: TextStyle(fontSize: 12, fontWeight: head ? FontWeight.w700 : FontWeight.w400),
                  ),
                ),
              ),
          ],
        );
    return Column(
      children: [
        Container(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: line([for (final c in columns) c.label], head: true),
        ),
        for (var r = 0; r < rows.length; r++) ...[
          InkWell(
            onTap: onTap == null ? null : () => onTap!(r),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9), child: line(rows[r])),
          ),
          const Divider(height: 1),
        ],
        if (footer != null)
          Container(
            color: cs.primaryContainer.withValues(alpha: 0.35),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            child: line(footer!, head: true),
          ),
      ],
    );
  }
}

String n2(double v) => v.toStringAsFixed(2);
