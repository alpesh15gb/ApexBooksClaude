import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/indian_states.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/repos.dart' show HasBalance;
import '../../data/txn_type.dart';
import '../../pdf/pdf_actions.dart' show shareVerb;
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/period.dart';
import '../nav.dart';
import '../sales/sales_logic.dart';
import '../sharing/share_actions.dart';
import 'money_kit.dart';
import 'party_actions.dart';
import 'party_form_screen.dart';
import 'party_insights.dart';
import 'party_phone.dart';

/// One party: balance hero, quick actions, open dues, ledger and details.
/// Two columns when the pane is 840 px or wider; a compact phone layout
/// below 840 px.
class PartyDetailScreen extends ConsumerWidget {
  const PartyDetailScreen({super.key, required this.partyId});
  final int partyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      loading: const Scaffold(body: SkeletonList()),
      builder: (s) {
        final p = s.partyById[partyId];
        if (p == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyIllustration(
              icon: Icons.person_off_outlined,
              title: 'Party not found',
              message: 'It may have been deleted.',
            ),
          );
        }
        return _PartyDetail(party: p, snapshot: s);
      },
    );
  }
}

enum _LedgerView { activity, statement }

class _PartyDetail extends ConsumerStatefulWidget {
  const _PartyDetail({required this.party, required this.snapshot});
  final Party party;
  final BooksSnapshot snapshot;

  @override
  ConsumerState<_PartyDetail> createState() => _PartyDetailState();
}

class _PartyDetailState extends ConsumerState<_PartyDetail> {
  _LedgerView _view = _LedgerView.activity;
  bool _all = false;

  /// Dates of the statement shown and shared; null for all of them.
  Period? _period;

  Future<void> _delete(Party p, bool hasTxns) async {
    void refuse(double balance) => showSnack(
        context,
        balance > 0
            ? '${p.name} still owes you ${inr(balance)}. Settle it before removing them.'
            : 'You still owe ${p.name} ${inr(-balance)}. Settle it before removing them.');
    final balance = widget.snapshot.partyBalance[p.id] ?? 0;
    if (balance.abs() > 0.009) return refuse(balance);
    final ok = await confirmDialog(context,
        title: 'Remove ${p.name}?',
        message: hasTxns
            ? '${p.name} has transactions, so it will be hidden from lists instead of deleted. '
                'Its documents stay in your books, and you can show it again from the Hidden filter.'
            : 'This removes ${p.name}.');
    if (!ok) return;
    try {
      await ref.read(partyRepoProvider).delete(p.id);
    } on HasBalance catch (e) {
      if (mounted) refuse(e.balance);
      return;
    }
    if (mounted) Navigator.of(context).maybePop();
  }

