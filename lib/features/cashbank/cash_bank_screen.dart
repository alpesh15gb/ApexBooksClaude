import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/business.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/repos.dart' show HasBalance;
import '../../data/txn_type.dart';
import '../../pdf/pdf_actions.dart';
import '../../pdf/statement_pdf.dart' show statementPeriod;
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/period.dart';
import '../nav.dart';
import '../parties/money_kit.dart';
import '../parties/party_detail_screen.dart' show LedgerTable;
import '../parties/party_insights.dart';
import '../sales/doc_actions.dart' show guarded;
import '../transactions/transfer_form_screen.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Dated balance changes of one account (or all of them when [accountId] is null).
List<(DateTime, double)> _changes(BooksSnapshot s, {int? accountId}) {
  final ids = accountId == null ? [for (final a in s.moneyAccounts) a.id] : [accountId];
  final out = <(DateTime, double)>[];
  for (final t in s.txns) {
    var d = 0.0;
    for (final id in ids) {
      d += accountDelta(t, id);
    }
    if (d.abs() > 0.004) out.add((t.date, d));
  }
  return out;
}

/// The money hub: what's in cash and every bank, how it moved, and quick
/// ways to deposit, withdraw or transfer. On a phone it is a list: the
/// totals in a strip, quick actions, one row per account and the latest
/// movements, with "Move money" as the floating button.
class CashBankScreen extends ConsumerWidget {
  const CashBankScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      loading: const Scaffold(body: SkeletonList()),
      builder: (s) {
        final today = DateTime.now();
        final accounts = s.moneyAccounts;
        double bal(Account a) => s.accountBalance[a.id] ?? 0;
        final total = accounts.fold<double>(0, (x, a) => x + bal(a));
        final cash = accounts.where((a) => a.kind == 'cash').fold<double>(0, (x, a) => x + bal(a));
        final banks = s.accounts.where((a) => a.kind != 'cash').toList();
        final cashAcc = s.accounts.where((a) => a.kind == 'cash').firstOrNull;
        final opening = accounts.fold<double>(0, (x, a) => x + a.openingBalance);
        final all = _changes(s);
        final trend = monthEndBalances(opening: opening, changes: all, today: today);
        final flows = monthlyFlows(changes: all, today: today);
        final thisMonth = flows.last;
        final recent = s.txns
            .where((t) => isActive(t) && accounts.any((a) => accountDelta(t, a.id) != 0 || t.toAccountId == a.id))
            .take(8)
            .toList();
        if (isPhone(context)) {
          return _CashBankPhone(s: s, total: total, cash: cash, cashAcc: cashAcc, banks: banks, recent: recent);
        }

        return AppPage(
          title: 'Cash & bank',
          subtitle: '${accounts.length} ${accounts.length == 1 ? 'account' : 'accounts'}',
          children: [
            FadeSlideIn(
              child: HeroCard(
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Cash and bank balance',
                          style: context.tt.bodyMedium?.copyWith(color: Colors.white.withValues(alpha: 0.85))),
                      const SizedBox(height: Space.xs),
                      AnimatedNumber(
                        value: total,
                        format: inr,
                        builder: (_, v) => MoneyText(v, size: 32, color: Colors.white),
                      ),
                      const SizedBox(height: Space.sm),
                      Text('Cash ${inr(cash)}  ·  Bank ${inr(total - cash)}',
                          style: context.tt.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.85))),
                      const SizedBox(height: Space.xs),
                      Text(
                        'This month: ${inr(thisMonth.$2)} in, ${inr(thisMonth.$3)} out',
                        style: context.tt.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.85)),
                      ),
                    ]),
                  ),
                  if (trend.any((v) => v != trend.first))
                    Sparkline(values: trend, color: Colors.white, height: 48, width: 110),
                ]),
              ),
            ),
            _BelowZeroNote(s: s),
            const SizedBox(height: Space.lg),
            FadeSlideIn(
              index: 1,
              child: AutoGrid(minItemWidth: 120, maxColumns: 6, children: [
                ActionTile(
                  icon: Icons.swap_horiz_rounded,
                  label: 'Move money',
                  onTap: () => push(context, const TransferFormScreen()),
                ),
                if (cashAcc != null && banks.isNotEmpty) ...[
                  ActionTile(
                    icon: Icons.south_west_rounded,
                    label: 'Deposit cash',
                    color: AppColors.positive,
                    onTap: () => push(context, TransferFormScreen(fromId: cashAcc.id, toId: banks.first.id)),
                  ),
                  ActionTile(
                    icon: Icons.north_east_rounded,
                    label: 'Withdraw cash',
                    color: AppColors.warning,
                    onTap: () => push(context, TransferFormScreen(fromId: banks.first.id, toId: cashAcc.id)),
                  ),
                ],
                ActionTile(
                  icon: Icons.call_received_rounded,
                  label: 'Payment in',
                  color: AppColors.positive,
                  onTap: () => openNewTxn(context, TxnType.paymentIn),
                ),
                ActionTile(
                  icon: Icons.call_made_rounded,
                  label: 'Payment out',
                  color: AppColors.negative,
                  onTap: () => openNewTxn(context, TxnType.paymentOut),
                ),
              ]),
            ),
            const SectionHeader('Accounts', subtitle: 'Tap one for its statement'),
            AutoGrid(minItemWidth: 260, maxColumns: 3, children: [
              for (final (i, a) in accounts.indexed)
                FadeSlideIn(
                  index: i + 2,
                  child: AccountCard(
                    account: a,
                    index: i,
                    balance: bal(a),
                    trend: monthEndBalances(
                      opening: a.openingBalance,
                      changes: _changes(s, accountId: a.id),
                      today: today,
                    ),
                    onTap: () => push(context, AccountStatementScreen(accountId: a.id)),
                  ),
                ),
              _AddAccountCard(onTap: () => push(context, const AccountFormScreen())),
            ]),
            _RemovedAccounts(s),
            const SectionHeader('Money in and out', subtitle: 'Last 6 months, all accounts'),
            Panel(
              child: flows.every((f) => f.$2 == 0 && f.$3 == 0)
                  ? const EmptyIllustration(
                      icon: Icons.swap_vert_rounded,
                      title: 'No money in or out yet',
                      message: 'Record a payment, a cash sale or an expense and it shows here month by month.',
                    )
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  _Legend(color: AppColors.positive, label: 'In'),
                  SizedBox(width: Space.lg),
                  _Legend(color: AppColors.negative, label: 'Out'),
                ]),
                const SizedBox(height: Space.md),
                BarChart(
                  points: [for (final f in flows) ChartPoint(_months[f.$1.month - 1], f.$2)],
                  second: [for (final f in flows) ChartPoint(_months[f.$1.month - 1], f.$3)],
                  color: AppColors.positive,
                  secondColor: AppColors.negative,
                  highlightLast: false,
                ),
              ]),
            ),
            const SectionHeader('Recent movements'),
            if (recent.isEmpty)
              const Panel(
                child: EmptyIllustration(
                  icon: Icons.receipt_long_rounded,
                  title: 'No money movements yet',
                  message: 'Payments, expenses and transfers will show here.',
                ),
              )
            else
              Panel(
                padding: const EdgeInsets.symmetric(vertical: Space.sm),
                child: Column(children: [
                  for (final t in recent) _MovementRow(t: t, s: s),
                ]),
              ),
          ],
        );
      },
    );
  }
}

