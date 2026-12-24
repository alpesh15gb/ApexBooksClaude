import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import 'money_kit.dart';
import 'party_actions.dart';
import 'party_detail_screen.dart';
import 'party_form_screen.dart';
import 'party_insights.dart';
import 'party_phone.dart';
import 'reminders_screen.dart';

enum PartyFilter { all, customers, suppliers, toCollect, toPay, hidden }

enum _Sort { name, balance, recent }

/// Entry screen of the Parties section. Phones: totals strip, a filter and
/// a compact list with long-press actions. Wide panes: the list on the left
/// and the selected party on the right.
class PartyListScreen extends ConsumerStatefulWidget {
  const PartyListScreen({super.key, this.filter = PartyFilter.all});
  final PartyFilter filter;

  @override
  ConsumerState<PartyListScreen> createState() => _PartyListScreenState();
}

class _PartyListScreenState extends ConsumerState<PartyListScreen> {
  late PartyFilter _filter = widget.filter;
  _Sort _sort = _Sort.name;
  String _q = '';
  int? _selected;

  /// The party in the right pane and the navigator it lives in, new for each
  /// party.
  int? _shown;
  var _pane = GlobalKey<NavigatorState>();

  /// Shows another party in the pane, asking first when a form in it has
  /// unsaved work.
  Future<void> _show(int id) async {
    if (id == _shown) return;
    final nav = _pane.currentState;
    if (nav != null) {
      await popToFirst(nav);
      if (nav.mounted && nav.canPop()) return;
    }
    if (mounted) setState(() => _selected = id);
  }

  static const _splitWidth = 1000.0;

  String _label(PartyFilter f) => switch (f) {
        PartyFilter.all => 'All',
        PartyFilter.customers => 'Customers',
        PartyFilter.suppliers => 'Suppliers',
        PartyFilter.toCollect => 'To collect',
        PartyFilter.toPay => 'To pay',
        PartyFilter.hidden => 'Hidden',
      };

