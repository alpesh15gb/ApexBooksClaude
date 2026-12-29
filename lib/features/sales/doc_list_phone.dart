import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/period.dart';
import '../nav.dart';
import '../transactions/txn_tile.dart';
import 'doc_actions.dart';
import 'sales_logic.dart';

/// A document type in running text, e.g. "invoice", "credit note".
String docSingular(TxnType t) => switch (t) {
      TxnType.saleInvoice => 'invoice',
      TxnType.purchaseBill => 'bill',
      TxnType.estimate => 'estimate',
      _ => t.shortLabel.toLowerCase(),
    };

/// Plural of [docSingular], e.g. "invoices", "payments in".
String docPlural(TxnType t) => switch (t) {
      TxnType.otherIncome => 'other income',
      TxnType.paymentIn => 'payments in',
      TxnType.paymentOut => 'payments out',
      _ => '${docSingular(t)}s',
    };

/// Short phone title for a list of one document type, e.g. "Estimates".
String docListTitle(TxnType t) {
  final p = docPlural(t);
  return p[0].toUpperCase() + p.substring(1);
}

/// Phone layout of the document list (below 840 px): a compact bar with
/// search, a summary strip, one pinned filter ("All invoices ▾") with a
/// document type switch, rows grouped by date, a "New …" button and
/// long-press quick actions.
class PhoneDocList extends ConsumerStatefulWidget {
  const PhoneDocList({
    super.key,
    required this.title,
    this.tabs = const [],
    this.type,
    this.initialStatus = StatusFilter.all,
    this.initialTab = 0,
  });

  final String title;

  /// Document types to switch between, as (label, type) pairs.
  final List<(String, TxnType)> tabs;
  final TxnType? type;
  final StatusFilter initialStatus;
  final int initialTab;

  @override
  ConsumerState<PhoneDocList> createState() => _PhoneDocListState();
}

class _PhoneDocListState extends ConsumerState<PhoneDocList> {
  late int _tab = widget.initialTab;
  late StatusFilter _status = widget.initialStatus;
  TxnType? _typeFilter;
  String _q = '';
  Period? _period;

  /// Changes when the filters are cleared, which closes the search box.
  int _cleared = 0;

  TxnType? get _type =>
      widget.tabs.isNotEmpty ? widget.tabs[_tab].$2 : (widget.type ?? _typeFilter);

  void _setType({int? tab, TxnType? type}) => setState(() {
        if (tab != null) _tab = tab;
        if (widget.tabs.isEmpty) _typeFilter = type;
        if (!StatusFilter.forType(_type).contains(_status)) _status = StatusFilter.all;
      });

  String _plural(TxnType? t) => t == null ? 'entries' : docPlural(t);

  String _statusLabel(StatusFilter f, TxnType? t) => switch (f) {
        StatusFilter.all => 'All ${_plural(t)}',
        StatusFilter.partial => 'Partly paid',
        _ => f.label,
      };

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final type = _type;
    final canCreate = type != null && type != TxnType.transfer;
    final s = snap.value;

    final slivers = <Widget>[];
    Widget? header;
    Widget? empty;
    Widget? filterBar;
    if (s == null) {
      empty = snap.hasError
          ? EmptyIllustration(icon: Icons.error_outline, title: 'Could not load', message: '${snap.error}')
          : const SizedBox(height: 520, child: SkeletonList(header: false));
    } else {
      final now = DateTime.now();
      final ofType = type == null ? s.txns : s.txns.where((t) => t.type == type.name).toList();
      final inPeriod = _period == null
          ? ofType
          : ofType.where((t) => inRange(t.date, _period!.from, _period!.to)).toList();
      final docs = filterDocs(inPeriod, status: _status, query: _q, dues: s.dues, today: now);
      final counts = statusCounts(inPeriod, s.dues, today: now);
      header = _header(context, s, type, now);
      filterBar = _filterBar(context, type, counts);
      if (docs.isEmpty) {
        empty = _empty(context, type);
      } else {
        final entries = <Object>[];
        for (final g in groupByDate(docs, today: now)) {
          entries
            ..add(g)
            ..addAll(g.txns);
        }
        slivers.add(SliverList.builder(
          itemCount: entries.length,
          itemBuilder: (context, i) {
            final e = entries[i];
            if (e is DateGroup) return PhoneGroupHeader(e.label, trailing: inr(e.total));
            final t = e as Txn;
            return PhoneTxnRow(
              key: ValueKey('doc-${t.id}'),
              txn: t,
              snapshot: s,
              showType: type == null,
              onTap: () => openTxn(context, t),
              onLongPress: () => showDocQuickActions(context, ref, t, s.dueOf(t)),
              onMore: () => showDocQuickActions(context, ref, t, s.dueOf(t)),
            );
          },
        ));
      }
    }

