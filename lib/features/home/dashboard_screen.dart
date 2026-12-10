import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../widgets/common.dart';
import '../cashbank/cash_bank_screen.dart';
import '../items/item_list_screen.dart';
import '../nav.dart';
import '../parties/party_list_screen.dart';
import '../settings/settings_screen.dart';
import '../transactions/txn_list_screen.dart';
import '../transactions/txn_tile.dart';
import 'quick_create_sheet.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final business = ref.watch(businessProvider).value;
    final snap = ref.watch(snapshotProvider);
    final showLowStock = ref.watch(prefsProvider).value?.lowStockWarning ?? true;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(business?.name ?? 'ApexBooks', overflow: TextOverflow.ellipsis),
            Text(fyLabel(DateTime.now()),
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'All transactions',
            icon: const Icon(Icons.search),
            onPressed: () => push(context, const TxnListScreen()),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => push(context, const SettingsScreen()),
          ),
        ],
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final sum = s.summary;
          final recent = s.txns.take(15).toList();
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(snapshotProvider),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: _BigStat(
                          label: "You'll collect",
                          value: inr(sum.toCollect),
                          color: AppColors.positive,
                          icon: Icons.south_west,
                          onTap: () => push(context, const PartyListScreen(filter: PartyFilter.toCollect)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _BigStat(
                          label: "You'll pay",
                          value: inr(sum.toPay),
                          color: AppColors.negative,
                          icon: Icons.north_east,
                          onTap: () => push(context, const PartyListScreen(filter: PartyFilter.toPay)),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          _MiniStat(
                              label: 'Cash & Bank',
                              value: inrShort(sum.cashBank),
                              onTap: () => push(context, const CashBankScreen())),
                          _MiniStat(
                              label: 'Sales (month)',
                              value: inrShort(sum.salesMonth),
                              onTap: () => push(context, const TxnListScreen(type: TxnType.saleInvoice))),
                          _MiniStat(
                              label: 'Purchases',
                              value: inrShort(sum.purchasesMonth),
                              onTap: () => push(context, const TxnListScreen(type: TxnType.purchaseBill))),
                          _MiniStat(
                              label: 'Expenses',
                              value: inrShort(sum.expensesMonth),
                              onTap: () => push(context, const TxnListScreen(type: TxnType.expense))),
                        ],
                      ),
                    ),
                  ),
                ),
                if (sum.overdueCount > 0 || (showLowStock && sum.lowStockCount > 0))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (sum.overdueCount > 0)
                          ActionChip(
                            avatar: const Icon(Icons.warning_amber, color: AppColors.negative, size: 18),
                            label: Text('${sum.overdueCount} overdue invoice${sum.overdueCount == 1 ? '' : 's'}'),
                            onPressed: () => push(context,
                                const TxnListScreen(type: TxnType.saleInvoice, onlyOverdue: true)),
                          ),
                        if (showLowStock && sum.lowStockCount > 0)
                          ActionChip(
                            avatar: const Icon(Icons.inventory, color: AppColors.warning, size: 18),
                            label: Text('${sum.lowStockCount} item${sum.lowStockCount == 1 ? '' : 's'} low on stock'),
                            onPressed: () => push(context, const ItemListScreen(lowStockOnly: true)),
                          ),
                      ],
                    ),
                  ),
                SectionTitle('Quick actions',
                    trailing: TextButton(
                        onPressed: () => showQuickCreate(context), child: const Text('See all'))),
                QuickActionGrid(
                  types: const [
                    TxnType.saleInvoice,
                    TxnType.paymentIn,
                    TxnType.estimate,
                    TxnType.saleReturn,
                    TxnType.purchaseBill,
                    TxnType.paymentOut,
                    TxnType.expense,
                  ],
                  onPicked: (t) => openNewTxn(context, t),
                  extra: QuickExtraTile(
                    data: QuickTileData(Icons.apps, AppColors.brand, 'More',
                        () => showQuickCreate(context)),
                  ),
                ),
                const SectionTitle('Sales, last 6 months'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
                      child: SalesBars(data: sum.monthlySales),
                    ),
                  ),
                ),
                SectionTitle('Recent transactions',
                    trailing: TextButton(
                        onPressed: () => push(context, const TxnListScreen()),
                        child: const Text('See all'))),
                if (recent.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: EmptyState(
                      icon: Icons.receipt_long,
                      title: 'No transactions yet',
                      message: 'Tap New Sale to create your first GST invoice.',
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < recent.length; i++) ...[
                            if (i > 0) const Divider(height: 1, indent: 72),
                            TxnTile(txn: recent[i], snapshot: s),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _BigStat extends StatelessWidget {
  const _BigStat({required this.label, required this.value, required this.color, required this.icon, this.onTap});
  final String label;
  final String value;
  final Color color;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 16, color: color),
                    const SizedBox(width: 6),
                    Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
        ),
      );
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value, this.onTap});
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 4),
                Text(label,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      );
}

/// Minimal bar chart, no external chart package needed.
class SalesBars extends StatelessWidget {
  const SalesBars({super.key, required this.data});
  final List<MapEntry<DateTime, double>> data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final maxV = data.fold<double>(0, (m, e) => e.value > m ? e.value : m);
    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final e in data)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(e.value == 0 ? '' : inrShort(e.value),
                        style: const TextStyle(fontSize: 10), maxLines: 1),
                    const SizedBox(height: 4),
                    Container(
                      height: maxV <= 0 ? 2 : (e.value <= 0 ? 2 : 100 * e.value / maxV),
                      decoration: BoxDecoration(
                        color: e == data.last ? cs.primary : cs.primary.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(monthYear(e.key).split(' ').first,
                        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shared by other screens that show a document list section.
String partyOrCategory(BooksSnapshot s, int? partyId) =>
    partyId == null ? '' : (s.partyById[partyId]?.name ?? '');
