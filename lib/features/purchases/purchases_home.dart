import 'package:material_ui/material_ui.dart';

import '../../data/txn_type.dart';
import '../transactions/txn_list_screen.dart';

/// Entry screen of the Purchases section (area 2, see docs/REDESIGN.md).
/// Placeholder from the foundation: shows purchase bills until area 2
/// replaces it with the purchases and expenses hub. Keep the class name.
class PurchasesHome extends StatelessWidget {
  const PurchasesHome({super.key});

  @override
  Widget build(BuildContext context) => const TxnListScreen(type: TxnType.purchaseBill);
}