/// Explains an account that shows less than nothing, which mostly means the
/// money it started with was never entered.
class _BelowZeroNote extends StatelessWidget {
  const _BelowZeroNote({required this.s});
  final BooksSnapshot s;

  @override
  Widget build(BuildContext context) {
    final low = s.accounts.where((a) => (s.accountBalance[a.id] ?? 0) < -0.009).toList();
    if (low.isEmpty) return const SizedBox.shrink();
    final a = low.first;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      child: Panel(
        key: const Key('below-zero'),
        elevated: false,
        color: AppColors.warning.withValues(alpha: 0.08),
        onTap: () => push(context, AccountFormScreen(account: a)),
        child: Row(children: [
          const Icon(Icons.info_outline_rounded, color: AppColors.warning),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${a.name} is below zero', style: context.tt.titleSmall),
              Text(
                a.openingBalance == 0
                    ? 'Enter the money it had when you started using ApexBooks.'
                    : 'Check its opening balance, or look for a payment recorded from the wrong account.',
                style: context.tt.bodySmall,
              ),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded),
        ]),
      ),
    );
  }
}

/// Accounts that were removed, folded away until asked for.
class _RemovedAccounts extends ConsumerWidget {
  const _RemovedAccounts(this.s);
  final BooksSnapshot s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final removed = s.allAccounts.where((a) => !a.isActive).toList();
    if (removed.isEmpty) return const SizedBox.shrink();
    final balances = accountBalances(removed, s.txns);
    return Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        key: const Key('removed-accounts'),
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: kPhonePad),
        title: Text('Removed accounts (${removed.length})', style: context.tt.titleSmall),
        children: [
          for (final a in removed)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: kPhonePad),
              title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('Balance ${inr(balances[a.id]!)}'),
              trailing: TextButton(
                onPressed: () => ref.read(accountRepoProvider).unhide(a.id),
                child: const Text('Show again'),
              ),
              onTap: () => push(context, AccountStatementScreen(accountId: a.id)),
            ),
        ],
      ),
    );
  }
}