  bool _matches(PartyFilter f, Party p, double bal) => p.isActive == (f != PartyFilter.hidden) && switch (f) {
        PartyFilter.all || PartyFilter.hidden => true,
        PartyFilter.customers => p.partyType != 'supplier',
        PartyFilter.suppliers => p.partyType != 'customer',
        PartyFilter.toCollect => bal > 0.009,
        PartyFilter.toPay => bal < -0.009,
      };

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      loading: const Scaffold(body: SkeletonList()),
      builder: (s) => LayoutBuilder(builder: (context, c) {
        final split = c.maxWidth >= _splitWidth;
        final last = lastActivity(s);
        final overdue = overdueCounts(s);
        final list = s.allParties.where((p) {
          final bal = s.partyBalance[p.id] ?? 0;
          return _matches(_filter, p, bal) && partyMatches(p, _q);
        }).toList();
        switch (_sort) {
          case _Sort.name:
            list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          case _Sort.balance:
            list.sort((a, b) =>
                (s.partyBalance[b.id] ?? 0).abs().compareTo((s.partyBalance[a.id] ?? 0).abs()));
          case _Sort.recent:
            final epoch = DateTime(1900);
            list.sort((a, b) => (last[b.id] ?? epoch).compareTo(last[a.id] ?? epoch));
        }

        // A search that leaves out the party shown moves on to the first
        // match, unless something is open on top of it.
        var selected = _selected ?? _shown;
        if (split &&
            (selected == null || !list.any((p) => p.id == selected)) &&
            list.isNotEmpty &&
            !(_pane.currentState?.canPop() ?? false)) {
          selected = list.first.id;
        }
        if (split && selected != _shown) {
          _shown = selected;
          _pane = GlobalKey();
        }

        void open(Party p) {
          if (split) {
            _show(p.id);
          } else {
            openParty(context, p.id);
          }
        }

        final counts = {
          for (final f in PartyFilter.values)
            f: s.allParties.where((p) => _matches(f, p, s.partyBalance[p.id] ?? 0)).length,
        };

        // Hidden is offered only when something is hidden.
        final filters = [
          for (final f in PartyFilter.values)
            if (f != PartyFilter.hidden || counts[f]! > 0 || _filter == f) f,
        ];

        if (isPhone(context)) return _phone(context, s, list, counts, overdue, filters);

        final page = AppPage(
          title: 'Parties',
          subtitle: s.parties.isEmpty
              ? 'Customers and suppliers'
              : '${s.parties.length} ${s.parties.length == 1 ? 'party' : 'parties'}',
          maxWidth: split ? 520 : 1120,
          actions: [
            if (overdue.isNotEmpty) _remindButton(),
            PopupMenuButton<_Sort>(
              tooltip: 'Sort',
              icon: const Icon(Icons.sort_rounded),
              initialValue: _sort,
              onSelected: (v) => setState(() => _sort = v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: _Sort.name, child: Text('Name, A to Z')),
                PopupMenuItem(value: _Sort.balance, child: Text('Highest balance')),
                PopupMenuItem(value: _Sort.recent, child: Text('Recent activity')),
              ],
            ),
            if (s.parties.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: GradientButton(
                  label: 'Add party',
                  icon: Icons.person_add_alt_1_rounded,
                  height: 40,
                  onPressed: () => push(context, const PartyFormScreen()),
                ),
              ),
          ],
          toolbar: s.parties.isEmpty
              ? null
              : SearchPill(
                  hint: 'Search name, phone or GSTIN',
                  onChanged: (v) => setState(() => _q = v.trim()),
                ),
          children: s.parties.isEmpty
              ? [
                  const SizedBox(height: Space.xxl),
                  EmptyIllustration(
                    icon: Icons.people_alt_rounded,
                    title: 'Add your first party',
                    message: 'Customers and suppliers you add here can be picked on invoices and bills, '
                        'and you can track what each one owes.',
                    action: GradientButton(
                      label: 'Add party',
                      icon: Icons.person_add_alt_1_rounded,
                      onPressed: () => push(context, const PartyFormScreen()),
                    ),
                  ),
                ]
              : [
                  FadeSlideIn(
                    child: _TotalsHero(
                      collect: s.summary.toCollect,
                      pay: s.summary.toPay,
                      collectCount: counts[PartyFilter.toCollect]!,
                      payCount: counts[PartyFilter.toPay]!,
                      onCollect: () => setState(() => _filter = PartyFilter.toCollect),
                      onPay: () => setState(() => _filter = PartyFilter.toPay),
                    ),
                  ),
                  const SizedBox(height: Space.lg),
                  FilterChipBar<PartyFilter>(
                    options: [
                      for (final f in filters) FilterOption(f, _label(f), count: counts[f]),
                    ],
                    selected: _filter,
                    onSelected: (f) => setState(() => _filter = f),
                  ),
                  const SizedBox(height: Space.md),
                  if (list.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: Space.xl),
                      child: EmptyIllustration(
                        icon: Icons.person_search_rounded,
                        title: 'No parties match',
                        message: 'Try another name or filter.',
                      ),
                    )
                  else
                    ..._rows(context, s, list, s.partyBalance, overdue, selected, split, open),
                ],
        );

