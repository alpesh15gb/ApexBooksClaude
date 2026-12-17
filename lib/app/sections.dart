import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/cashbank/cash_bank_screen.dart';
import '../features/home/dashboard_screen.dart';
import '../features/items/item_list_screen.dart';
import '../features/parties/party_list_screen.dart';
import '../features/purchases/purchases_home.dart';
import '../features/reports/reports_screen.dart';
import '../features/sales/sales_home.dart';
import '../features/settings/settings_screen.dart';
import 'more_screen.dart';

/// Top-level places in the app. The shell shows them in the desktop sidebar
/// and (for [mobileTabs]) in the phone bottom bar. Each one opens the
/// "entry screen" owned by a work area (see docs/REDESIGN.md). Areas may
/// rewrite those screens freely but must keep the class names.
enum AppSection {
  home('Home', Icons.space_dashboard_outlined, Icons.space_dashboard_rounded),
  sales('Sales', Icons.receipt_long_outlined, Icons.receipt_long_rounded),
  purchases('Purchases', Icons.shopping_bag_outlined, Icons.shopping_bag_rounded),
  parties('Parties', Icons.people_alt_outlined, Icons.people_alt_rounded),
  items('Items', Icons.inventory_2_outlined, Icons.inventory_2_rounded),
  cashBank('Cash & Bank', Icons.account_balance_wallet_outlined, Icons.account_balance_wallet_rounded),
  reports('Reports', Icons.insights_outlined, Icons.insights_rounded),
  settings('Settings', Icons.tune_outlined, Icons.tune_rounded),
  more('More', Icons.grid_view_outlined, Icons.grid_view_rounded);

  const AppSection(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// Builds the section's entry screen.
  Widget build() => switch (this) {
        AppSection.home => const DashboardScreen(),
        AppSection.sales => const SalesHome(),
        AppSection.purchases => const PurchasesHome(),
        AppSection.parties => const PartyListScreen(),
        AppSection.items => const ItemListScreen(),
        AppSection.cashBank => const CashBankScreen(),
        AppSection.reports => const ReportsScreen(),
        AppSection.settings => const SettingsScreen(),
        AppSection.more => const MoreScreen(),
      };

  /// Sections in the desktop sidebar, grouped. [more] is phone-only.
  static const sidebarGroups = <(String?, List<AppSection>)>[
    (null, [home]),
    ('Money', [sales, purchases, cashBank]),
    ('Records', [parties, items]),
    ('Insights', [reports]),
  ];

  /// Phone bottom bar, left and right of the centre Create button.
  static const mobileTabs = [home, sales, parties, more];
}

class SectionNotifier extends Notifier<AppSection> {
  @override
  AppSection build() => AppSection.home;
  void go(AppSection s) => state = s;
}

/// Each section's own navigator on desktop, so a screen can open in another
/// section than the one showing.
final sectionNavigatorsProvider = Provider<Map<AppSection, GlobalKey<NavigatorState>>>(
    (ref) => {for (final s in AppSection.values) s: GlobalKey<NavigatorState>()});

/// The section the shell is showing.
final sectionProvider = NotifierProvider<SectionNotifier, AppSection>(SectionNotifier.new);