  Widget _hiddenNote(Party p) => Padding(
        padding: const EdgeInsets.fromLTRB(kPhonePad, 0, Space.sm, 0),
        child: Row(children: [
          Expanded(child: Text('Hidden from your lists', style: context.tt.bodyMedium)),
          TextButton(
            key: const Key('party-unhide'),
            style: TextButton.styleFrom(minimumSize: const Size(0, kTapTarget)),
            onPressed: () => ref.read(partyRepoProvider).unhide(p.id),
            child: const Text('Show again'),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    final p = widget.party;
    final bal = s.partyBalance[p.id] ?? 0;
    final today = dateOnly(DateTime.now());
    final ledger = statementOf(s, p, _period);
    final hasTxns = s.txns.any((t) => t.partyId == p.id);
    final invoices = openDocsFor(s, p.id, TxnType.saleInvoice);
    final bills = openDocsFor(s, p.id, TxnType.purchaseBill);
    final overdue = invoices.where((t) => payStatus(t, s.dueOf(t), today: today) == PayStatus.overdue).toList();
    final isSupplier = p.partyType == 'supplier';
    final setOff = setOffAmount(s, invoices, bills);
    final advances = [for (final t in s.txns) if (t.partyId == p.id && s.settled.free.containsKey(t.id)) t];
    final oldestLinks = oldestFirstLinks(s, p);

    if (isPhone(context)) {
      return _phone(context, s, p, bal, ledger, hasTxns, invoices, bills, overdue, today);
    }

    final hero = FadeSlideIn(
      child: _BalanceHero(
        party: p,
        balance: bal,
        openCount: bal >= 0 ? invoices.length : bills.length,
        overdue: overdue,
        today: today,
      ),
    );

    final actions = FadeSlideIn(
      index: 1,
      child: AutoGrid(minItemWidth: 92, spacing: Space.sm, maxColumns: 6, children: [
        if (p.phone.isNotEmpty)
          ActionTile(
            icon: Icons.call_rounded,
            label: 'Call',
            color: AppColors.sky,
            onTap: () => callPhone(p.phone),
          ),
        ActionTile(
          icon: Icons.chat_rounded,
          label: canRemind(s, p) ? 'Remind' : 'WhatsApp',
          color: AppColors.positive,
          onTap: () => canRemind(s, p)
              ? sendPaymentReminder(context, ref, p, s)
              : shareOnWhatsApp(context, phone: p.phone, message: 'Hello ${p.name}, '),
        ),
        for (final type in paymentTypesFor(p, bal))
          ActionTile(
            icon: type == TxnType.paymentIn ? Icons.south_west_rounded : Icons.north_east_rounded,
            label: type == TxnType.paymentIn ? 'Payment in' : 'Payment out',
            color: type == paymentTypeFor(p, bal) ? AppColors.brand : null,
            onTap: () => recordPaymentFor(context, p, bal, type: type),
          ),
        ActionTile(
          icon: isSupplier ? Icons.shopping_bag_outlined : Icons.receipt_long_rounded,
          label: isSupplier ? 'New bill' : 'New sale',
          color: AppColors.violet,
          onTap: () => openNewTxn(context, isSupplier ? TxnType.purchaseBill : TxnType.saleInvoice, partyId: p.id),
        ),
        ActionTile(
          icon: Icons.picture_as_pdf_outlined,
          label: 'Statement',
          color: AppColors.warning,
          onTap: () => _shareSheet(p, s),
        ),
      ]),
    );

    Widget dues(String title, List<Txn> docs) {
      final total = docs.fold<double>(0, (a, t) => a + s.dueOf(t));
      return Panel(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.sm, Space.sm),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title, style: context.tt.titleMedium)),
            Text(inr(total), style: context.tt.titleSmall?.copyWith(fontFeatures: tabular)),
            const SizedBox(width: Space.sm),
          ]),
          const SizedBox(height: Space.xs),
          for (final t in docs) _DueRow(txn: t, due: s.dueOf(t), today: today),
        ]),
      );
    }

    final duePanels = <Widget>[
      if (setOff > 0.009) ...[
        const SizedBox(height: Space.lg),
        Align(alignment: Alignment.centerLeft, child: _setOffButton(p, s, setOff)),
      ],
      if (oldestLinks.isNotEmpty) ...[
        const SizedBox(height: Space.lg),
        Align(alignment: Alignment.centerLeft, child: _oldestButton(p, oldestLinks)),
      ],
      if (advances.isNotEmpty) ...[
        const SizedBox(height: Space.lg),
        Panel(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.sm, Space.sm),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Money not on any ${isSupplier ? 'bill' : 'invoice'}', style: context.tt.titleMedium),
            const SizedBox(height: Space.xs),
            for (final t in advances) _advanceRow(s, t),
          ]),
        ),
      ],
      if (invoices.isNotEmpty) ...[
        const SizedBox(height: Space.lg),
        FadeSlideIn(index: 2, child: dues('Unpaid invoices', invoices)),
      ],
      if (bills.isNotEmpty) ...[
        const SizedBox(height: Space.lg),
        FadeSlideIn(index: 2, child: dues('Unpaid bills', bills)),
      ],
    ];

    final shown = _all ? ledger : ledger.reversed.take(12).toList().reversed.toList();
    final ledgerPanel = FadeSlideIn(
      index: 3,
      child: Panel(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('Ledger', style: context.tt.titleMedium),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: StatementPeriodButton(period: _period, onChanged: (v) => setState(() => _period = v)),
              ),
            ),
            const SizedBox(width: Space.sm),
            PillToggle<_LedgerView>(
              options: const [(_LedgerView.activity, 'Activity'), (_LedgerView.statement, 'Statement')],
              selected: _view,
              onChanged: (v) => setState(() => _view = v),
            ),
          ]),
          const SizedBox(height: Space.sm),
          if (ledger.length <= 1)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xl),
              child: Center(
                child: Text(_period == null ? 'No transactions with ${p.name} yet' : 'No transactions in these dates',
                    style: context.tt.bodyMedium),
              ),
            )
          else if (_view == _LedgerView.activity)
            LedgerTimeline(entries: shown)
          else
            LedgerTable(entries: shown),
          if (ledger.length > 12)
            Center(
              child: TextButton(
                onPressed: () => setState(() => _all = !_all),
                child: Text(_all ? 'Show recent only' : 'Show all ${ledger.length} entries'),
              ),
            ),
        ]),
      ),
    );

    final stats = FadeSlideIn(index: 2, child: _StatsPanel(party: p, snapshot: s));
    final details = FadeSlideIn(index: 3, child: _DetailsPanel(party: p));

    return AppPage(
      title: p.name,
      subtitle: [
        switch (p.partyType) {
          'supplier' => 'Supplier',
          'both' => 'Customer and supplier',
          _ => 'Customer',
        },
        if (p.stateCode.isNotEmpty) stateName(p.stateCode),
      ].join(' · '),
      actions: [
        IconButton(
          tooltip: 'Edit party',
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => push(context, PartyFormScreen(party: p)),
        ),
        PopupMenuButton<String>(
          onSelected: (v) {
            if (v == 'statement') _shareSheet(p, s);
            if (v == 'delete') _delete(p, hasTxns);
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'statement', child: Text('$shareVerb statement')),
            if (p.isActive) const PopupMenuItem(value: 'delete', child: Text('Remove party')),
          ],
        ),
      ],
      children: [
        if (!p.isActive) _hiddenNote(p),
        LayoutBuilder(builder: (context, c) {
          if (c.maxWidth < 840) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              hero,
              const SizedBox(height: Space.lg),
              actions,
              ...duePanels,
              const SizedBox(height: Space.lg),
              ledgerPanel,
              const SizedBox(height: Space.lg),
              stats,
              const SizedBox(height: Space.lg),
              details,
            ]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                hero,
                const SizedBox(height: Space.lg),
                actions,
                ...duePanels,
                const SizedBox(height: Space.lg),
                ledgerPanel,
              ]),
            ),
            const SizedBox(width: Space.lg),
            SizedBox(
              width: 320,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                stats,
                const SizedBox(height: Space.lg),
                details,
              ]),
            ),
          ]);
        }),
      ],
    );
  }

  Widget _oldestButton(Party p, List<SettledLink> links) => OutlinedButton.icon(
        key: const Key('party-oldest'),
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, kTapTarget)),
        onPressed: () => allocateOldest(context, ref, p, links),
        icon: const Icon(Icons.history_rounded, size: 18),
        label: Text('Put ${inr(links.fold(0.0, (a, l) => a + l.amount))} on the oldest'),
      );

  /// A payment with money left on it; opens it to put the rest on invoices.
  Widget _advanceRow(BooksSnapshot s, Txn t) => PhoneListRow(
        key: ValueKey('advance-${t.id}'),
        divider: false,
        title: '${typeOf(t).shortLabel} ${docNumber(t)}'.trim(),
        subtitle: dateFmt(t.date),
        amount: inr(s.settled.free[t.id] ?? 0),
        onTap: () => openTxn(context, t),
      );

  Widget _setOffButton(Party p, BooksSnapshot s, double amount) => OutlinedButton.icon(
        key: const Key('party-set-off'),
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, kTapTarget)),
        onPressed: () => setOffDues(context, ref, p, s),
        icon: const Icon(Icons.sync_alt_rounded, size: 18),
        label: Text('Set off ${inr(amount)} against bills'),
      );

  /// Statement for the chosen dates: as a PDF, or to the party's WhatsApp.
  void _shareSheet(Party p, BooksSnapshot s) => showActionSheet(context,
      title: 'Statement, ${_period?.label.toLowerCase() ?? 'all dates'}',
      actions: [
        SheetAction(Icons.picture_as_pdf_outlined, '$shareVerb PDF', () => shareStatement(context, ref, p, s, period: _period)),
        SheetAction(Icons.chat_rounded, 'Send on WhatsApp', () => sendStatement(context, ref, p, s, period: _period),
            color: AppColors.positive),
      ]);

  /// Phone layout: a compact header with the balance and Remind, an action
  /// strip, open dues and the statement grouped by month.
  Widget _phone(
    BuildContext context,
    BooksSnapshot s,
    Party p,
    double bal,
    List<LedgerEntry> ledger,
    bool hasTxns,
    List<Txn> invoices,
    List<Txn> bills,
    List<Txn> overdue,
    DateTime today,
  ) {
    final isSupplier = p.partyType == 'supplier';
    final setOff = setOffAmount(s, invoices, bills);
    final advances = [for (final t in s.txns) if (t.partyId == p.id && s.settled.free.containsKey(t.id)) t];
    final oldestLinks = oldestFirstLinks(s, p);
    final openCount = bal >= 0 ? invoices.length : bills.length;
    final color = balanceColor(context, bal);
    final label = bal > 0.009
        ? 'Owes you'
        : bal < -0.009
            ? 'You owe'
            : 'All settled';
    final oldest = overdue.isEmpty ? null : overdue.first.dueDate;
    final openText = openCount == 0
        ? (bal.abs() > 0.009 ? 'From opening balance or an advance' : 'No open invoices or bills')
        : '$openCount open ${bal >= 0 ? (openCount == 1 ? 'invoice' : 'invoices') : (openCount == 1 ? 'bill' : 'bills')}'
            '${oldest == null ? '' : ' · oldest ${dueText(oldest, today).toLowerCase()}'}';
    final use = creditUse(bal, p.creditLimit);

    final header = Container(
      padding: const EdgeInsets.fromLTRB(kPhonePad, Space.md, kPhonePad, Space.md),
      decoration: BoxDecoration(
        color: context.panel,
        border: Border(bottom: BorderSide(color: context.line, width: 0.8)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          InitialsAvatar(p.name, radius: 22),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: context.tt.labelMedium?.copyWith(color: context.cs.onSurfaceVariant)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  inr(bal.abs()),
                  key: const Key('party-balance'),
                  style: context.tt.headlineSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w800,
                    fontFeatures: tabular,
                  ),
                ),
              ),
            ]),
          ),
          if (canRemind(s, p)) ...[
            const SizedBox(width: Space.sm),
            FilledButton.tonalIcon(
              key: const Key('party-remind'),
              onPressed: () => sendPaymentReminder(context, ref, p, s),
              style: FilledButton.styleFrom(minimumSize: const Size(0, kTapTarget)),
              icon: const Icon(Icons.notifications_active_outlined, size: 18),
              label: const Text('Remind'),
            ),
          ],
        ]),
        const SizedBox(height: Space.sm),
        Row(children: [
          Expanded(
            child: Text(openText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
          ),
          if (overdue.isNotEmpty) ...[
            const SizedBox(width: Space.sm),
            StatusChip('${overdue.length} overdue', tone: StatusTone.danger),
          ],
        ]),
        if (use != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            bal > p.creditLimit
                ? 'Over credit limit of ${inr(p.creditLimit)}'
                : '${inr(bal > 0 ? bal : 0)} of ${inr(p.creditLimit)} credit limit used',
            style: context.tt.bodySmall?.copyWith(
              color: use >= 1 ? AppColors.warning : context.cs.onSurfaceVariant,
              fontWeight: use >= 1 ? FontWeight.w700 : null,
            ),
          ),
          const SizedBox(height: 4),
          ProgressBar(value: use, color: use >= 1 ? AppColors.warning : AppColors.brand, height: 5),
        ],
      ]),
    );

    final strip = ActionStrip(actions: [
      if (p.phone.isNotEmpty) SheetAction(Icons.call_rounded, 'Call', () => callPhone(p.phone), color: AppColors.sky),
      SheetAction(
        Icons.chat_rounded,
        'WhatsApp',
        () => canRemind(s, p)
            ? sendPaymentReminder(context, ref, p, s)
            : shareOnWhatsApp(context, phone: p.phone, message: 'Hello ${p.name}, '),
        color: AppColors.positive,
      ),
      for (final type in paymentTypesFor(p, bal))
        SheetAction(
          type == TxnType.paymentIn ? Icons.south_west_rounded : Icons.north_east_rounded,
          type == TxnType.paymentIn ? 'Payment in' : 'Payment out',
          () => recordPaymentFor(context, p, bal, type: type),
          color: type == paymentTypeFor(p, bal) ? AppColors.brand : null,
        ),
      SheetAction(
        isSupplier ? Icons.shopping_bag_outlined : Icons.receipt_long_rounded,
        isSupplier ? 'New bill' : 'New sale',
        () => openNewTxn(context, isSupplier ? TxnType.purchaseBill : TxnType.saleInvoice, partyId: p.id),
        color: AppColors.violet,
      ),
    ]);

    Widget dues(String title, List<Txn> docs) {
      final total = docs.fold<double>(0, (a, t) => a + s.dueOf(t));
      return FormSection(
        title: title,
        trailing: Padding(
          padding: const EdgeInsets.only(right: Space.sm),
          child: Text(inr(total),
              style: context.tt.labelLarge?.copyWith(fontWeight: FontWeight.w800, fontFeatures: tabular)),
        ),
        dividers: false,
        children: [
          for (final t in docs)
            Row(children: [
              Expanded(
                child: PhoneListRow(
                  title: docName(t),
                  subtitle: [
                    dateFmt(t.date),
                    if (s.dueOf(t) < t.total - 0.009) 'of ${inr(t.total)}',
                  ].join(' · '),
                  amount: inr(s.dueOf(t)),
                  status: dueChip(t.dueDate, today),
                  onTap: () => openTxn(context, t),
                ),
              ),
              TextButton(
                key: ValueKey('collect-${t.id}'),
                style: TextButton.styleFrom(minimumSize: const Size(kTapTarget, kTapTarget)),
                onPressed: () => collectFor(context, t, s.dueOf(t)),
                child: Text(t.type == TxnType.saleInvoice.name ? 'Collect' : 'Pay'),
              ),
              const SizedBox(width: Space.xs),
            ]),
        ],
      );
    }

    final newestFirst = ledger.reversed.toList();
    final shown = _all ? newestFirst : newestFirst.take(15).toList();
    final mine = s.txns.where((t) => t.partyId == p.id && isActive(t)).toList();
    double sum(TxnType type) => mine.where((t) => typeOf(t) == type).fold(0.0, (a, t) => a + t.total);
    double cash(TxnType type) =>
        mine.where((t) => typeOf(t) == type).fold(0.0, (a, t) => a + t.total - t.discount);
    double paidAt(TxnType type) => mine.where((t) => typeOf(t) == type).fold(0.0, (a, t) => a + t.paid);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(p.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800, fontSize: 18)),
          Text(
            [partyTypeLabel(p.partyType), if (p.stateCode.isNotEmpty) stateName(p.stateCode)].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant),
          ),
        ]),
        actions: [
          IconButton(
            tooltip: 'Edit party',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => push(context, PartyFormScreen(party: p)),
          ),
          IconButton(
            key: const Key('party-more'),
            tooltip: 'More',
            icon: const Icon(Icons.more_vert_rounded),
            onPressed: () => showActionSheet(context, title: p.name, actions: [
              SheetAction(Icons.picture_as_pdf_outlined, '$shareVerb statement PDF',
                  () => shareStatement(context, ref, p, s, period: _period)),
              SheetAction(Icons.chat_rounded, 'Send statement on WhatsApp',
                  () => sendStatement(context, ref, p, s, period: _period), color: AppColors.positive),
              if (p.isActive)
                SheetAction(Icons.delete_outline_rounded, 'Remove party', () => _delete(p, hasTxns), destructive: true),
            ]),
          ),
          const SizedBox(width: Space.xs),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(snapshotProvider),
        child: ListView(
          padding: const EdgeInsets.only(bottom: Space.xxl),
          children: [
            if (!p.isActive) _hiddenNote(p),
            header,
            strip,
            if (setOff > 0.009)
              Padding(
                padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.sm),
                child: _setOffButton(p, s, setOff),
              ),
            if (oldestLinks.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.sm),
                child: _oldestButton(p, oldestLinks),
              ),
            if (advances.isNotEmpty)
              FormSection(title: 'Money not on any ${isSupplier ? 'bill' : 'invoice'}', children: [for (final t in advances) _advanceRow(s, t)]),
            if (invoices.isNotEmpty) dues('Unpaid invoices', invoices),
            if (bills.isNotEmpty) dues('Unpaid bills', bills),
            FormSection(
              title: 'Statement',
              trailing: TextButton.icon(
                key: const Key('statement-share'),
                style: TextButton.styleFrom(minimumSize: const Size(0, kTapTarget)),
                onPressed: () => _shareSheet(p, s),
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: const Text('Share'),
              ),
              dividers: false,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: StatementPeriodButton(period: _period, onChanged: (v) => setState(() => _period = v)),
                ),
                if (ledger.length <= 1 && ledger.every((e) => e.debit == 0 && e.credit == 0))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.xl, horizontal: kPhonePad),
                    child: Text(_period == null ? 'No transactions with ${p.name} yet' : 'No transactions in these dates',
                        textAlign: TextAlign.center,
                        style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
                  )
                else ...[
                  ...ledgerByMonth(context, shown),
                  if (newestFirst.length > 15)
                    TextButton(
                      onPressed: () => setState(() => _all = !_all),
                      child: Text(_all ? 'Show recent only' : 'Show all ${newestFirst.length} entries'),
                    ),
                ],
              ],
            ),
            FormSection(title: 'At a glance', dividers: false, children: [
              const SizedBox(height: 4),
              if (sum(TxnType.saleInvoice) > 0 || p.partyType != 'supplier') ...[
                AmountLine('Total sales', inr(sum(TxnType.saleInvoice))),
                AmountLine('Received', inr(cash(TxnType.paymentIn) + paidAt(TxnType.saleInvoice)),
                    color: AppColors.positive),
              ],
              if (sum(TxnType.purchaseBill) > 0 || p.partyType != 'customer') ...[
                AmountLine('Total purchases', inr(sum(TxnType.purchaseBill))),
                AmountLine('Paid', inr(cash(TxnType.paymentOut) + paidAt(TxnType.purchaseBill)),
                    color: AppColors.negative),
              ],
              const SizedBox(height: 4),
            ]),
            FormSection(title: 'Details', children: [
              if (p.phone.isNotEmpty)
                FieldTile(label: 'Phone', value: p.phone, icon: Icons.call_outlined, onTap: () => callPhone(p.phone)),
              if (p.email.isNotEmpty) FieldTile(label: 'Email', value: p.email, icon: null),
              FieldTile(label: 'GSTIN', value: p.gstin.isEmpty ? 'Unregistered' : p.gstin, icon: null),
              if (p.stateCode.isNotEmpty) FieldTile(label: 'State', value: stateName(p.stateCode), icon: null),
              if (p.billingAddress.isNotEmpty) FieldTile(label: 'Billing address', value: p.billingAddress, icon: null),
              if (p.shippingAddress.isNotEmpty)
                FieldTile(label: 'Shipping address', value: p.shippingAddress, icon: null),
              FieldTile(
                label: 'Credit period',
                value: creditPeriodLabel(p.creditDays),
                icon: null,
              ),
              if (p.creditLimit > 0) FieldTile(label: 'Credit limit', value: inr(p.creditLimit), icon: null),
              if (p.openingBalance.abs() > 0.009)
                FieldTile(
                  label: 'Opening balance',
                  value: '${inr(p.openingBalance.abs())} ${p.openingBalance > 0 ? 'to collect' : 'to pay'}',
                  caption: 'As of ${dateFmt(p.openingDate)}',
                  icon: null,
                ),
            ]),
          ],
        ),
      ),
    );
  }
}