class _RemovedNote extends ConsumerWidget {
  const _RemovedNote(this.account);
  final Account account;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(children: [
        Expanded(child: Text('This account was removed.', style: context.tt.bodyMedium)),
        TextButton(
          onPressed: () => ref.read(accountRepoProvider).unhide(account.id),
          child: const Text('Show again'),
        ),
      ]);
}

/// Phone layout of [CashBankScreen].
class _CashBankPhone extends ConsumerWidget {
  const _CashBankPhone({
    required this.s,
    required this.total,
    required this.cash,
    required this.cashAcc,
    required this.banks,
    required this.recent,
  });
  final BooksSnapshot s;
  final double total;
  final double cash;
  final Account? cashAcc;
  final List<Account> banks;
  final List<Txn> recent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = s.moneyAccounts;
    final cashAcc = this.cashAcc;
    return PhoneListScaffold(
      title: 'Cash & bank',
      actions: [
        IconButton(
          key: const Key('add-bank'),
          tooltip: 'Add bank account',
          icon: const Icon(Icons.add_card_rounded),
          onPressed: () => push(context, const AccountFormScreen()),
        ),
      ],
      onRefresh: () async => ref.invalidate(snapshotProvider),
      fab: PhoneFab(
        key: const Key('move-money'),
        label: 'Move money',
        icon: Icons.swap_horiz_rounded,
        onPressed: () => push(context, const TransferFormScreen()),
      ),
      header: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SummaryStrip(items: [
          SummaryItem('Total', inr(total), color: total < 0 ? AppColors.negative : null),
          SummaryItem('Cash', inr(cash), color: cash < 0 ? AppColors.negative : AppColors.positive),
          SummaryItem('Bank', inr(total - cash), color: total - cash < 0 ? AppColors.negative : AppColors.brand),
        ]),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kPhonePad),
          child: _BelowZeroNote(s: s),
        ),
        ActionStrip(actions: [
          if (cashAcc != null && banks.isNotEmpty) ...[
            SheetAction(Icons.south_west_rounded, 'Deposit',
                () => push(context, TransferFormScreen(fromId: cashAcc.id, toId: banks.first.id)),
                color: AppColors.positive),
            SheetAction(Icons.north_east_rounded, 'Withdraw',
                () => push(context, TransferFormScreen(fromId: banks.first.id, toId: cashAcc.id)),
                color: AppColors.warning),
          ],
          SheetAction(Icons.call_received_rounded, 'Payment in', () => openNewTxn(context, TxnType.paymentIn),
              color: AppColors.positive),
          SheetAction(Icons.call_made_rounded, 'Payment out', () => openNewTxn(context, TxnType.paymentOut),
              color: AppColors.negative),
        ]),
      ]),
      slivers: [
        SliverList.list(children: [
          PhoneGroupHeader('Accounts', trailing: '${accounts.length}'),
          for (final a in accounts)
            PhoneListRow(
              key: ValueKey('account-row-${a.id}'),
              title: shownName(a.name, a.isActive),
              subtitle: accountCaption(a),
              leading:
                  IconBadge(accountIcon(a), color: a.kind == 'cash' ? AppColors.positive : AppColors.brand, size: 40),
              amount: inr(s.accountBalance[a.id] ?? 0),
              amountColor: (s.accountBalance[a.id] ?? 0) < 0 ? AppColors.negative : null,
              onTap: () => push(context, AccountStatementScreen(accountId: a.id)),
            ),
          PhoneListRow(
            title: 'Add bank account',
            subtitle: 'Track a bank, UPI or wallet balance',
            leading: IconBadge(Icons.add_rounded, color: AppColors.brand, size: 40),
            onTap: () => push(context, const AccountFormScreen()),
          ),
          _RemovedAccounts(s),
          const PhoneGroupHeader('Recent movements'),
          if (recent.isEmpty)
            const Padding(
              padding: EdgeInsets.all(Space.lg),
              child: EmptyIllustration(
                icon: Icons.receipt_long_rounded,
                title: 'No money movements yet',
                message: 'Payments, expenses and transfers will show here.',
              ),
            )
          else
            for (final t in recent) _movement(context, t),
          const SizedBox(height: 88),
        ]),
      ],
    );
  }

  Widget _movement(BuildContext context, Txn t) {
    final type = typeOf(t);
    final party = t.partyId == null ? null : s.partyById[t.partyId];
    final from = s.accountById[t.accountId];
    final to = s.accountById[t.toAccountId];
    final isTransfer = type == TxnType.transfer;
    final delta = isTransfer ? 0.0 : s.moneyAccounts.fold<double>(0, (x, a) => x + accountDelta(t, a.id));
    final title = isTransfer
        ? '${from?.name ?? 'Account'} to ${to?.name ?? 'Account'}'
        : party?.name ?? [t.partyName, t.category, t.notes, type.label].firstWhere((v) => v.isNotEmpty);
    final where = isTransfer ? 'Transfer' : '${type.label} · ${from?.name ?? ''}';
    final color = isTransfer ? null : (delta >= 0 ? AppColors.positive : AppColors.negative);
    return PhoneListRow(
      title: title,
      subtitle: '$where · ${dateFmt(t.date)}',
      leading: IconBadge(
        isTransfer
            ? Icons.swap_horiz_rounded
            : delta >= 0
                ? Icons.south_west_rounded
                : Icons.north_east_rounded,
        color: color ?? AppColors.brand,
        size: 36,
      ),
      amount: isTransfer ? inr(t.total) : '${delta >= 0 ? '+ ' : '− '}${inr(delta.abs())}',
      amountColor: color,
      onTap: () => openTxn(context, t),
    );
  }
}

