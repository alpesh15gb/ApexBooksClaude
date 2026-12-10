import 'package:material_ui/material_ui.dart';

import '../../data/txn_type.dart';
import '../cashbank/cash_bank_screen.dart';
import '../nav.dart';
import '../settings/backup_screen.dart';
import '../settings/settings_screen.dart';
import '../transactions/txn_list_screen.dart';
import '../transactions/txn_tile.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    Widget typeTile(TxnType t, {String? label}) => ListTile(
          leading: Icon(iconFor(t), color: colorFor(t)),
          title: Text(label ?? t.label),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => push(context, TxnListScreen(type: t)),
        );
    Widget header(String s) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
          child: Text(s,
              style: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(color: Theme.of(context).colorScheme.primary)),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        children: [
          header('SALE'),
          typeTile(TxnType.saleInvoice, label: 'Sale Invoices'),
          typeTile(TxnType.paymentIn),
          typeTile(TxnType.estimate, label: 'Estimates / Quotations'),
          typeTile(TxnType.deliveryChallan, label: 'Delivery Challans'),
          typeTile(TxnType.saleReturn, label: 'Credit Notes (Sale Returns)'),
          header('PURCHASE'),
          typeTile(TxnType.purchaseBill, label: 'Purchase Bills'),
          typeTile(TxnType.paymentOut),
          typeTile(TxnType.purchaseOrder, label: 'Purchase Orders'),
          typeTile(TxnType.purchaseReturn, label: 'Debit Notes (Purchase Returns)'),
          header('MONEY'),
          typeTile(TxnType.expense, label: 'Expenses'),
          typeTile(TxnType.otherIncome),
          ListTile(
            leading: const Icon(Icons.account_balance_outlined),
            title: const Text('Cash & Bank'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => push(context, const CashBankScreen()),
          ),
          header('APP'),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('Settings'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => push(context, const SettingsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('Backup & Restore'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => push(context, const BackupScreen()),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