class _BalanceHero extends StatelessWidget {
  const _BalanceHero({
    required this.party,
    required this.balance,
    required this.openCount,
    required this.overdue,
    required this.today,
  });

  final Party party;
  final double balance;
  final int openCount;
  final List<Txn> overdue;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final p = party;
    final bal = balance;
    final label = bal > 0.009
        ? 'Owes you'
        : bal < -0.009
            ? 'You owe'
            : 'All settled';
    final oldest = overdue.isEmpty ? null : overdue.first.dueDate;
    final open = openCount == 0
        ? (bal.abs() > 0.009 ? 'Balance carried from opening or advance' : 'No open invoices or bills')
        : '$openCount open ${bal >= 0 ? (openCount == 1 ? 'invoice' : 'invoices') : (openCount == 1 ? 'bill' : 'bills')}';
    final use = creditUse(bal, p.creditLimit);
    return HeroCard(
      gradient: balanceGradient(bal),
      padding: const EdgeInsets.all(Space.xl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), shape: BoxShape.circle),
            child: Text(_initials(p.name),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13)),
              const SizedBox(height: 2),
              AnimatedNumber(
                value: bal.abs(),
                format: inr,
                builder: (_, s) => MoneyText(s, size: 32, color: Colors.white),
              ),
            ]),
          ),
          if (overdue.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
              child: Text('${overdue.length} overdue',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
            ),
        ]),
        const SizedBox(height: Space.md),
        Text(
          oldest == null ? open : '$open · oldest ${dueText(oldest, today).toLowerCase()}',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.85)),
        ),
        if (use != null) ...[
          const SizedBox(height: Space.lg),
          Row(children: [
            Expanded(
              child: Text(
                bal > p.creditLimit
                    ? 'Over credit limit of ${inr(p.creditLimit)}'
                    : '${inr(bal > 0 ? bal : 0)} of ${inr(p.creditLimit)} credit limit used',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12.5),
              ),
            ),
            Text('${(use * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
          ]),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.pill),
            child: Row(children: [
              Expanded(
                flex: (use * 1000).round().clamp(1, 1000),
                child: Container(height: 6, color: use >= 1 ? const Color(0xFFFDE68A) : Colors.white),
              ),
              if (use < 1)
                Expanded(
                  flex: ((1 - use) * 1000).round().clamp(1, 1000),
                  child: Container(height: 6, color: Colors.white.withValues(alpha: 0.2)),
                ),
            ]),
          ),
        ],
      ]),
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts[1][0] : '')).toUpperCase();
  }
}