class _MovementRow extends StatelessWidget {
  const _MovementRow({required this.t, required this.s});
  final Txn t;
  final BooksSnapshot s;

  @override
  Widget build(BuildContext context) {
    final type = typeOf(t);
    final party = t.partyId == null ? null : s.partyById[t.partyId];
    final from = s.accountById[t.accountId];
    final to = s.accountById[t.toAccountId];
    final isTransfer = type == TxnType.transfer;
    final delta = isTransfer ? 0.0 : s.moneyAccounts.fold<double>(0, (x, a) => x + accountDelta(t, a.id));
    final title = isTransfer
        ? '${from?.name ?? 'Account'} → ${to?.name ?? 'Account'}'
        : party?.name ?? [t.partyName, t.category, t.notes, type.label].firstWhere((v) => v.isNotEmpty);
    final where = isTransfer ? 'Transfer' : '${type.label} · ${from?.name ?? ''}';
    final color = isTransfer
        ? context.cs.onSurface
        : delta >= 0
            ? AppColors.positive
            : AppColors.negative;
    return ListRow(
      dense: true,
      title: title,
      subtitle: '$where · ${dateFmt(t.date)}',
      leading: IconBadge(
        isTransfer
            ? Icons.swap_horiz_rounded
            : delta >= 0
                ? Icons.south_west_rounded
                : Icons.north_east_rounded,
        color: isTransfer ? AppColors.brand : color,
        size: 36,
      ),
      trailing: MoneyText(
        isTransfer ? inr(t.total) : '${delta >= 0 ? '+' : '−'}${inr(delta.abs())}',
        size: 15,
        color: color,
      ),
      onTap: () => openTxn(context, t),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 6),
        Text(label, style: context.tt.labelMedium),
      ]);
}

class _AddAccountCard extends StatelessWidget {
  const _AddAccountCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Panel(
        onTap: onTap,
        elevated: false,
        child: SizedBox(
          height: 112,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.add_card_rounded, color: context.cs.primary, size: 28),
            const SizedBox(height: Space.sm),
            Text('Add bank account', style: context.tt.titleSmall?.copyWith(color: context.cs.primary)),
            const SizedBox(height: 2),
            Text('Track every rupee in one place',
                style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
          ]),
        ),
      );
}

enum _StatementView { timeline, table }

/// One account's movements over a period, with a running balance and CSV export.
class AccountStatementScreen extends ConsumerStatefulWidget {
  const AccountStatementScreen({super.key, required this.accountId});
  final int accountId;

  @override
  ConsumerState<AccountStatementScreen> createState() => _AccountStatementScreenState();
}

class _AccountStatementScreenState extends ConsumerState<AccountStatementScreen> {
  Period _period = Period.of(PeriodPreset.thisMonth);
  _StatementView _view = _StatementView.timeline;

  Future<void> _export(Account a, List<LedgerEntry> entries) async {
    final rows = <List<Object?>>[
      ['Date', 'Details', 'Money in', 'Money out', 'Balance'],
      for (final e in entries)
        [dateShort(e.date), e.label, e.debit == 0 ? '' : e.debit, e.credit == 0 ? '' : e.credit, e.balance],
    ];
    final name = a.name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
    await shareTextFile('$name-statement-${dateShort(_period.from).replaceAll('/', '')}.csv', toCsv(rows));
  }

