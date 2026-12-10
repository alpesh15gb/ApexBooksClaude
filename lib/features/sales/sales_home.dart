import 'package:material_ui/material_ui.dart';

import '../../data/txn_type.dart';
import '../transactions/txn_list_screen.dart';

/// Entry screen of the Sales section (area 1, see docs/REDESIGN.md).
/// Placeholder from the foundation: shows sale invoices until area 1
/// replaces it with the full sales hub. Keep the class name.
class SalesHome extends StatelessWidget {
  const SalesHome({super.key});

  @override
  Widget build(BuildContext context) => const TxnListScreen(type: TxnType.saleInvoice);
}
