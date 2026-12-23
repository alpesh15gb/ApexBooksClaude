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
import '../features/transactions/recycle_bin_screen.dart';
import '../features/transactions/txn_list_screen.dart';
import '../ui/ui.dart';
import '../widgets/common.dart';
import 'sections.dart';

/// Phone-only launcher for everything that is not in the bottom bar: grouped
/// rows: the business and settings, then Purchases and Items, money and reports.
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final business = ref.watch(businessProvider).value;
    final companies = ref.watch(companyManagerProvider);
    final SyncService? sync = ref.watch(syncServiceProvider);

    Widget section(AppSection s, Color c, String subtitle) => MenuRow(
          title: s.label,
          subtitle: subtitle,
          icon: s.selectedIcon,
          color: c,
          onTap: () => goSection(context, s),
        );

    Widget docRow(TxnType t, String label) => MenuRow(
          title: label,
          icon: iconFor(t),
          color: colorFor(t),
          onTap: () => push(context, _hubFor(t)),
        );

    const gap = SizedBox(height: Space.lg);

    return AppPage(
      title: 'More',
      children: [
        FadeSlideIn(
          child: PhoneCard(children: [
            MenuRow(
              key: const Key('more-business'),
              leading: InitialsAvatar(business?.name ?? 'A', radius: 20),
              title: business?.name ?? 'Your business',
              subtitle: (business?.gstin.isNotEmpty ?? false) ? 'GSTIN ${business!.gstin}' : 'Business profile',
              onTap: () => goSection(context, AppSection.settings),
            ),
            section(AppSection.settings, AppColors.inkSoft, 'Invoices, print formats, theme and data'),
            if (companies != null)
              ListenableBuilder(
                listenable: companies,
                builder: (context, _) => MenuRow(
                  key: const Key('more-companies'),
                  icon: Icons.swap_horiz_rounded,
                  color: AppColors.brand,
                  title: 'Switch company',
                  subtitle: '${companyCount(companies.companies.length)} · add or open another',
                  onTap: () => showCompanySwitcher(context, ref),
                ),
              ),
            if (sync != null)
              ListenableBuilder(
                listenable: sync,
                builder: (context, _) => MenuRow(
                  key: const Key('more-account'),
                  icon: syncIcon(sync),
                  color: syncColor(sync),
                  title: sync.signedIn ? (sync.email ?? 'Your account') : 'Sign in',
                  subtitle: sync.signedIn ? '${syncShortLabel(sync)} · account and sign out' : syncSummary(sync),
                  onTap: () => showAccountMenu(context),
                ),
              ),
          ]),
        ),
        gap,
        FadeSlideIn(
          index: 1,
          child: PhoneCard(title: 'Buy and stock', children: [
            section(AppSection.purchases, AppColors.negative, 'Bills, payments out, orders and expenses'),
            section(AppSection.items, AppColors.violet, 'Products, services and stock'),
          ]),
        ),
        gap,
        FadeSlideIn(
          index: 2,
          child: PhoneCard(title: 'Money and reports', children: [
            section(AppSection.cashBank, AppColors.accent, 'Cash in hand, bank accounts and cheques'),
            section(AppSection.reports, AppColors.brand, 'Profit and loss, GST returns, day book'),
            MenuRow(
              key: const Key('more-backup'),
              title: 'Backup',
              subtitle: 'Save a copy or restore your books',
              icon: Icons.cloud_sync_rounded,
              color: AppColors.sky,
              onTap: () => push(context, const BackupScreen()),
            ),
            MenuRow(
              key: const Key('more-bin'),
              title: 'Recycle bin',
              subtitle: 'Bring back documents you deleted',
              icon: Icons.delete_outline_rounded,
              color: AppColors.inkSoft,
              onTap: () => push(context, const RecycleBinScreen()),
            ),
          ]),
        ),
        gap,
        FadeSlideIn(
          index: 3,
          child: PhoneCard(title: 'Sales documents', children: [
            docRow(TxnType.saleInvoice, 'Sale invoices'),
            docRow(TxnType.paymentIn, 'Payments in'),
            docRow(TxnType.estimate, 'Estimates and quotations'),
            docRow(TxnType.deliveryChallan, 'Delivery challans'),
            docRow(TxnType.saleReturn, 'Credit notes'),
          ]),
        ),
        gap,
        FadeSlideIn(
          index: 4,
          child: PhoneCard(title: 'Purchase and money', children: [
            docRow(TxnType.purchaseBill, 'Purchase bills'),
            docRow(TxnType.paymentOut, 'Payments out'),
            docRow(TxnType.purchaseOrder, 'Purchase orders'),
            docRow(TxnType.purchaseReturn, 'Debit notes'),
            docRow(TxnType.expense, 'Expenses'),
            docRow(TxnType.otherIncome, 'Other income'),
          ]),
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