class _DueRow extends StatelessWidget {
  const _DueRow({required this.txn, required this.due, required this.today});
  final Txn txn;
  final double due;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final t = txn;
    final overdue = t.dueDate != null && daysPastDue(t.dueDate!, today) > 0;
    final soon = t.dueDate != null && !overdue && daysPastDue(t.dueDate!, today) >= -3;
    return InkWell(
      borderRadius: BorderRadius.circular(Radii.md),
      onTap: () => openTxn(context, t),
      child: Container(
        margin: const EdgeInsets.only(top: Space.xs),
        padding: const EdgeInsets.fromLTRB(Space.sm, Space.sm, 0, Space.sm),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: overdue ? AppColors.negative : Colors.transparent, width: 3)),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(docName(t), style: context.tt.titleSmall),
              const SizedBox(height: 2),
              Wrap(spacing: Space.sm, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(dateFmt(t.date), style: context.tt.bodySmall),
                if (t.dueDate != null) ...[
                  Badge2(
                    dueText(t.dueDate, today),
                    color: overdue
                        ? AppColors.negative
                        : soon
                            ? AppColors.warning
                            : context.cs.onSurfaceVariant,
                  ),
                ],
              ]),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(inr(due), style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular)),
            if (due < t.total - 0.009)
              Text('of ${inr(t.total)}', style: context.tt.bodySmall),
          ]),
          const SizedBox(width: Space.xs),
          TextButton(
            onPressed: () => collectFor(context, t, due),
            child: Text(t.type == TxnType.saleInvoice.name ? 'Collect' : 'Pay'),
          ),
        ]),
      ),
    );
  }
}

