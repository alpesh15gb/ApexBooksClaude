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
import '../transactions/txn_detail_screen.dart';
import '../transactions/txn_tile.dart';
import 'doc_actions.dart';
import 'doc_list_phone.dart';
import 'sales_logic.dart';

/// One tab of a [DocBrowser]: a label and the document type it lists.
class DocTab {
  const DocTab(this.label, this.type);
  final String label;
  final TxnType type;
}

/// Width of the content pane from which a list shows the selected
/// document beside it instead of opening it full screen.
const double splitBreakpoint = 1000;

/// The document list used by the sales hub and every "list of X" screen:
/// a summary card, search, type tabs, status chips, rows grouped by date
/// with swipe actions, and on wide windows a live preview beside the list.
class DocBrowser extends ConsumerStatefulWidget {
  const DocBrowser({
    super.key,
    required this.title,
    this.subtitle,
    this.tabs = const [],
    this.type,
    this.initialStatus = StatusFilter.all,
    this.initialTab = 0,
  });

  final String title;
  final String? subtitle;

  /// Document types to switch between. When empty, [type] is listed, or
  /// every type with a type filter when [type] is null too.
  final List<DocTab> tabs;
  final TxnType? type;
  final StatusFilter initialStatus;
  final int initialTab;

  @override
  ConsumerState<DocBrowser> createState() => _DocBrowserState();
}

class _DocBrowserState extends ConsumerState<DocBrowser> {
  late int _tab = widget.initialTab;
  late StatusFilter _status = widget.initialStatus;
  TxnType? _typeFilter;
  String _q = '';
  Period? _period;
  int? _selectedId;

  /// The preview was closed, so the newest document isn't opened by itself.
  bool _closed = false;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  TxnType? get _type =>
      widget.tabs.isNotEmpty ? widget.tabs[_tab].type : (widget.type ?? _typeFilter);

  void _setTab(int i) => setState(() {
        _tab = i;
        if (!StatusFilter.forType(_type).contains(_status)) _status = StatusFilter.all;
        _selectedId = null;
        _closed = false;
      });

