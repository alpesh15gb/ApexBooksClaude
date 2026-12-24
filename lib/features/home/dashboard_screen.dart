import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sections.dart';
import '../../core/format.dart';
import '../../data/insights.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';
import '../nav.dart';
import '../transactions/unsaved_docs.dart';
import 'dashboard_panels.dart';
import 'home_data.dart';
import 'phone_home.dart';

/// Home: the money picture at a glance, what needs attention and insights.
///
/// Phones get one column. From 900 px of content width the dashboard splits
/// into a wide main column (charts, rankings, activity) and a side column
/// (quick actions, attention, GST calendar, insights).
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  int _range = 6;

  @override
  Widget build(BuildContext context) {
    final business = ref.watch(businessProvider).value;
    final insights = ref.watch(insightsProvider);
    final books = ref.watch(snapshotProvider);
    final showLowStock = ref.watch(prefsProvider).value?.lowStockWarning ?? true;
    final ready = insights.hasValue && books.hasValue;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: !ready
            ? (insights.hasError
                ? EmptyIllustration(
                    icon: Icons.error_outline_rounded,
                    color: AppColors.negative,
                    title: 'Could not load your dashboard',
                    message: '${insights.error}',
                  )
                : const SkeletonDashboard())
            : LayoutBuilder(builder: (context, c) {
                final s = insights.requireValue;
                final b = books.requireValue;
                final wide = c.maxWidth >= 900;
                final header = DashboardHeader(
                  greeting: greeting(),
                  business: (business?.name.isNotEmpty ?? false) ? business!.name : 'ApexBooks',
                  today: s.today,
                  wide: c.maxWidth >= 700,
                );
                final fresh = b.txns.isEmpty;
                final getStarted = GetStartedPanel(hasParty: b.parties.isNotEmpty, hasItem: b.items.isNotEmpty);
                final hero = SalesHero(s: s, range: _range, onRange: (r) => setState(() => _range = r));
                final attention = AttentionPanel(s: s, showLowStock: showLowStock);
                final gst = GstCalendar(
                  s: s,
                  registered: business?.isGstRegistered ?? false,
                  onSetUp: () => goSection(context, AppSection.settings),
                );
                final tips = TipsPanel(tips: s.tips);
                final customers = _customers(context, s);
                final items = _items(context, s);

                List<Widget> spaced(List<Widget> ws) => [
                      for (var i = 0; i < ws.length; i++) ...[
                        if (i > 0) const SizedBox(height: Space.lg),
                        FadeSlideIn(index: i, child: ws[i]),
                      ],
                    ];

                if (isPhone(context)) {
                  return _phone(context, s, b, business?.name, showLowStock, getStarted, fresh, gst, tips,
                      customers, items);
                }

                final Widget body;
                if (wide) {
                  body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    header,
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        flex: 13,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: spaced([
                            hero,
                            KeyFigures(s: s, minWidth: 170),
                            _pair(CashFlowPanel(s: s), ExpenseDonutPanel(s: s)),
                            _pair(customers, items),
                            RecentActivity(books: b),
                          ]),
                        ),
                      ),
                      const SizedBox(width: Space.lg),
                      Expanded(
                        flex: 8,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: spaced([
                            const UnsavedDocs(),
                            const QuickActions(),
                            if (fresh) getStarted,
                            attention,
                            gst,
                            tips,
                          ]),
                        ),
                      ),
                    ]),
                  ]);
                } else {
                  body = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const UnsavedDocs(padding: EdgeInsets.only(bottom: Space.lg)),
                      ...spaced([
                        hero,
                        const QuickActions(),
                        if (fresh) getStarted,
                        KeyFigures(s: s, minWidth: 150),
                        attention,
                        gst,
                        tips,
                        CashFlowPanel(s: s),
                        ExpenseDonutPanel(s: s),
                        customers,
                        items,
                        RecentActivity(books: b),
                      ]),
                    ],
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(snapshotProvider),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                        wide ? Space.xl : Space.lg, 0, wide ? Space.xl : Space.lg, Space.xxxl + 56),
                    children: [
                      Center(
                        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1280), child: body),
                      ),
                    ],
                  ),
                );
              }),
      ),
    );
  }

  /// Phones: one column, the money first, then what needs doing.
  Widget _phone(BuildContext context, Insights s, BooksSnapshot b, String? name, bool showLowStock, Widget getStarted,
      bool fresh, Widget gst, Widget tips, Widget customers, Widget items) {
    Widget pad(Widget w) => Padding(padding: const EdgeInsets.symmetric(horizontal: kPhonePad), child: w);
    final blocks = <Widget>[
      PhoneSalesCard(s: s),
      const QuickActions(),
      if (fresh) getStarted,
      PhoneAttention(s: s, showLowStock: showLowStock),
      PhoneRecentActivity(books: b),
      gst,
      tips,
      CashFlowPanel(s: s),
      ExpenseDonutPanel(s: s),
      customers,
      items,
    ];
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(snapshotProvider),
      child: ListView(
        key: const Key('phone-home'),
        padding: const EdgeInsets.only(bottom: Space.xxxl + 56),
        children: [
          pad(PhoneHomeHeader(
            greeting: greeting(),
            business: (name?.isNotEmpty ?? false) ? name! : 'ApexBooks',
            today: s.today,
          )),
          const UnsavedDocs(padding: EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.md)),
          pad(FadeSlideIn(child: blocks.first)),
          // The strip carries its own side padding.
          FadeSlideIn(index: 1, child: PhoneMoneyStrip(s: s)),
          for (var i = 1; i < blocks.length; i++) ...[
            if (i > 1) const SizedBox(height: Space.lg),
            pad(FadeSlideIn(index: i + 1, child: blocks[i])),
          ],
        ],
      ),
    );
  }

  Widget _pair(Widget a, Widget b) => LayoutBuilder(
        builder: (context, c) => c.maxWidth < 620
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: Space.lg), b])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: a),
                const SizedBox(width: Space.lg),
                Expanded(child: b),
              ]),
      );

  Widget _customers(BuildContext context, Insights s) => RankPanel(
        title: 'Top customers',
        subtitle: 'By sales this month',
        empty: 'Bill a customer and they show up here.',
        rows: [
          for (final p in s.topCustomers)
            RankRow(
              name: p.name,
              detail: '${(p.share * 100).round()}% of sales',
              amount: p.amount,
              share: p.share,
              onTap: () => openParty(context, p.partyId),
            ),
        ],
      );

  Widget _items(BuildContext context, Insights s) => RankPanel(
        title: 'Top items',
        subtitle: 'By value sold this month',
        empty: 'Your best sellers show up here.',
        rows: [
          for (final i in s.topItems)
            RankRow(
              name: i.name,
              detail: '${qtyFmt(i.qty)} ${i.unit}',
              amount: i.amount,
              share: i.share,
              onTap: () => openItem(context, i.itemId),
            ),
        ],
      );
}