class _StatsPanel extends StatelessWidget {
  const _StatsPanel({required this.party, required this.snapshot});
  final Party party;
  final BooksSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final mine = s.txns.where((t) => t.partyId == party.id && isActive(t)).toList();
    double sum(Set<TxnType> types) =>
        mine.where((t) => types.contains(typeOf(t))).fold(0.0, (a, t) => a + t.total);
    // A payment's total includes its discount, which is not money.
    double cash(TxnType type) =>
        mine.where((t) => typeOf(t) == type).fold(0.0, (a, t) => a + t.total - t.discount);
    double paidAt(TxnType type) =>
        mine.where((t) => typeOf(t) == type).fold(0.0, (a, t) => a + t.paid);
    final sales = sum({TxnType.saleInvoice});
    final received = cash(TxnType.paymentIn) + paidAt(TxnType.saleInvoice);
    final purchases = sum({TxnType.purchaseBill});
    final paid = cash(TxnType.paymentOut) + paidAt(TxnType.purchaseBill);
    // Money handed over with an invoice or bill is a payment too.
    final payments = mine
        .where((t) => t.status == 'active' && (typeOf(t).isPayment || (hasDue(typeOf(t)) && t.paid > 0)))
        .toList();
    final lastPay = payments.isEmpty ? null : payments.first.date;
    final lastDoc = mine.isEmpty ? null : mine.first.date;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('At a glance', style: context.tt.titleMedium),
        const SizedBox(height: Space.sm),
        if (sales > 0 || party.partyType != 'supplier') ...[
          InfoRow('Total sales', inr(sales)),
          InfoRow('Received', inr(received), color: AppColors.positive),
        ],
        if (purchases > 0 || party.partyType != 'customer') ...[
          InfoRow('Total purchases', inr(purchases)),
          InfoRow('Paid', inr(paid), color: AppColors.negative),
        ],
        InfoRow('Last payment', lastPay == null ? 'None yet' : dateFmt(lastPay)),
        InfoRow('Last activity', lastDoc == null ? 'None yet' : dateFmt(lastDoc)),
      ]),
    );
  }
}