  @override
  Widget build(BuildContext context) {
    if (isPhone(context)) {
      return PhoneDocList(
        title: widget.title,
        tabs: [for (final t in widget.tabs) (t.label, t.type)],
        type: widget.type,
        initialStatus: widget.initialStatus,
        initialTab: widget.initialTab,
      );
    }
    final snap = ref.watch(snapshotProvider);
    return LayoutBuilder(builder: (context, c) {
      final split = c.maxWidth >= splitBreakpoint;
      final type = _type;
      final newest = _closed ? null : snap.value?.txns.where((t) => type == null || t.type == type.name).firstOrNull;
      final shown = _selectedId ?? newest?.id;
      final list = _list(context, snap, split, shown);
      if (!split) return list;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: (c.maxWidth * 0.44).clamp(400.0, 560.0), child: list),
          VerticalDivider(width: 1, color: context.line),
          Expanded(
            child: AnimatedSwitcher(
              duration: Motion.medium,
              child: shown == null
                  ? EmptyIllustration(
                      key: const ValueKey('none'),
                      icon: Icons.preview_rounded,
                      title: 'Pick a document',
                      message: 'Its details, payments and actions show here.',
                    )
                  : TxnDetailScreen(
                      key: ValueKey(shown),
                      txnId: shown,
                      embedded: true,
                      onClosed: () => setState(() {
                        _selectedId = null;
                        _closed = true;
                      }),
                    ),
            ),
          ),
        ],
      );
    });
  }

  Widget _list(BuildContext context, AsyncValue<BooksSnapshot> snap, bool split, int? shown) {
    final type = _type;
    final wide = isWideScreen(context);
    final canCreate = type != null && type != TxnType.transfer;
    final statuses = StatusFilter.forType(type);
    final hasTabs = widget.tabs.isNotEmpty || widget.type == null;

    final toolbar = Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(
          child: SearchPill(
            controller: _search,
            hint: 'Search party, number or amount',
            onChanged: (v) => setState(() => _q = v),
            trailing: _q.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => setState(() {
                      _search.clear();
                      _q = '';
                    })),
          ),
        ),
        const SizedBox(width: Space.sm),
        IconButton.filledTonal(
          tooltip: _period == null ? 'Filter by date' : 'Clear date filter',
          isSelected: _period != null,
          icon: const Icon(Icons.calendar_month_outlined),
          selectedIcon: const Icon(Icons.event_busy_outlined),
          onPressed: () => setState(() => _period = _period == null ? Period.of(PeriodPreset.thisMonth) : null),
        ),
      ]),
      if (hasTabs) ...[
        const SizedBox(height: Space.sm),
        widget.tabs.isNotEmpty
            ? FilterChipBar<int>(
                options: [
                  for (var i = 0; i < widget.tabs.length; i++)
                    FilterOption(i, widget.tabs[i].label, icon: iconFor(widget.tabs[i].type)),
                ],
                selected: _tab,
                onSelected: _setTab,
              )
            : FilterChipBar<TxnType?>(
                options: [
                  const FilterOption(null, 'All'),
                  for (final t in TxnType.values) FilterOption(t, t.shortLabel, icon: iconFor(t)),
                ],
                selected: _typeFilter,
                onSelected: (t) => setState(() {
                  _typeFilter = t;
                  _status = StatusFilter.all;
                }),
              ),
      ],
    ]);

    return AppPage(
      title: widget.title,
      subtitle: widget.subtitle,
      maxWidth: split ? double.infinity : 1120,
      toolbar: toolbar,
      toolbarHeight: hasTabs ? 112 : 66,
      actions: [
        if (canCreate && (wide || split))
          Padding(
            padding: const EdgeInsets.only(left: Space.sm),
            child: FilledButton.icon(
              onPressed: () => openNewTxn(context, type),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text('New ${type.shortLabel.toLowerCase()}'),
            ),
          ),
      ],
      floatingActionButton: canCreate && !wide && !split
          ? FloatingActionButton.extended(
              heroTag: 'doc-new-${type.name}',
              onPressed: () => openNewTxn(context, type),
              icon: const Icon(Icons.add_rounded),
              label: Text('New ${type.shortLabel.toLowerCase()}'),
            )
          : null,
      slivers: [
        snap.when(
          loading: () => const SliverFillRemaining(child: SkeletonList()),
          error: (e, _) => SliverFillRemaining(
              child: EmptyIllustration(icon: Icons.error_outline, title: 'Could not load', message: '$e')),
          data: (s) => _body(context, s, type, statuses, split, shown),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, BooksSnapshot s, TxnType? type, List<StatusFilter> statuses, bool split, int? shown) {
    final now = DateTime.now();
    final ofType = type == null ? s.txns : s.txns.where((t) => t.type == type.name).toList();
    final inPeriod = _period == null
        ? ofType
        : ofType.where((t) => inRange(t.date, _period!.from, _period!.to)).toList();
    final docs = filterDocs(inPeriod, status: _status, query: _q, dues: s.dues, today: now);
    final groups = groupByDate(docs, today: now);
    final counts = statusCounts(inPeriod, s.dues, today: now);
    final summary = type == null ? null : docSummary(s.txns, type, s.dues, today: now);

    final header = <Widget>[
      if (summary != null && _q.isEmpty)
        FadeSlideIn(
          child: _SummaryHero(
            type: type!,
            summary: summary,
            onStatus: hasDue(type) ? (f) => setState(() => _status = f) : null,
          ),
        ),
      if (_period != null) ...[
        const SizedBox(height: Space.md),
        Panel(
          padding: EdgeInsets.zero,
          child: PeriodBar(period: _period!, onChanged: (p) => setState(() => _period = p)),
        ),
      ],
      if (statuses.length > 1) ...[
        const SizedBox(height: Space.lg),
        FilterChipBar<StatusFilter>(
          options: [for (final f in statuses) FilterOption(f, f.label, count: counts[f] ?? 0)],
          selected: _status,
          onSelected: (f) => setState(() => _status = f),
        ),
      ],
      const SizedBox(height: Space.md),
    ];

    if (docs.isEmpty) {
      final filtered = _q.isNotEmpty || _status != StatusFilter.all || _period != null;
      return SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg),
        sliver: SliverList.list(children: [
          ...header,
          SizedBox(
            height: 360,
            child: EmptyIllustration(
              icon: type == null ? Icons.receipt_long_rounded : iconFor(type),
              color: type == null ? null : colorFor(type),
              title: filtered ? 'No matches' : 'No ${type?.shortLabel.toLowerCase() ?? 'entries'} yet',
              message: filtered
                  ? 'Try another search or clear the filters.'
                  : type == null
                      ? 'Everything you record shows up here.'
                      : 'Create one in a few taps. It shows up here with its status.',
              action: filtered
                  ? OutlinedButton(
                      onPressed: () => setState(() {
                        _search.clear();
                        _q = '';
                        _status = StatusFilter.all;
                        _period = null;
                      }),
                      child: const Text('Clear filters'),
                    )
                  : type == null || type == TxnType.transfer
                      ? null
                      : GradientButton(
                          label: 'New ${type.shortLabel.toLowerCase()}',
                          icon: Icons.add_rounded,
                          onPressed: () => openNewTxn(context, type),
                        ),
            ),
          ),
        ]),
      );
    }

    // Flatten into header widgets, group titles and rows for a lazy list.
    final entries = <Object>[];
    for (final g in groups) {
      entries.add(g);
      entries.addAll(g.txns);
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, 120),
      sliver: SliverMainAxisGroup(slivers: [
        SliverList.list(children: header),
        SliverList.builder(
          itemCount: entries.length,
          itemBuilder: (context, i) {
            final e = entries[i];
            if (e is DateGroup) {
              return Padding(
                padding: EdgeInsets.fromLTRB(Space.xs, i == 0 ? Space.xs : Space.lg, Space.xs, Space.xs),
                child: Row(children: [
                  Text(e.label.toUpperCase(),
                      style: context.tt.labelSmall
                          ?.copyWith(color: context.cs.onSurfaceVariant, letterSpacing: 0.8)),
                  const Spacer(),
                  Text(inr(e.total),
                      style: context.tt.labelSmall
                          ?.copyWith(color: context.cs.onSurfaceVariant, fontFeatures: tabular)),
                ]),
              );
            }
            final t = e as Txn;
            return FadeSlideIn(
              index: i.clamp(0, 12),
              child: _SwipeRow(
                txn: t,
                snapshot: s,
                child: TxnTile(
                  txn: t,
                  snapshot: s,
                  showType: type == null,
                  selected: split && shown == t.id,
                  onTap: () {
                    if (split) {
                      setState(() => _selectedId = t.id);
                    } else {
                      openTxn(context, t);
                    }
                  },
                ),
              ),
            );
          },
        ),
      ]),
    );
  }
}