        if (!split) return page;
        final sel = selected;
        return Row(children: [
          SizedBox(width: 440, child: page),
          VerticalDivider(width: 1, color: context.line),
          Expanded(
            child: sel == null
                ? const Scaffold(
                    body: EmptyIllustration(
                      icon: Icons.person_outline_rounded,
                      title: 'Select a party',
                      message: 'Their balance, dues and ledger show here.',
                    ),
                  )
                : Navigator(
                    key: _pane,
                    onGenerateRoute: (_) => MaterialPageRoute(
                      builder: (_) => PartyDetailScreen(partyId: sel),
                    ),
                  ),
          ),
        ]);
      }),
    );
  }

  Widget _remindButton() => IconButton(
        key: const Key('party-reminders'),
        tooltip: 'Remind overdue customers',
        icon: const Icon(Icons.notifications_active_outlined),
        onPressed: () => push(context, const RemindersScreen()),
      );

  String _sortLabel(_Sort s) => switch (s) {
        _Sort.name => 'Name, A to Z',
        _Sort.balance => 'Highest balance',
        _Sort.recent => 'Recent activity',
      };

  /// Phone layout: a totals strip, one filter and 64 px rows.
  Widget _phone(
    BuildContext context,
    BooksSnapshot s,
    List<Party> list,
    Map<PartyFilter, int> counts,
    Map<int, int> overdue,
    List<PartyFilter> filters,
  ) {
    void newParty() => push(context, const PartyFormScreen());
    final filterLabel = switch (_filter) {
      PartyFilter.all => 'All parties',
      _ => _label(_filter),
    };
    return PhoneListScaffold(
      title: 'Parties',
      searchHint: 'Search name, phone or GSTIN',
      onSearch: s.parties.isEmpty ? null : (v) => setState(() => _q = v.trim()),
      actions: [
        if (overdue.isNotEmpty) _remindButton(),
        if (s.parties.isNotEmpty)
          IconButton(
            key: const Key('party-sort'),
            tooltip: 'Sort',
            icon: const Icon(Icons.sort_rounded),
            onPressed: () async {
              final v = await showChoiceSheet<_Sort>(
                context,
                title: 'Sort parties',
                selected: _sort,
                options: [for (final o in _Sort.values) ChoiceOption(o, _sortLabel(o))],
              );
              if (v != null) setState(() => _sort = v);
            },
          ),
      ],
      header: s.parties.isEmpty
          ? null
          : SummaryStrip(items: [
              SummaryItem(
                'To collect',
                inr(s.summary.toCollect),
                color: AppColors.positive,
                onTap: () => setState(() => _filter = PartyFilter.toCollect),
              ),
              SummaryItem(
                'To pay',
                inr(s.summary.toPay),
                color: AppColors.negative,
                onTap: () => setState(() => _filter = PartyFilter.toPay),
              ),
            ]),
      filterBar: s.parties.isEmpty
          ? null
          : FilterDropdownButton<PartyFilter>(
              key: const Key('party-filter'),
              title: 'Show parties',
              value: _filter,
              onChanged: (f) => setState(() => _filter = f),
              options: [
                for (final f in filters)
                  ChoiceOption(f, f == PartyFilter.all ? 'All parties' : _label(f), count: counts[f]),
              ],
            ),
      fab: PhoneFab(key: const Key('new-party'), label: 'New party', onPressed: newParty),
      onRefresh: () async => ref.invalidate(snapshotProvider),
      empty: s.parties.isEmpty
          ? EmptyIllustration(
              icon: Icons.people_alt_rounded,
              title: 'Add your first party',
              message: 'Customers and suppliers you add here can be picked on invoices and bills, '
                  'and you can track what each one owes.',
              action: GradientButton(label: 'Add party', icon: Icons.person_add_alt_1_rounded, onPressed: newParty),
            )
          : list.isEmpty
              ? EmptyIllustration(
                  icon: Icons.person_search_rounded,
                  title: 'No parties match',
                  message: _q.isEmpty ? 'Nothing under "$filterLabel" yet.' : 'Try another name or filter.',
                )
              : null,
      slivers: [
        SliverList.builder(
          itemCount: list.length,
          itemBuilder: (context, i) {
            final p = list[i];
            return PartyPhoneRow(
              party: p,
              balance: s.partyBalance[p.id] ?? 0,
              overdue: overdue[p.id] ?? 0,
              onTap: () => openParty(context, p.id),
              onLongPress: () => showPartyActions(context, ref, p, s),
            );
          },
        ),
      ],
    );
  }

  List<Widget> _rows(
    BuildContext context,
    BooksSnapshot s,
    List<Party> list,
    Map<int, double> balances,
    Map<int, int> overdue,
    int? selected,
    bool split,
    void Function(Party) open,
  ) {
    final out = <Widget>[];
    String? letter;
    final groups = _sort == _Sort.name;
    var batch = <Widget>[];
    void flush() {
      if (batch.isEmpty) return;
      out.add(Panel(padding: const EdgeInsets.all(Space.xs), child: Column(children: batch)));
      batch = <Widget>[];
    }

    for (var i = 0; i < list.length; i++) {
      final p = list[i];
      if (groups) {
        final l = p.name.isEmpty ? '#' : p.name[0].toUpperCase();
        if (l != letter) {
          flush();
          letter = l;
          out.add(Padding(
            padding: const EdgeInsets.fromLTRB(Space.sm, Space.md, Space.sm, Space.sm),
            child: Text(l, style: context.tt.labelLarge?.copyWith(color: context.cs.onSurfaceVariant)),
          ));
        }
      }
      final bal = balances[p.id] ?? 0;
      batch.add(FadeSlideIn(
        index: i < 12 ? i : 12,
        child: _PartyRow(
          party: p,
          balance: bal,
          overdue: overdue[p.id] ?? 0,
          selected: split && p.id == selected,
          swipe: !split,
          remind: canRemind(s, p),
          onTap: () => open(p),
        ),
      ));
    }
    flush();
    return out;
  }
}

class _TotalsHero extends StatelessWidget {
  const _TotalsHero({
    required this.collect,
    required this.pay,
    required this.collectCount,
    required this.payCount,
    required this.onCollect,
    required this.onPay,
  });