class _DetailsPanel extends StatelessWidget {
  const _DetailsPanel({required this.party});
  final Party party;

  @override
  Widget build(BuildContext context) {
    final p = party;
    Widget line(IconData icon, String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 18, color: context.cs.onSurfaceVariant),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: context.tt.bodySmall),
                const SizedBox(height: 1),
                SelectableText(value, style: context.tt.bodyMedium),
              ]),
            ),
          ]),
        );
    final rows = [
      if (p.phone.isNotEmpty) line(Icons.phone_outlined, 'Phone', p.phone),
      if (p.email.isNotEmpty) line(Icons.mail_outline_rounded, 'Email', p.email),
      line(Icons.verified_outlined, 'GSTIN', p.gstin.isEmpty ? 'Unregistered' : p.gstin),
      if (p.stateCode.isNotEmpty) line(Icons.place_outlined, 'State', stateName(p.stateCode)),
      if (p.billingAddress.isNotEmpty) line(Icons.home_work_outlined, 'Billing address', p.billingAddress),
      if (p.shippingAddress.isNotEmpty) line(Icons.local_shipping_outlined, 'Shipping address', p.shippingAddress),
      line(Icons.event_available_outlined, 'Credit period', creditPeriodLabel(p.creditDays)),
      if (p.creditLimit > 0) line(Icons.speed_rounded, 'Credit limit', inr(p.creditLimit)),
      if (p.openingBalance.abs() > 0.009)
        line(Icons.history_rounded, 'Opening balance',
            '${inr(p.openingBalance.abs())} ${p.openingBalance > 0 ? 'to collect' : 'to pay'} as of ${dateFmt(p.openingDate)}'),
    ];
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Details', style: context.tt.titleMedium),
        const SizedBox(height: Space.xs),
        ...rows,
      ]),
    );
  }
}