/// The wide layout of the whole window (sidebar shown).
bool isWideScreen(BuildContext context) => MediaQuery.sizeOf(context).width >= 840;

/// Swipe right to record a payment, swipe left to share on WhatsApp.
class _SwipeRow extends ConsumerWidget {
  const _SwipeRow({required this.txn, required this.snapshot, required this.child});
  final Txn txn;
  final BooksSnapshot snapshot;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = typeOf(txn);
    final due = snapshot.dueOf(txn);
    final canPay = hasDue(type) && txn.status == 'active' && txn.partyId != null && due > 0.009;
    final canShare = type.hasItems && txn.status != 'cancelled';
    if (!canPay && !canShare) return child;
    return Dismissible(
      key: ValueKey('swipe-${txn.id}'),
      direction: canPay && canShare
          ? DismissDirection.horizontal
          : canPay
              ? DismissDirection.startToEnd
              : DismissDirection.endToStart,
      dismissThresholds: const {DismissDirection.startToEnd: 0.3, DismissDirection.endToStart: 0.3},
      background: _swipeBg(context, AppColors.positive, Icons.payments_rounded,
          type == TxnType.purchaseBill ? 'Pay' : 'Record payment', Alignment.centerLeft),
      secondaryBackground:
          _swipeBg(context, AppColors.accent, Icons.chat_rounded, 'WhatsApp', Alignment.centerRight),
      confirmDismiss: (dir) async {
        final doc = await ref.read(txnRepoProvider).load(txn.id);
        if (doc == null || !context.mounted) return false;
        if (dir == DismissDirection.startToEnd) {
          recordPaymentFor(context, doc, due);
        } else {
          guarded(context, () => whatsAppDoc(context, ref, doc));
        }
        return false;
      },
      child: child,
    );
  }

  Widget _swipeBg(BuildContext context, Color c, IconData icon, String label, Alignment a) => Container(
        alignment: a,
        padding: const EdgeInsets.symmetric(horizontal: Space.xl),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(Radii.md)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (a == Alignment.centerRight) ...[
            Text(label, style: TextStyle(color: c, fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
          ],
          Icon(icon, color: c),
          if (a == Alignment.centerLeft) ...[
            const SizedBox(width: 8),
            Text(label, style: TextStyle(color: c, fontWeight: FontWeight.w700)),
          ],
        ]),
      );
}

