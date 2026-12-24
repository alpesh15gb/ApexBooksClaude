import 'package:material_ui/material_ui.dart';

import '../core/format.dart';

enum PeriodPreset { today, thisMonth, lastMonth, month, thisQuarter, lastQuarter, thisFy, lastFy, custom }

class Period {
  const Period(this.preset, this.from, this.to);
  final PeriodPreset preset;
  final DateTime from;
  final DateTime to;

  static Period of(PeriodPreset p, {DateTime? now, DateTime? from, DateTime? to}) {
    final n = dateOnly(now ?? DateTime.now());
    switch (p) {
      case PeriodPreset.today:
        return Period(p, n, n);
      case PeriodPreset.thisMonth:
        return Period(p, DateTime(n.year, n.month, 1), DateTime(n.year, n.month + 1, 0));
      case PeriodPreset.lastMonth:
        return Period(p, DateTime(n.year, n.month - 1, 1), DateTime(n.year, n.month, 0));
      case PeriodPreset.month:
        final m = from ?? n;
        return Period(p, DateTime(m.year, m.month), DateTime(m.year, m.month + 1, 0));
      case PeriodPreset.thisQuarter:
      case PeriodPreset.lastQuarter:
        final first = ((n.month - 1) ~/ 3) * 3 + (p == PeriodPreset.lastQuarter ? -2 : 1);
        return Period(p, DateTime(n.year, first), DateTime(n.year, first + 3, 0));
      case PeriodPreset.thisFy:
        final fy = financialYear(n);
        return Period(p, fy.start, dateOnly(fy.end));
      case PeriodPreset.lastFy:
        final fy = financialYear(DateTime(n.year - 1, n.month, n.day));
        return Period(p, fy.start, dateOnly(fy.end));
      case PeriodPreset.custom:
        return Period(p, from ?? n, to ?? n);
    }
  }

  String get label => switch (preset) {
        PeriodPreset.today => 'Today',
        PeriodPreset.thisMonth => 'This month',
        PeriodPreset.lastMonth => 'Last month',
        PeriodPreset.month => monthYear(from),
        PeriodPreset.thisQuarter => 'This quarter',
        PeriodPreset.lastQuarter => 'Last quarter',
        PeriodPreset.thisFy => 'This financial year',
        PeriodPreset.lastFy => 'Last financial year',
        PeriodPreset.custom => 'Custom',
      };

  String get rangeText => '${dateFmt(from)} – ${dateFmt(to)}';
}

/// Name of a preset in a list to choose from.
String presetName(PeriodPreset p) => p == PeriodPreset.month ? 'Choose a month' : Period.of(p).label;

/// The period for a [preset] the user chose. Asks which month or which dates
/// where the preset needs it; null when they back out.
Future<Period?> resolvePeriod(BuildContext context, PeriodPreset preset, Period current) async {
  if (preset == PeriodPreset.month) {
    final month = await showDialog<DateTime>(context: context, builder: (_) => _MonthDialog(current.from));
    return month == null ? null : Period.of(preset, from: month);
  }
  if (preset != PeriodPreset.custom) return Period.of(preset);
  final range = await showDateRangePicker(
    context: context,
    firstDate: DateTime(2015),
    lastDate: DateTime(2100),
    initialDateRange: DateTimeRange(start: current.from, end: current.to),
  );
  return range == null ? null : Period.of(preset, from: range.start, to: range.end);
}

/// One year of months, with arrows to other years.
class _MonthDialog extends StatefulWidget {
  const _MonthDialog(this.selected);
  final DateTime selected;

  @override
  State<_MonthDialog> createState() => _MonthDialogState();
}

class _MonthDialogState extends State<_MonthDialog> {
  late int _year = widget.selected.year;

  @override
  Widget build(BuildContext context) {
    Widget month(int m) {
      final date = DateTime(_year, m);
      final chosen = date == DateTime(widget.selected.year, widget.selected.month);
      final label = Text(monthYear(date).split(' ').first);
      void pick() => Navigator.pop(context, date);
      const style = ButtonStyle(padding: WidgetStatePropertyAll(EdgeInsets.zero));
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: SizedBox(
            height: 48,
            child: chosen
                ? FilledButton(style: style, onPressed: pick, child: label)
                : TextButton(style: style, onPressed: pick, child: label),
          ),
        ),
      );
    }

    return AlertDialog(
      title: Row(children: [
        IconButton(
          tooltip: 'Year before',
          onPressed: _year <= 2015 ? null : () => setState(() => _year--),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(child: Text('$_year', textAlign: TextAlign.center)),
        IconButton(
          tooltip: 'Year after',
          onPressed: _year >= 2100 ? null : () => setState(() => _year++),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ]),
      content: SizedBox(
        width: 300,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (var row = 0; row < 4; row++) Row(children: [for (var c = 1; c <= 3; c++) month(row * 3 + c)]),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}

/// A tappable bar showing the selected period, with presets and custom range.
class PeriodBar extends StatelessWidget {
  const PeriodBar({super.key, required this.period, required this.onChanged});
  final Period period;
  final ValueChanged<Period> onChanged;

  Future<void> _pick(BuildContext context) async {
    final choice = await showModalBottomSheet<PeriodPreset>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final p in PeriodPreset.values)
              ListTile(
                title: Text(presetName(p)),
                subtitle: p == PeriodPreset.custom || p == PeriodPreset.month ? null : Text(Period.of(p).rangeText),
                trailing: p == period.preset ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(ctx, p),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    final picked = await resolvePeriod(context, choice, period);
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.primaryContainer.withValues(alpha: 0.4),
      child: InkWell(
        onTap: () => _pick(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.date_range, size: 18, color: cs.primary),
              const SizedBox(width: 8),
              Text(period.label, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(period.rangeText,
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                    overflow: TextOverflow.ellipsis),
              ),
              const Icon(Icons.expand_more),
            ],
          ),
        ),
      ),
    );
  }
}