  Future<void> _pdf(Account a, List<LedgerEntry> entries) => guarded(context, () async {
        final business = await ref.read(businessProvider.future);
        await shareAccountStatement(business, a, entries, period: statementPeriod(_period.from, _period.to));
      });

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    return AsyncBody(
      value: snap,
      loading: const Scaffold(body: SkeletonList()),
      builder: (s) {
        final a = s.allAccounts.where((a) => a.id == widget.accountId).firstOrNull;
        if (a == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyIllustration(
              icon: Icons.account_balance_rounded,
              title: 'Account not found',
              message: 'It may have been removed.',
            ),
          );
        }
        final index = s.moneyAccounts.indexOf(a).clamp(0, s.moneyAccounts.length);
        final balance = s.accountBalance[a.id] ?? 0;
        final entries = accountStatement(a, s.txns, from: _period.from, to: _period.to);
        final body = entries.skip(1).toList();
        final inflow = body.fold<double>(0, (x, e) => x + e.debit);
        final outflow = body.fold<double>(0, (x, e) => x + e.credit);
        final closing = entries.isEmpty ? 0.0 : entries.last.balance;
        final openingBal = entries.isEmpty ? 0.0 : entries.first.balance;
        if (isPhone(context)) return _phone(context, s, a, entries, body, inflow, outflow, closing, openingBal, balance);

        return AppPage(
          title: shownName(a.name, a.isActive),
          subtitle: accountCaption(a),
          actions: [
            IconButton(
              tooltip: '$shareVerb statement (PDF)',
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: () => _pdf(a, entries),
            ),
            IconButton(
              tooltip: '$shareVerb statement (CSV)',
              icon: const Icon(Icons.file_download_outlined),
              onPressed: () => _export(a, entries),
            ),
            IconButton(
              tooltip: 'Edit account',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => push(context, AccountFormScreen(account: a)),
            ),
          ],
          children: [
            FadeSlideIn(
              child: AccountCard(account: a, index: index, balance: balance),
            ),
            if (!a.isActive) _RemovedNote(a),
            const SizedBox(height: Space.md),
            Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
              ActionPill(
                icon: Icons.swap_horiz_rounded,
                label: 'Move money from here',
                onPressed: () => push(context, TransferFormScreen(fromId: a.id)),
              ),
              ActionPill(
                icon: Icons.call_received_rounded,
                label: 'Payment in',
                onPressed: () => openNewTxn(context, TxnType.paymentIn),
              ),
              ActionPill(
                icon: Icons.call_made_rounded,
                label: 'Payment out',
                onPressed: () => openNewTxn(context, TxnType.paymentOut),
              ),
            ]),
            const SizedBox(height: Space.md),
            PeriodBar(period: _period, onChanged: (p) => setState(() => _period = p)),
            const SizedBox(height: Space.md),
            AutoGrid(minItemWidth: 160, maxColumns: 3, children: [
              StatCard(
                label: 'Money in',
                value: inr(inflow),
                icon: Icons.south_west_rounded,
                color: AppColors.positive,
                animateValue: inflow,
                formatValue: inr,
              ),
              StatCard(
                label: 'Money out',
                value: inr(outflow),
                icon: Icons.north_east_rounded,
                color: AppColors.negative,
                animateValue: outflow,
                formatValue: inr,
              ),
              StatCard(
                label: 'Closing balance',
                value: inr(closing),
                icon: Icons.account_balance_wallet_rounded,
                caption: 'Opening ${inr(openingBal)}',
              ),
            ]),
            const SizedBox(height: Space.lg),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('Movements', style: context.tt.titleMedium)),
                  PillToggle<_StatementView>(
                    options: const [(_StatementView.timeline, 'Timeline'), (_StatementView.table, 'Table')],
                    selected: _view,
                    onChanged: (v) => setState(() => _view = v),
                  ),
                ]),
                const SizedBox(height: Space.md),
                if (body.isEmpty)
                  const EmptyIllustration(
                    icon: Icons.event_busy_rounded,
                    title: 'No movements in this period',
                    message: 'Try another period above.',
                  )
                else if (_view == _StatementView.timeline)
                  LedgerTimeline(entries: entries, party: false)
                else
                  LedgerTable(entries: entries, debitLabel: 'In', creditLabel: 'Out', party: false),
              ]),
            ),
          ],
        );
      },
    );
  }

  Widget _phone(BuildContext context, BooksSnapshot s, Account a, List<LedgerEntry> entries, List<LedgerEntry> body,
      double inflow, double outflow, double closing, double openingBal, double balance) {
    final rows = <Widget>[];
    DateTime? day;
    for (final e in body.reversed) {
      final d = dateOnly(e.date);
      if (d != day) {
        day = d;
        rows.add(PhoneGroupHeader(dateFmt(d)));
      }
      final isIn = e.debit > 0;
      final color = isIn ? AppColors.positive : AppColors.negative;
      rows.add(PhoneListRow(
        title: e.label,
        subtitle: e.txn == null ? null : typeOf(e.txn!).label,
        leading: IconBadge(isIn ? Icons.south_west_rounded : Icons.north_east_rounded, color: color, size: 36),
        amount: '${isIn ? '+ ' : '− '}${inr(isIn ? e.debit : e.credit)}',
        amountColor: color,
        status: Text('Bal ${inr(e.balance)}',
            style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
        onTap: e.txn == null ? null : () => openTxn(context, e.txn!),
      ));
    }
    return PhoneListScaffold(
      title: shownName(a.name, a.isActive),
      actions: [
        IconButton(
          key: const Key('statement-pdf'),
          tooltip: '$shareVerb statement (PDF)',
          icon: const Icon(Icons.picture_as_pdf_outlined),
          onPressed: () => _pdf(a, entries),
        ),
        IconButton(
          key: const Key('statement-export'),
          tooltip: '$shareVerb statement (CSV)',
          icon: const Icon(Icons.file_download_outlined),
          onPressed: () => _export(a, entries),
        ),
        IconButton(
          tooltip: 'Edit account',
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => push(context, AccountFormScreen(account: a)),
        ),
      ],
      onRefresh: () async => ref.invalidate(snapshotProvider),
      header: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(kPhonePad, Space.md, kPhonePad, 0),
          child: Row(children: [
            IconBadge(accountIcon(a), color: AppColors.brand, size: 40),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(accountCaption(a), style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
                FittedBox(
                  alignment: Alignment.centerLeft,
                  fit: BoxFit.scaleDown,
                  child: Text(inr(balance),
                      key: const Key('account-balance'),
                      style: context.tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800, fontFeatures: tabular)),
                ),
              ]),
            ),
          ]),
        ),
        if (!a.isActive) Padding(padding: const EdgeInsets.symmetric(horizontal: kPhonePad), child: _RemovedNote(a)),
        ActionStrip(actions: [
          SheetAction(Icons.swap_horiz_rounded, 'Move money', () => push(context, TransferFormScreen(fromId: a.id))),
          SheetAction(Icons.call_received_rounded, 'Payment in', () => openNewTxn(context, TxnType.paymentIn),
              color: AppColors.positive),
          SheetAction(Icons.call_made_rounded, 'Payment out', () => openNewTxn(context, TxnType.paymentOut),
              color: AppColors.negative),
        ]),
        SummaryStrip(items: [
          SummaryItem('Money in', inr(inflow), color: AppColors.positive),
          SummaryItem('Money out', inr(outflow), color: AppColors.negative),
          SummaryItem('Closing', inr(closing)),
        ]),
      ]),
      filterBar: Padding(
        padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.sm),
        child: PeriodBar(period: _period, onChanged: (p) => setState(() => _period = p)),
      ),
      empty: body.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(Space.lg),
              child: EmptyIllustration(
                icon: Icons.event_busy_rounded,
                title: 'No movements in this period',
                message: 'Opening balance ${inr(openingBal)}. Try another period above.',
              ),
            )
          : null,
      slivers: [
        SliverList.list(children: [
          ...rows,
          Padding(
            padding: const EdgeInsets.fromLTRB(kPhonePad, Space.md, kPhonePad, Space.xl),
            child: Text('Opening balance ${inr(openingBal)} on ${dateFmt(_period.from)}',
                style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
          ),
        ]),
      ],
    );
  }

}