  final double collect;
  final double pay;
  final int collectCount;
  final int payCount;
  final VoidCallback onCollect;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    final net = collect - pay;
    final total = collect + pay;
    final share = total <= 0 ? 0.5 : collect / total;
    Widget side(String label, double v, int n, VoidCallback onTap) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(Radii.md),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 13)),
                const SizedBox(height: 4),
                AnimatedNumber(
                  value: v,
                  format: inr,
                  builder: (_, s) => MoneyText(s, size: 24, color: Colors.white),
                ),
                const SizedBox(height: 2),
                Text('$n ${n == 1 ? 'party' : 'parties'}',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12)),
              ]),
            ),
          ),
        );
    return HeroCard(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.account_balance_wallet_rounded, size: 18),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(
              net >= 0 ? 'Net ${inr(net)} coming to you' : 'Net ${inr(-net)} you owe',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ]),
        const SizedBox(height: Space.md),
        Row(children: [
          side('To collect', collect, collectCount, onCollect),
          Container(width: 1, height: 54, color: Colors.white.withValues(alpha: 0.2)),
          const SizedBox(width: Space.lg),
          side('To pay', pay, payCount, onPay),
        ]),
        const SizedBox(height: Space.md),
        ClipRRect(
          borderRadius: BorderRadius.circular(Radii.pill),
          child: SizedBox(
            height: 6,
            child: Row(children: [
              Expanded(
                flex: (share * 1000).round().clamp(1, 999),
                child: Container(color: const Color(0xFF6EE7B7)),
              ),
              const SizedBox(width: 2),
              Expanded(
                flex: ((1 - share) * 1000).round().clamp(1, 999),
                child: Container(color: const Color(0xFFFDA4AF)),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _PartyRow extends ConsumerWidget {
  const _PartyRow({
    required this.party,
    required this.balance,
    required this.overdue,
    required this.selected,
    required this.swipe,
    required this.remind,
    required this.onTap,
  });

  final Party party;
  final double balance;
  final int overdue;
  final bool selected;
  final bool swipe;

  /// Whether a payment reminder makes sense (see [canRemind]).
  final bool remind;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = party;
    final color = balanceColor(context, balance);
    final overLimit = p.creditLimit > 0 && balance > p.creditLimit;
    final subtitle = [
      if (p.phone.isNotEmpty) p.phone,
      if (p.phone.isEmpty && p.gstin.isNotEmpty) p.gstin,
      if (p.phone.isEmpty && p.gstin.isEmpty)
        switch (p.partyType) {
          'supplier' => 'Supplier',
          'both' => 'Customer and supplier',
          _ => 'Customer',
        },
    ].join(' · ');
    final Widget row = Container(
      decoration: BoxDecoration(
        color: selected ? context.cs.primary.withValues(alpha: context.isDark ? 0.18 : 0.07) : null,
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      child: ListRow(
        title: p.name,
        subtitle: subtitle,
        leading: InitialsAvatar(p.name, radius: 21),
        badge: overdue > 0
            ? const Badge2('Overdue', color: AppColors.negative)
            : overLimit
                ? const Badge2('Over limit', color: AppColors.warning)
                : null,
        trailing: Text(inr(balance.abs()),
            style: context.tt.titleSmall
                ?.copyWith(color: color, fontWeight: FontWeight.w700, fontFeatures: tabular, fontSize: 14.5)),
        trailingSub: Text(balanceLabel(balance), style: context.tt.bodySmall?.copyWith(color: color, fontSize: 11)),
        onTap: onTap,
      ),
    );
    if (!swipe) return row;
    return Dismissible(
      key: ValueKey('party-${p.id}'),
      direction: remind ? DismissDirection.horizontal : DismissDirection.startToEnd,
      background: _swipeBg(context, Icons.payments_rounded, 'Record payment', AppColors.brand, Alignment.centerLeft),
      secondaryBackground:
          _swipeBg(context, Icons.chat_rounded, 'Remind', AppColors.positive, Alignment.centerRight),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd) {
          recordPaymentFor(context, p, balance);
        } else {
          final s = ref.read(snapshotProvider).value;
          if (s != null) sendPaymentReminder(context, ref, p, s);
        }
        return false;
      },
      child: row,
    );
  }

  Widget _swipeBg(BuildContext context, IconData icon, String label, Color c, Alignment align) => Container(
        alignment: align,
        padding: const EdgeInsets.symmetric(horizontal: Space.xl),
        decoration: BoxDecoration(
          color: c.withValues(alpha: context.isDark ? 0.25 : 0.12),
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: c, size: 20),
          const SizedBox(width: Space.sm),
          Text(label, style: context.tt.labelLarge?.copyWith(color: c, fontWeight: FontWeight.w700)),
        ]),
      );
}
