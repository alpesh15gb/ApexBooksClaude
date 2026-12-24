import 'package:material_ui/material_ui.dart';

import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../sales/doc_list.dart';
import '../sales/doc_list_phone.dart';
import '../sales/sales_logic.dart';

/// List of documents of one type (or all of them), with summary, search,
/// status chips, date grouping and swipe actions. Other areas open it with
/// the same signature as before.
class TxnListScreen extends StatelessWidget {
  const TxnListScreen({super.key, this.type, this.onlyOverdue = false, this.dueSoon = false});

  final TxnType? type;
  final bool onlyOverdue;

  /// Opens on what falls due in the next 7 days.
  final bool dueSoon;

  @override
  Widget build(BuildContext context) => DocBrowser(
        title: type == null
            ? 'All transactions'
            : onlyOverdue
                ? 'Overdue ${type == TxnType.purchaseBill ? 'bills' : 'invoices'}'
                : isPhone(context)
                    ? docListTitle(type!)
                    : type!.label,
        type: type,
        initialStatus: onlyOverdue
            ? StatusFilter.overdue
            : dueSoon
                ? StatusFilter.dueSoon
                : StatusFilter.all,
      );
}