String _heroLabel(TxnType t) => switch (t) {
      TxnType.saleInvoice => 'Sales this month',
      TxnType.purchaseBill => 'Purchases this month',
      TxnType.paymentIn => 'Received this month',
      TxnType.paymentOut => 'Paid out this month',
      TxnType.expense => 'Expenses this month',
      _ => '${t.shortLabel}s this month',
    };

/// Gradient summary at the top of a list: this month's total with the
/// change against last month, and for invoices and bills what is still
/// unpaid and overdue (tap to filter).
class _SummaryHero extends StatelessWidget {
  const _SummaryHero({required this.type, required this.summary, this.onStatus});
  final TxnType type;
  final DocSummary summary;
  final ValueChanged<StatusFilter>? onStatus;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final noun = type.shortLabel.toLowerCase();
    return HeroCard(
      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(
                s.thisMonthCount == 0
                    ? _heroLabel(type)
                    : '${_heroLabel(type)} · ${s.thisMonthCount} ${s.thisMonthCount == 1 ? noun : '${noun}s'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Colors.white70)),
          ),
          DeltaChip(s.delta, onDark: true, goodWhenUp: type.side != TxnSide.purchase),
        ]),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: AnimatedNumber(
              value: s.thisMonth,
              format: inr,
              builder: (_, v) => MoneyText(v, size: 26, color: Colors.white),
            ),
          ),
          if (s.trend.any((v) => v > 0))
            Sparkline(values: s.trend, color: Colors.white, width: 84, height: 28),
        ]),
        if (onStatus != null) ...[
          const SizedBox(height: Space.sm),
          Row(children: [
            Expanded(
              child: _HeroTile(
                label: type.side == TxnSide.purchase ? 'To pay' : 'Unpaid',
                amount: s.unpaid,
                count: s.unpaidCount,
                onTap: () => onStatus!(StatusFilter.unpaid),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: _HeroTile(
                label: 'Overdue',
                amount: s.overdue,
                count: s.overdueCount,
                alert: s.overdueCount > 0,
                onTap: () => onStatus!(StatusFilter.overdue),
              ),
            ),
          ]),
        ],
      ]),
    );
  }
}

class _HeroTile extends StatelessWidget {
  const _HeroTile({required this.label, required this.amount, required this.count, required this.onTap, this.alert = false});
  final String label;
  final double amount;
  final int count;
  final bool alert;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(Radii.md),
            border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (alert) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(color: AppColors.warning, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text('$label · $count',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
              ),
              const Icon(Icons.chevron_right_rounded, size: 16, color: Colors.white70),
            ]),
            const SizedBox(height: 2),
            MoneyText(inr(amount), size: 17, color: Colors.white),
          ]),
        ),
      );
}
