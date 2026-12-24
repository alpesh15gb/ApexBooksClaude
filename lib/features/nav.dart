import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/command_palette.dart' as palette;
import '../app/create_sheet.dart';
import '../app/sections.dart';
import '../data/db.dart';
import '../data/txn_type.dart';
import '../ui/unsaved.dart';
import '../widgets/responsive.dart';
import 'items/item_detail_screen.dart';
import 'items/item_form_screen.dart';
import 'parties/party_detail_screen.dart';
import 'parties/party_form_screen.dart';
import 'transactions/expense_form_screen.dart';
import 'transactions/payment_form_screen.dart';
import 'transactions/transfer_form_screen.dart';
import 'transactions/txn_detail_screen.dart';
import 'transactions/txn_form_screen.dart';

// Routing API for the whole app. Screens never build routes themselves:
// they call these functions, so the shell decides where a screen opens
// (inside the content pane on desktop, full screen on phones).
//
// This file is shared and owned by the lead (docs/REDESIGN.md). Areas ask
// for a new entry point here instead of pushing routes directly.

/// Opens [screen] on top of the current one. On desktop it opens inside the
/// content pane, keeping the sidebar; on phones it covers the bottom bar.
///
/// Document forms use the full width of the pane, like a sheet of paper
/// with a wide item grid; they centre their own content.
Future<T?> push<T>(BuildContext context, Widget screen) => Navigator.of(context)
    .push<T>(MaterialPageRoute(builder: (_) => isDocForm(screen) ? screen : WideFrame(child: screen)));

/// Create and edit screens for documents, which lay themselves out.
bool isDocForm(Widget screen) =>
    screen is TxnFormScreen ||
    screen is PaymentFormScreen ||
    screen is ExpenseFormScreen ||
    screen is TransferFormScreen;

/// Switches the shell to a top-level section. On phones, sections that are
/// not in the bottom bar open as a normal screen instead.
void goSection(BuildContext context, AppSection section) {
  if (isWide(context) || AppSection.mobileTabs.contains(section) || section == AppSection.home) {
    ProviderScope.containerOf(context, listen: false).read(sectionProvider.notifier).go(section);
    popToFirst(Navigator.of(context));
  } else {
    push(context, section.build());
  }
}

/// Shows the "Create" menu (all document types plus new party / item).
Future<void> showCreateMenu(BuildContext context, {BuildContext? host}) =>
    showCreateSheet(context, host: host);

/// Opens the command palette (search and jump).
Future<void> openSearch(BuildContext context) => palette.showCommandPalette(context);

/// Opens the right "new" form for a document type, started with a party or
/// an item when given.
Future<void> openNewTxn(BuildContext context, TxnType type, {int? partyId, int? itemId}) async {
  context = await _leaveSettings(context, type);
  if (!context.mounted) return;
  if (type.hasItems) {
    return push(context, TxnFormScreen(type: type, partyId: partyId, itemId: itemId));
  }
  if (type.isPayment) {
    return push(context, PaymentFormScreen(type: type, partyId: partyId));
  }
  if (type == TxnType.transfer) return push(context, const TransferFormScreen());
  return push(context, ExpenseFormScreen(type: type));
}

/// A new document started from Settings opens in the section it belongs to,
/// so the sidebar doesn't keep showing Settings. Returns where to open it.
Future<BuildContext> _leaveSettings(BuildContext context, TxnType type) async {
  final scope = ProviderScope.containerOf(context, listen: false);
  if (!isWide(context) || scope.read(sectionProvider) != AppSection.settings) return context;
  final section = switch (type) {
    TxnType.transfer => AppSection.cashBank,
    _ when type.side == TxnSide.sale => AppSection.sales,
    _ => AppSection.purchases,
  };
  final key = scope.read(sectionNavigatorsProvider)[section]!;
  scope.read(sectionProvider.notifier).go(section);
  // The section may not have been opened yet; its navigator comes with the
  // next frame.
  if (key.currentContext == null) await WidgetsBinding.instance.endOfFrame;
  final target = key.currentContext;
  return target != null && target.mounted ? target : context;
}

/// Opens the edit form for an existing document.
Future<void> editTxn(BuildContext context, Txn t) {
  final type = TxnType.parse(t.type);
  if (type.hasItems) return push(context, TxnFormScreen(type: type, editId: t.id));
  if (type.isPayment) return push(context, PaymentFormScreen(type: type, editId: t.id));
  if (type == TxnType.transfer) return push(context, TransferFormScreen(editId: t.id));
  return push(context, ExpenseFormScreen(type: type, editId: t.id));
}

Future<void> openTxn(BuildContext context, Txn t) => push(context, TxnDetailScreen(txnId: t.id));

Future<void> openParty(BuildContext context, int partyId) =>
    push(context, PartyDetailScreen(partyId: partyId));

Future<void> openItem(BuildContext context, int itemId) => push(context, ItemDetailScreen(itemId: itemId));

Future<Object?> openNewParty(BuildContext context, {String type = 'customer', String? name}) =>
    push(context, PartyFormScreen(defaultType: type, initialName: name));

Future<Object?> openNewItem(BuildContext context, {String? name}) =>
    push(context, ItemFormScreen(initialName: name));