    return PhoneListScaffold(
      key: ValueKey(_cleared),
      title: widget.title,
      searchHint: 'Search party, number or amount',
      onSearch: (v) => setState(() => _q = v),
      actions: [
        IconButton(
          key: const Key('doc-period'),
          tooltip: _period == null ? 'Filter by date' : 'Date: ${_period!.label}',
          isSelected: _period != null,
          icon: const Icon(Icons.calendar_month_outlined),
          selectedIcon: const Icon(Icons.event_available_rounded),
          onPressed: _pickPeriod,
        ),
      ],
      header: header,
      filterBar: filterBar,
      empty: empty,
      slivers: slivers,
      onRefresh: () async => ref.invalidate(snapshotProvider),
      fab: canCreate
          ? PhoneFab(
              key: const Key('doc-new'),
              label: type == TxnType.saleInvoice ? 'New sale' : 'New ${type.shortLabel.toLowerCase()}',
              onPressed: () => openNewTxn(context, type),
            )
          : null,
    );
  }

  Future<void> _pickPeriod() async {
    const none = -1;
    const presets = [
      PeriodPreset.today,
      PeriodPreset.thisMonth,
      PeriodPreset.lastMonth,
      PeriodPreset.thisQuarter,
      PeriodPreset.thisFy,
      PeriodPreset.lastFy,
    ];
    final v = await showChoiceSheet<int>(
      context,
      title: 'Show dates',
      selected: _period == null ? none : _period!.preset.index,
      options: [
        const ChoiceOption(none, 'All dates'),
        for (final p in presets) ChoiceOption(p.index, Period.of(p).label),
      ],
    );
    if (v == null || !mounted) return;
    setState(() => _period = v == none ? null : Period.of(PeriodPreset.values[v]));
  }

  Widget? _header(BuildContext context, BooksSnapshot s, TxnType? type, DateTime now) {
    if (_q.isNotEmpty) return null;
    final period = _period == null
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(kPhonePad, Space.sm, Space.xs, 0),
            child: Row(children: [
              Icon(Icons.event_rounded, size: 18, color: context.cs.onSurfaceVariant),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  '${_period!.label}, ${dateFmt(_period!.from)} to ${dateFmt(_period!.to)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.bodySmall,
                ),
              ),
              TextButton(onPressed: () => setState(() => _period = null), child: const Text('Clear')),
            ]),
          );
    if (type == null) return period;
    final sum = docSummary(s.txns, type, s.dues, today: now);
    final purchase = type.side == TxnSide.purchase;
    final strip = SummaryStrip(items: [
      if (hasDue(type)) ...[
        SummaryItem(purchase ? 'To pay' : 'Unpaid', inrShort(sum.unpaid),
            onTap: () => setState(() => _status = StatusFilter.unpaid)),
        SummaryItem('Overdue', inrShort(sum.overdue),
            color: sum.overdueCount > 0 ? AppColors.negative : null,
            onTap: () => setState(() => _status = StatusFilter.overdue)),
      ] else
        SummaryItem('Created this month', '${sum.thisMonthCount}'),
      SummaryItem(hasDue(type) ? 'This month' : 'Total this month', inrShort(sum.thisMonth),
          onTap: () => setState(() => _period = Period.of(PeriodPreset.thisMonth))),
    ]);
    if (period == null) return strip;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [period, strip]);
  }

  Widget _filterBar(BuildContext context, TxnType? type, Map<StatusFilter, int> counts) {
    final statuses = StatusFilter.forType(type);
    final typeSwitch = widget.tabs.isNotEmpty
        ? _TypeSwitch(
            label: widget.tabs[_tab].$1,
            onTap: () async {
              final v = await showChoiceSheet<int>(
                context,
                title: 'Show',
                selected: _tab,
                options: [
                  for (var i = 0; i < widget.tabs.length; i++)
                    ChoiceOption(i, widget.tabs[i].$1, icon: iconFor(widget.tabs[i].$2)),
                ],
              );
              if (v != null) _setType(tab: v);
            },
          )
        : widget.type == null
            ? _TypeSwitch(
                label: type?.shortLabel ?? 'All types',
                onTap: () async {
                  const all = -1;
                  final v = await showChoiceSheet<int>(
                    context,
                    title: 'Show',
                    selected: type?.index ?? all,
                    options: [
                      const ChoiceOption(all, 'All types'),
                      for (final t in TxnType.values) ChoiceOption(t.index, t.label, icon: iconFor(t)),
                    ],
                  );
                  if (v != null) _setType(type: v == all ? null : TxnType.values[v]);
                },
              )
            : null;
    return Row(children: [
      Flexible(
        child: FilterDropdownButton<StatusFilter>(
          key: const Key('doc-status-filter'),
          title: 'Show ${_plural(type)}',
          value: _status,
          onChanged: (f) => setState(() => _status = f),
          options: [
            for (final f in statuses) ChoiceOption(f, _statusLabel(f, type), count: counts[f] ?? 0),
          ],
        ),
      ),
      const Spacer(),
      ?typeSwitch,
    ]);
  }

  Widget _empty(BuildContext context, TxnType? type) {
    final filtered = _q.isNotEmpty || _status != StatusFilter.all || _period != null;
    final first = type == null || type == TxnType.transfer ? null : 'Create your first ${docSingular(type)}';
    return EmptyIllustration(
      icon: type == null ? Icons.receipt_long_rounded : iconFor(type),
      color: type == null ? null : colorFor(type),
      title: filtered ? 'No matches' : 'No ${_plural(type)} yet',
      message: filtered
          ? 'Try another search or clear the filters.'
          : type == null
              ? 'Everything you record shows up here.'
              : 'Create one in a few taps. It shows up here with its status.',
      action: filtered
          ? OutlinedButton(
              onPressed: () => setState(() {
                _status = StatusFilter.all;
                _period = null;
                _q = '';
                _cleared++;
              }),
              child: const Text('Clear filters'),
            )
          : first == null
              ? null
              : FilledButton.icon(
                  onPressed: () => openNewTxn(context, type!),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(first),
                ),
    );
  }
}

/// The document type switch at the right of the filter bar, e.g.
/// "Invoices ⇅", which opens a sheet of the other types.
class _TypeSwitch extends StatelessWidget {
  const _TypeSwitch({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 170),
        child: TextButton.icon(
          key: const Key('doc-type-switch'),
          onPressed: onTap,
          style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: Space.sm)),
          iconAlignment: IconAlignment.end,
          icon: const Icon(Icons.swap_vert_rounded, size: 18),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );
}
