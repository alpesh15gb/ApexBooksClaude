// Captures every main screen at phone sizes and records layout errors
// (overflows etc.) per screen. Local tool, not part of CI:
//   SHOTS_DIR=/tmp/shots flutter test tool/phone_audit_shots_test.dart
import 'dart:io';

import 'package:apexbooks/app/create_sheet.dart';
import 'package:apexbooks/app/more_screen.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/cashbank/cash_bank_screen.dart';
import 'package:apexbooks/features/items/item_detail_screen.dart';
import 'package:apexbooks/features/items/item_form_screen.dart';
import 'package:apexbooks/features/items/item_list_screen.dart';
import 'package:apexbooks/features/nav.dart';
import 'package:apexbooks/features/onboarding/business_form_screen.dart';
import 'package:apexbooks/features/parties/party_detail_screen.dart';
import 'package:apexbooks/features/parties/party_form_screen.dart';
import 'package:apexbooks/features/parties/party_list_screen.dart';
import 'package:apexbooks/features/purchases/purchases_home.dart';
import 'package:apexbooks/features/reports/business_reports.dart';
import 'package:apexbooks/features/reports/gst_report_screens.dart';
import 'package:apexbooks/features/reports/reports_screen.dart';
import 'package:apexbooks/features/sales/sales_home.dart';
import 'package:apexbooks/features/settings/backup_screen.dart';
import 'package:apexbooks/features/settings/settings_screen.dart';
import 'package:apexbooks/features/transactions/expense_form_screen.dart';
import 'package:apexbooks/features/transactions/payment_form_screen.dart';
import 'package:apexbooks/features/transactions/transfer_form_screen.dart';
import 'package:apexbooks/features/transactions/txn_detail_screen.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/features/transactions/txn_list_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'shots/demo_seed.dart';
import 'shots/shots.dart';

final _dir = Platform.environment['SHOTS_DIR'] ?? '/tmp/shots';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  setUpAll(loadShotFonts);

  for (final (label, size, theme) in [
    ('360', phoneSmall, 'light'),
    ('390', phoneLarge, 'light'),
    ('360-dark', phoneSmall, 'dark'),
  ]) {
    testWidgets('phone audit $label', (tester) async {
      setScreen(tester, size);
      final db = memoryDb();
      await seedDemoBooks(db);
      final txns = await db.select(db.txns).get();
      final sale = txns.firstWhere((t) => t.type == TxnType.saleInvoice.name && t.paid == 0);
      final party = (await db.select(db.parties).get()).first;
      final item = (await db.select(db.items).get()).first;

      final errors = <String, List<String>>{};
      var current = 'start';
      final old = FlutterError.onError;
      FlutterError.onError = (d) {
        final msg = d.exceptionAsString().split('\n').first;
        (errors[current] ??= []).add(msg);
      };

      await pumpShotApp(tester, db, theme: theme);
      Future<void> shot(String name) async {
        current = name;
        await settle(tester);
        await capture(tester, '$_dir/$label', name);
      }

      Future<void> open(String name, Widget screen) async {
        current = name;
        final ctx = appNavContext(tester);
        push(ctx, screen);
        await shot(name);
        Navigator.of(appNavContext(tester)).popUntil((r) => r.isFirst);
        await settle(tester);
      }

      await shot('01-home');
      final bar = find.byKey(const Key('bottom-bar'));
      for (final (tab, n) in [('Sales', '02-sales-tab'), ('Parties', '03-parties-tab'), ('More', '04-more-tab')]) {
        await tester.tap(find.descendant(of: bar, matching: find.text(tab)));
        await shot(n);
      }
      await tester.tap(find.descendant(of: bar, matching: find.text('Home')));
      await settle(tester);

      current = '05-create-sheet';
      showCreateSheet(appNavContext(tester));
      await shot('05-create-sheet');
      Navigator.of(appNavContext(tester)).popUntil((r) => r.isFirst);
      await settle(tester);

      final screens = <(String, Widget)>[
        ('10-sales-home', const SalesHome()),
        ('11-sale-detail', TxnDetailScreen(txnId: sale.id)),
        ('12-new-sale', const TxnFormScreen(type: TxnType.saleInvoice)),
        ('14-estimates', const TxnListScreen(type: TxnType.estimate)),
        ('20-purchases-home', const PurchasesHome()),
        ('21-new-purchase', const TxnFormScreen(type: TxnType.purchaseBill)),
        ('22-expense-form', const ExpenseFormScreen(type: TxnType.expense)),
        ('23-items', const ItemListScreen()),
        ('24-item-detail', ItemDetailScreen(itemId: item.id)),
        ('25-item-form', const ItemFormScreen()),
        ('30-parties', const PartyListScreen()),
        ('31-party-detail', PartyDetailScreen(partyId: party.id)),
        ('32-party-form', const PartyFormScreen(defaultType: 'customer')),
        ('33-payment-in', const PaymentFormScreen(type: TxnType.paymentIn)),
        ('34-cash-bank', const CashBankScreen()),
        ('35-transfer', const TransferFormScreen()),
        ('40-reports', const ReportsScreen()),
        ('41-profit-loss', const ProfitLossReport()),
        ('42-gstr3b', const Gstr3bScreen()),
        ('43-gstr1', const Gstr1Screen()),
        ('44-day-book', const DayBookReport()),
        ('45-sales-report', const RegisterReport(side: TxnSide.sale)),
        ('46-party-balances', const PartyBalancesReport()),
        ('47-stock-summary', const StockSummaryReport()),
        ('48-cash-flow', const CashFlowReport()),
        ('50-settings', const SettingsScreen()),
        ('51-backup', const BackupScreen()),
        ('52-more', const MoreScreen()),
        (
          '53-business-profile',
          const BusinessFormScreen(
            initial: BusinessProfile(
              name: 'Shree Traders',
              gstin: '27AAPFU0939F1ZV',
              stateCode: '27',
              phone: '9820012345',
              address: '12 Market Road, Pune',
            ),
          ),
        ),
      ];
      for (final (n, w) in screens) {
        await open(n, w);
      }

      // A filled invoice form (a copy of a saved one), top and bottom.
      current = '13-sale-form-filled';
      push(appNavContext(tester), TxnFormScreen(type: TxnType.saleInvoice, convertFromIdForCopy: sale.id));
      await shot('13-sale-form-filled');
      await tester.drag(find.byType(ListView).first, const Offset(0, -2000));
      await shot('13b-sale-form-filled-bottom');
      Navigator.of(appNavContext(tester)).popUntil((r) => r.isFirst);
      await settle(tester);

      FlutterError.onError = old;
      final report = StringBuffer();
      for (final e in errors.entries) {
        report.writeln('${e.key}: ${e.value.toSet().join(' | ')}');
      }
      File('$_dir/$label/errors.txt').writeAsStringSync(report.toString());
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });
  }
}