/// Debit / credit / balance table used for party and account statements.
/// It does not scroll by itself; place it inside a scrolling page.
class LedgerTable extends StatelessWidget {
  const LedgerTable({super.key, required this.entries, this.debitLabel = 'You gave', this.creditLabel = 'You got', this.party = true});
  final List<LedgerEntry> entries;
  final String debitLabel;
  final String creditLabel;

  /// Say who owes the balance (party statements).
  final bool party;

  @override
  Widget build(BuildContext context) {
    final head = context.tt.labelMedium?.copyWith(color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w700);
    final nums = context.tt.bodyMedium?.copyWith(fontFeatures: tabular);
    return Column(children: [
      Container(
        decoration: BoxDecoration(
          color: context.isDark ? AppColors.surfaceDark2 : AppColors.canvasLight,
          borderRadius: BorderRadius.circular(Radii.sm),
        ),
        padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
        child: Row(children: [
          Expanded(flex: 4, child: Text('Particulars', style: head)),
          Expanded(flex: 2, child: Text(debitLabel, textAlign: TextAlign.right, style: head)),
          Expanded(flex: 2, child: Text(creditLabel, textAlign: TextAlign.right, style: head)),
          Expanded(flex: 3, child: Text('Balance', textAlign: TextAlign.right, style: head)),
        ]),
      ),
      for (final e in entries)
        InkWell(
          onTap: e.txn == null ? null : () => openTxn(context, e.txn!),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.line))),
            child: Row(children: [
              Expanded(
                flex: 4,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.label, style: context.tt.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text(dateFmt(e.date), style: context.tt.bodySmall),
                ]),
              ),
              Expanded(
                  flex: 2,
                  child: Text(e.debit == 0 ? '' : inrPlain(e.debit), textAlign: TextAlign.right, style: nums)),
              Expanded(
                  flex: 2,
                  child: Text(e.credit == 0 ? '' : inrPlain(e.credit), textAlign: TextAlign.right, style: nums)),
              Expanded(
                flex: 3,
                child: Text(
                  party ? getGiveText(e.balance) : inrPlain(e.balance),
                  textAlign: TextAlign.right,
                  style: nums?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ]),
          ),
        ),
    ]);
  }
}
