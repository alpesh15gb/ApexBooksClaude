import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/providers.dart';
import '../data/sync/sync_service.dart';
import '../data/txn_type.dart';
import '../features/account/account_menu.dart';
import '../features/account/sign_in_screen.dart';
import '../features/companies/company_switcher.dart';
import '../features/nav.dart';
import '../features/purchases/purchase_logic.dart';
import '../features/purchases/purchases_home.dart';
import '../features/sales/sales_home.dart';
import '../features/sales/sales_logic.dart';
import '../features/settings/backup_screen.dart';
import '../features/transactions/txn_list_screen.dart';
import '../ui/ui.dart';
import '../widgets/common.dart';
import 'sections.dart';

/// Phone-only launcher for everything that is not in the bottom bar.
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final business = ref.watch(businessProvider).value;
    final companies = ref.watch(companyManagerProvider);
    final SyncService? sync = ref.watch(syncServiceProvider);

    Widget docRow(TxnType t, String label) => ListRow(
      dense: true,
      title: label,
      leading: IconBadge(iconFor(t), color: colorFor(t), size: 34),
      trailing: Icon(Icons.chevron_right_rounded, color: context.cs.onSurfaceVariant),
      onTap: () => push(context, _hubFor(t)),
    );

    return AppPage(
      title: 'More',
      children: [
        FadeSlideIn(
          child: Panel(
            onTap: () => goSection(context, AppSection.settings),
            child: Row(
              children: [
                InitialsAvatar(business?.name ?? 'A', radius: 24),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(business?.name ?? '', style: context.tt.titleMedium),
                      Text(
                        (business?.gstin.isNotEmpty ?? false) ? 'GSTIN ${business!.gstin}' : 'Business profile',
                        style: context.tt.bodySmall,
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: context.cs.onSurfaceVariant),
              ],
            ),
          ),
        ),
        if (sync != null)
          FadeSlideIn(
            child: Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: ListenableBuilder(
                listenable: sync,
                builder: (context, _) => Panel(
                  padding: const EdgeInsets.symmetric(vertical: Space.xs),
                  child: ListRow(
                    key: const Key('more-account'),
                    dense: true,
                    leading: IconBadge(syncIcon(sync), color: syncColor(sync), size: 34),
                    title: sync.signedIn ? (sync.email ?? 'Your account') : 'Sign in',
                    subtitle: sync.signedIn ? '${syncShortLabel(sync)} · account and sign out' : syncSummary(sync),
                    trailing: Icon(Icons.chevron_right_rounded, color: context.cs.onSurfaceVariant),
                    onTap: () => showAccountMenu(context),
                  ),
                ),
              ),
            ),
          ),
        if (companies != null)
          FadeSlideIn(
            child: Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: ListenableBuilder(
                listenable: companies,
                builder: (context, _) => Panel(
                  padding: const EdgeInsets.symmetric(vertical: Space.xs),
                  child: ListRow(
                    key: const Key('more-companies'),
                    dense: true,
                    leading: const IconBadge(Icons.swap_horiz_rounded, color: AppColors.brand, size: 34),
                    title: 'Switch company',
                    subtitle: '${companyCount(companies.companies.length)} · add or open another',
                    trailing: Icon(Icons.chevron_right_rounded, color: context.cs.onSurfaceVariant),
                    onTap: () => showCompanySwitcher(context, ref),
                  ),
                ),
              ),
            ),
          ),
        const SectionHeader('Workspace'),
        FadeSlideIn(
          index: 1,
          child: AutoGrid(
            minItemWidth: 100,
            spacing: Space.sm,
            children: [
              for (final (s, c) in [
                (AppSection.items, AppColors.violet),
                (AppSection.purchases, AppColors.negative),
                (AppSection.cashBank, AppColors.accent),
                (AppSection.reports, AppColors.brand),
                (AppSection.settings, AppColors.inkSoft),
              ])
                ActionTile(icon: s.selectedIcon, color: c, label: s.label, onTap: () => goSection(context, s)),
              ActionTile(
                icon: Icons.cloud_sync_rounded,
                color: AppColors.sky,
                label: 'Backup',
                onTap: () => push(context, const BackupScreen()),
              ),
            ],
          ),
        ),
        const SectionHeader('Sales documents'),
        FadeSlideIn(
          index: 2,
          child: Panel(
            padding: const EdgeInsets.symmetric(vertical: Space.xs),
            child: Column(
              children: [
                docRow(TxnType.saleInvoice, 'Sale invoices'),
                docRow(TxnType.paymentIn, 'Payments in'),
                docRow(TxnType.estimate, 'Estimates and quotations'),
                docRow(TxnType.deliveryChallan, 'Delivery challans'),
                docRow(TxnType.saleReturn, 'Credit notes'),
              ],
            ),
          ),
        ),
        const SectionHeader('Purchase and money'),
        FadeSlideIn(
          index: 3,
          child: Panel(
            padding: const EdgeInsets.symmetric(vertical: Space.xs),
            child: Column(
              children: [
                docRow(TxnType.purchaseBill, 'Purchase bills'),
                docRow(TxnType.paymentOut, 'Payments out'),
                docRow(TxnType.purchaseOrder, 'Purchase orders'),
                docRow(TxnType.purchaseReturn, 'Debit notes'),
                docRow(TxnType.expense, 'Expenses'),
                docRow(TxnType.otherIncome, 'Other income'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The redesigned hub for a document type, opened on its tab; plain list otherwise.
Widget _hubFor(TxnType t) {
  for (final tab in SalesTab.values) {
    if (tab.type == t) return SalesHome(initialTab: tab);
  }
  for (final tab in PurchaseTab.values) {
    if (tab.type == t) return PurchasesHome(initialTab: tab);
  }
  return TxnListScreen(type: t);
}
