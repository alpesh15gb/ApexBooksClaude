import 'package:material_ui/material_ui.dart';

import '../data/db.dart';
import '../data/txn_type.dart';
import '../widgets/responsive.dart';
import 'transactions/expense_form_screen.dart';
import 'transactions/payment_form_screen.dart';
import 'transactions/transfer_form_screen.dart';
import 'transactions/txn_detail_screen.dart';
import 'transactions/txn_form_screen.dart';

Future<T?> push<T>(BuildContext context, Widget screen) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => WideFrame(child: screen)));

/// Opens the right "new" form for a document type.
Future<void> openNewTxn(BuildContext context, TxnType type, {int? partyId}) {
  if (type.hasItems) {
    return push(context, TxnFormScreen(type: type, partyId: partyId));
  }
  if (type.isPayment) {
    return push(context, PaymentFormScreen(type: type, partyId: partyId));
  }
  if (type == TxnType.transfer) return push(context, const TransferFormScreen());
  return push(context, ExpenseFormScreen(type: type));
}

/// Opens the edit form for an existing document.
Future<void> editTxn(BuildContext context, Txn t) {
  final type = TxnType.parse(t.type);
  if (type.hasItems) return push(context, TxnFormScreen(type: type, editId: t.id));
  if (type.isPayment) return push(context, PaymentFormScreen(type: type, editId: t.id));
  if (type == TxnType.transfer) return push(context, TransferFormScreen(editId: t.id));
  return push(context, ExpenseFormScreen(type: type, editId: t.id));
}

Future<void> openTxn(BuildContext context, Txn t) =>
    push(context, TxnDetailScreen(txnId: t.id));
