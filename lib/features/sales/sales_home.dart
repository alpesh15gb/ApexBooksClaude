import 'package:material_ui/material_ui.dart';

import 'doc_list.dart';
import 'sales_logic.dart';

/// Entry screen of the Sales section: invoices, estimates, challans,
/// payments in and credit notes in one place, with a summary of this
/// month's sales and what is unpaid or overdue.
class SalesHome extends StatelessWidget {
  const SalesHome({super.key, this.initialTab = SalesTab.invoices});

  final SalesTab initialTab;

  @override
  Widget build(BuildContext context) => DocBrowser(
        title: 'Sales',
        subtitle: 'Invoices, estimates, challans and payments',
        tabs: [for (final t in SalesTab.values) DocTab(t.label, t.type)],
        initialTab: initialTab.index,
      );
}
