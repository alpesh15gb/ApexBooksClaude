import 'package:material_ui/material_ui.dart';

import '../core/format.dart';

enum PeriodPreset { today, thisMonth, lastMonth, thisQuarter, thisFy, lastFy, custom }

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
      case PeriodPreset.thisQuarter:
        final qStartMonth = ((n.month - 1) ~/ 3) * 3 + 1;
        return Period(p, DateTime(n.year, qStartMonth, 1), DateTime(n.year, qStartMonth + 3, 0));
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
        PeriodPreset.thisQuarter => 'This quarter',
        PeriodPreset.thisFy => 'This financial year',
        PeriodPreset.lastFy => 'Last financial year',
        PeriodPreset.custom => 'Custom',
      };

  String get rangeText => '${dateFmt(from)} – ${dateFmt(to)}';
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
                title: Text(Period.of(p).label),
                subtitle: p == PeriodPreset.custom ? null : Text(Period.of(p).rangeText),
                trailing: p == period.preset ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(ctx, p),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == PeriodPreset.custom) {
      final range = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2015),
        lastDate: DateTime(2100),
        initialDateRange: DateTimeRange(start: period.from, end: period.to),
      );
      if (range != null) {
        onChanged(Period.of(PeriodPreset.custom, from: range.start, to: range.end));
      }
    } else {
      onChanged(Period.of(choice));
    }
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