final _ifscPattern = RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$');

/// Add or edit a bank account (or rename the cash account), with a live
/// preview of the card it becomes.
class AccountFormScreen extends ConsumerStatefulWidget {
  const AccountFormScreen({super.key, this.account});
  final Account? account;

  @override
  ConsumerState<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends ConsumerState<AccountFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.account?.name ?? '');
  late final _bank = TextEditingController(text: widget.account?.bankName ?? '');
  late final _number = TextEditingController(text: widget.account?.accountNumber ?? '');
  late final _ifsc = TextEditingController(text: widget.account?.ifsc ?? '');
  late final _upi = TextEditingController(text: widget.account?.upiId ?? '');
  late final _opening = TextEditingController(
      text: (widget.account?.openingBalance ?? 0) == 0 ? '' : numInput(widget.account!.openingBalance.abs()));
  late bool _overdrawn = (widget.account?.openingBalance ?? 0) < 0;
  bool _saving = false;
  late final String _baseline;

  /// Whether this account's details are the ones printed on invoices; null
  /// until the user decides.
  bool? _onInvoices;

  bool get _isCash => widget.account?.kind == 'cash';

  String _signature() => [
        for (final c in [_name, _bank, _number, _ifsc, _upi, _opening]) c.text,
        _overdrawn,
        _onInvoices,
      ].join('|');

  double get _openingValue => _overdrawn ? -parseAmount(_opening.text) : parseAmount(_opening.text);

  @override
  void initState() {
    super.initState();
    _baseline = _signature();
  }

  @override
  void dispose() {
    for (final c in [_name, _bank, _number, _ifsc, _upi, _opening]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _digits => _number.text.replaceAll(' ', '').trim();

  /// On for the account invoices already print, and for a new account when
  /// the profile has no bank details yet.
  bool _printed(BusinessProfile b) =>
      _onInvoices ??
      (widget.account == null
          ? !b.hasBankDetails
          : b.showBankDetails && b.hasBankDetails && b.accountNo == widget.account!.accountNumber);

  /// Copies the details to the business profile, which invoices print from.
  Future<void> _saveToInvoices(BusinessProfile b) async {
    if (_isCash || _digits.isEmpty) return;
    final repo = ref.read(settingsRepoProvider);
    if (_printed(b)) {
      await repo.saveBusiness(b.copyWith(
        bankName: _bank.text.trim(),
        accountNo: _digits,
        ifsc: _ifsc.text.trim().toUpperCase(),
        accountHolder: b.accountHolder.isEmpty ? b.name : b.accountHolder,
        showBankDetails: true,
      ));
    } else if (_onInvoices == false && b.accountNo == _digits) {
      await repo.set('business.showBankDetails', '0');
    }
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final int id;
    try {
      final business = await ref.read(settingsRepoProvider).business();
      id = await ref.read(accountRepoProvider).save(AccountsCompanion(
            id: widget.account == null ? const Value.absent() : Value(widget.account!.id),
            name: Value(_name.text.trim()),
            kind: Value(_isCash ? 'cash' : 'bank'),
            bankName: Value(_bank.text.trim()),
            accountNumber: Value(_number.text.replaceAll(' ', '').trim()),
            ifsc: Value(_ifsc.text.trim().toUpperCase()),
            upiId: Value(_upi.text.trim()),
            openingBalance: Value(_openingValue),
          ));
      await _saveToInvoices(business);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    Navigator.pop(context, id);
    showSnack(context, widget.account == null ? 'Bank account added' : 'Account saved');
  }

  Future<void> _delete() async {
    final a = widget.account!;
    final snap = await ref.read(snapshotProvider.future);
    if (!mounted) return;
    void refuse(double balance) => showSnack(
        context,
        balance > 0
            ? '${a.name} still has ${inr(balance)}. Move it to another account first.'
            : '${a.name} is ${inr(-balance)} below zero. Bring it to zero first.');
    final balance = snap.accountBalance[a.id] ?? 0;
    if (balance.abs() > 0.009) return refuse(balance);
    final used = snap.txns.any((t) => t.accountId == a.id || t.toAccountId == a.id);
    final ok = await confirmDialog(context,
        title: 'Remove ${a.name}?',
        message: used
            ? 'This account has transactions, so it will be hidden from lists. Its history stays, and you can show it again from Cash & bank.'
            : 'This account will be removed.',
        confirm: 'Remove',
        destructive: true);
    if (!ok) return;
    try {
      await ref.read(accountRepoProvider).deactivate(a.id);
    } on HasBalance catch (e) {
      if (mounted) refuse(e.balance);
      return;
    }
    if (!mounted) return;
    final nav = Navigator.of(context);
    nav.pop();
    await nav.maybePop();
  }

  Widget _preview(BuildContext context) {
    final name = _name.text.trim().isEmpty ? (_isCash ? 'Cash in hand' : 'Bank account') : _name.text.trim();
    final bank = _bank.text.trim();
    final number = _number.text.replaceAll(' ', '');
    final opening = _openingValue;
    return AnimatedContainer(
      duration: Motion.medium,
      height: 150,
      padding: const EdgeInsets.all(Space.xl),
      decoration: BoxDecoration(
        gradient: _isCash ? AppGradients.tint(AppColors.positive) : AppGradients.brand,
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(_isCash ? Icons.payments_rounded : Icons.account_balance_rounded, color: Colors.white),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Text(bank.isEmpty ? name : bank,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
            if (_ifsc.text.trim().isNotEmpty)
              Text(_ifsc.text.trim().toUpperCase(),
                  style: context.tt.labelSmall?.copyWith(color: Colors.white.withValues(alpha: 0.8))),
          ]),
          const Spacer(),
          if (number.isNotEmpty)
            Text(maskAccount(number),
                style: context.tt.titleMedium
                    ?.copyWith(color: Colors.white, letterSpacing: 2, fontFeatures: tabular)),
          const SizedBox(height: Space.xs),
          Row(children: [
            Expanded(
              child: Text(bank.isEmpty ? '' : name,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.85))),
            ),
            Text('Opening ${inr(opening)}',
                style: context.tt.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.85))),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.account == null;
    final business = ref.watch(businessProvider).value ?? const BusinessProfile();
    final form = Form(
      key: _form,
      onChanged: () => setState(() {}),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.xxxl),
        children: [
          FadeSlideIn(child: _preview(context)),
          const SizedBox(height: Space.lg),
          FadeSlideIn(
            index: 1,
            child: Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Account', style: context.tt.titleMedium),
                const SizedBox(height: Space.md),
                TextFormField(
                  controller: _name,
                  autofocus: isNew,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Display name *', hintText: 'e.g. HDFC Current'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a name' : null,
                ),
                if (!_isCash) ...[
                  const SizedBox(height: Space.md),
                  TextFormField(
                    controller: _bank,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Bank name', hintText: 'e.g. HDFC Bank'),
                  ),
                ],
              ]),
            ),
          ),
          if (!_isCash) ...[
            const SizedBox(height: Space.lg),
            FadeSlideIn(
              index: 2,
              child: Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Bank details', style: context.tt.titleMedium),
                  const SizedBox(height: 2),
                  Text('Optional.',
                      style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
                  const SizedBox(height: Space.md),
                  TextFormField(
                    controller: _number,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]'))],
                    decoration: const InputDecoration(labelText: 'Account number'),
                  ),
                  const SizedBox(height: Space.md),
                  TextFormField(
                    controller: _ifsc,
                    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      labelText: 'IFSC',
                      hintText: 'e.g. HDFC0001234',
                      suffixIcon: _ifscPattern.hasMatch(_ifsc.text.trim().toUpperCase())
                          ? const Icon(Icons.check_circle_rounded, color: AppColors.positive)
                          : null,
                    ),
                    validator: (v) {
                      final s = (v ?? '').trim().toUpperCase();
                      if (s.isEmpty) return null;
                      return _ifscPattern.hasMatch(s) ? null : 'IFSC looks wrong (e.g. HDFC0001234)';
                    },
                  ),
                  const SizedBox(height: Space.md),
                  TextFormField(
                    controller: _upi,
                    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'UPI ID', hintText: 'e.g. business@hdfcbank'),
                    validator: (v) {
                      final s = (v ?? '').trim();
                      if (s.isEmpty) return null;
                      return s.contains('@') ? null : 'A UPI ID looks like name@bank';
                    },
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      key: const Key('account-on-invoices'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Print this account on invoices'),
                      subtitle: Text(_digits.isEmpty
                          ? 'Enter the account number first'
                          : 'Customers see the bank name, account number and IFSC'),
                      value: _digits.isNotEmpty && _printed(business),
                      onChanged: _digits.isEmpty ? null : (v) => setState(() => _onInvoices = v),
                    ),
                  ),
                ]),
              ),
            ),
          ],
          const SizedBox(height: Space.lg),
          FadeSlideIn(
            index: 3,
            child: Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Opening balance', style: context.tt.titleMedium),
                const SizedBox(height: 2),
                Text('What was in this account when you started using ApexBooks.',
                    style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
                const SizedBox(height: Space.md),
                AmountField(controller: _opening, label: _overdrawn ? 'Overdrawn by' : 'Opening balance'),
                if (!_isCash || _overdrawn)
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      key: const Key('account-overdrawn'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('The account was overdrawn'),
                      subtitle: const Text('For an overdraft or cash credit account that started below zero'),
                      value: _overdrawn,
                      onChanged: (v) => setState(() => _overdrawn = v),
                    ),
                  ),
              ]),
            ),
          ),
          if (!isNew && !_isCash) ...[
            const SizedBox(height: Space.xl),
            Center(
              child: TextButton.icon(
                onPressed: _delete,
                style: TextButton.styleFrom(foregroundColor: AppColors.negative),
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Remove this account'),
              ),
            ),
          ],
        ],
      ),
    );
    final wide = MediaQuery.sizeOf(context).width >= 840;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
      },
      child: UnsavedGuard(isDirty: () => !_saving && _signature() != _baseline, child: Scaffold(
        appBar: AppBar(title: Text(isNew ? 'Add bank account' : 'Edit account')),
        body: wide
            ? Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: form),
              )
            : form,
        bottomNavigationBar: StickyActionBar(
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: GradientButton(
                label: isNew ? 'Add account' : 'Save changes',
                icon: Icons.check_rounded,
                expand: true,
                onPressed: _saving ? null : _save,
              ),
            ),
          ),
        ),
      )),
    );
  }
}
