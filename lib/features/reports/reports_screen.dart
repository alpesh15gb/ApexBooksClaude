import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../data/txn_type.dart';
import '../../widgets/common.dart';
import '../cashbank/cash_bank_screen.dart';
import '../nav.dart';
import '../parties/party_list_screen.dart';
import '../transactions/txn_list_screen.dart';
import 'business_reports.dart';
import 'gst_report_screens.dart';

class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isRoot = !Navigator.of(context).canPop();
    Widget tile(IconData icon, Color color, String title, String subtitle, Widget screen) => ListTile(
          leading: TileIcon(icon, color: color),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => push(context, screen),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Reports'), automaticallyImplyLeading: !isRoot),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const SectionTitle('Transactions'),
          tile(Icons.trending_up, AppColors.positive, 'Sales report', 'Invoices, credit notes and what is unpaid',
              const RegisterReport(side: TxnSide.sale)),
          tile(Icons.shopping_cart_outlined, AppColors.brand, 'Purchase report', 'Bills, debit notes and what you owe',
              const RegisterReport(side: TxnSide.purchase)),
          tile(Icons.menu_book_outlined, AppColors.accent, 'Day book', 'Every entry for a day or period', const DayBookReport()),
          tile(Icons.list_alt, AppColors.accent, 'All transactions', 'Search and filter every entry', const TxnListScreen()),
          const SectionTitle('Parties'),
          tile(Icons.account_balance_wallet_outlined, AppColors.positive, 'All parties balance', 'Who owes you and whom you owe',
              const PartyBalancesReport()),
          tile(Icons.person_search_outlined, AppColors.brand, 'Party statement', 'Open a party to see and share its ledger',
              const PartyListScreen(filter: PartyFilter.all)),
          const SectionTitle('Items and stock'),
          tile(Icons.inventory_2_outlined, AppColors.brand, 'Stock summary', 'Quantity and value of every product',
              const StockSummaryReport()),
          tile(Icons.warning_amber_outlined, AppColors.warning, 'Low stock', 'Items at or below their alert level',
              const StockSummaryReport(lowOnly: true)),
          tile(Icons.bar_chart, AppColors.positive, 'Item-wise sales', 'Quantity and value sold per item',
              const ItemWiseReport(side: TxnSide.sale)),
          tile(Icons.stacked_bar_chart, AppColors.brand, 'Item-wise purchases', 'Quantity and value bought per item',
              const ItemWiseReport(side: TxnSide.purchase)),
          const SectionTitle('Accounts'),
          tile(Icons.insights, AppColors.positive, 'Profit & Loss', 'Sales, cost of goods, expenses and profit',
              const ProfitLossReport()),
          tile(Icons.receipt_outlined, AppColors.negative, 'Expense report', 'Spending by category', const CategoryReport()),
          tile(Icons.savings_outlined, AppColors.positive, 'Other income report', 'Income other than sales',
              const CategoryReport(type: TxnType.otherIncome)),
          tile(Icons.account_balance_outlined, AppColors.brand, 'Cash & bank', 'Balances and account statements',
              const CashBankScreen()),
          const SectionTitle('GST'),
          tile(Icons.description_outlined, AppColors.brand, 'GSTR-1', 'Outward supplies: B2B, B2C, notes and HSN summary',
              const Gstr1Screen()),
          tile(Icons.request_quote_outlined, AppColors.accent, 'GSTR-3B', 'Output tax, input credit and tax to pay',
              const Gstr3bScreen()),
        ],
      ),
    );
  }
}
