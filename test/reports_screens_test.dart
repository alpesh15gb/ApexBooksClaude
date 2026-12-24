// Report screens: periods, quarterly filing, warnings, and exports that
// follow the filter.
import 'dart:io';

import 'package:apexbooks/core/format.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/gst_filing.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/reports/business_reports.dart';
import 'package:apexbooks/features/reports/gst_report_screens.dart';
import 'package:apexbooks/features/reports/profit_stock_reports.dart';
import 'package:apexbooks/features/reports/report_kit.dart';
import 'package:apexbooks/features/reports/report_pdf.dart';
import 'package:apexbooks/features/reports/reports_screen.dart';
import 'package:apexbooks/features/transactions/txn_list_screen.dart';
import 'package:apexbooks/pdf/invoice_pdf.dart' show PdfFonts;
import 'package:apexbooks/ui/ui.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull, Column;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_flow_test.dart' show memoryDb, pumpScreen;

const _phone = Size(360, 2400);
const _gstin = '27AAPFU0939F1ZV';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  Future<AppDatabase> books({bool registered = true}) async {
    final db = memoryDb();
    await SettingsRepo(db).setMany({
      'business.name': 'Asha Stores',
      'business.stateCode': '27',
      if (registered) 'business.gstin': _gstin,
    });
    return db;
  }

  Future<int> party(AppDatabase db, String name, {double opening = 0}) => PartyRepo(db)
      .save(PartiesCompanion.insert(name: name, openingBalance: Value(opening), openingDate: Value(today)));

  Future<int> doc(AppDatabase db, TxnType type,
          {int? partyId,
          String name = 'Asha',
          double taxable = 100,
          DateTime? date,
          DateTime? due,
          int number = 1,
          double paid = 0,
          double charges = 0,
          int? item}) =>
      TxnRepo(db).save(
        TxnsCompanion.insert(
          type: type.name,
          prefix: Value('${type.defaultPrefix}-'),
          number: Value(number),
          date: date ?? today,
          dueDate: Value(due),
          partyId: Value(partyId),
          partyName: Value(name),
          taxable: Value(taxable),
          cgst: Value(taxable * 0.09),
          sgst: Value(taxable * 0.09),
          additionalCharges: Value(charges),
          total: Value(taxable * 1.18 + charges),
          paid: Value(paid),
        ),
        [
          TxnLinesCompanion.insert(
            txnId: 0,
            itemId: Value(item),
            name: 'Line',
            rate: Value(taxable),
            taxRate: const Value(18),
            taxable: Value(taxable),
            cgst: Value(taxable * 0.09),
            sgst: Value(taxable * 0.09),
            total: Value(taxable * 1.18),
          ),
        ],
      );

  Future<void> close(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox());
    await db.close();
  }

  Future<ReportData> load(AppDatabase db) async {
    final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(c.dispose);
    c.listen(reportDataProvider, (_, _) {});
    late AsyncValue<ReportData> v;
    for (var i = 0; i < 100; i++) {
      v = c.read(reportDataProvider);
      if (v.value != null) return v.value!;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    throw StateError('$v');
  }

  test('the register export has signed notes, charges and a total that adds up', () async {
    final db = await books();
    await doc(db, TxnType.saleInvoice, taxable: 100, charges: 12, paid: 30);
    await doc(db, TxnType.saleReturn, taxable: 50);
    final d = await load(db);
    final docs = d.books.txns.where((t) => t.type.startsWith('sale')).toList();
    final rows = registerRows(d, docs, TxnSide.sale);
    final head = rows.first;
    String at(List<Object?> r, String col) => '${r[head.indexOf(col)]}';
    final note = rows.firstWhere((r) => at(r, 'Number') == 'CN-1');
    expect((at(note, 'Taxable'), at(note, 'CGST'), at(note, 'Total')), ('-50.00', '-4.50', '-59.00'));
    final total = rows.last;
    expect(total.length, head.length);
    // 100 - 50; 12; 118 + 12 - 59; 30.
    expect((at(total, 'Taxable'), at(total, 'Extra charges'), at(total, 'Total'), at(total, 'Received')),
        ('50.00', '12.00', '71.00', '30.00'));
    await db.close();
  });

  test('party balances keep a removed party that still owes', () async {
    final db = await books();
    final a = await party(db, 'Asha', opening: 500);
    await party(db, 'Bina', opening: -200);
    final c = await party(db, 'Chitra');
    await PartyRepo(db).save(PartiesCompanion(id: Value(a), isActive: const Value(false)));
    await PartyRepo(db).save(PartiesCompanion(id: Value(c), isActive: const Value(false)));
    final rows = partyBalanceRows(await load(db));
    expect([for (final r in rows.skip(1)) (r.first, r[4], r[5])], [
      ('Asha (removed)', '500.00', ''),
      ('Bina', '', '200.00'),
      ('Total', '500.00', '200.00'),
    ]);
    await db.close();
  });

  test('a heading on the first row of an export is printed as a heading', () async {
    final fonts = PdfFonts.fromBytes(
      ByteData.sublistView(File('assets/fonts/DejaVuSans.ttf').readAsBytesSync()),
      ByteData.sublistView(File('assets/fonts/DejaVuSans-Bold.ttf').readAsBytesSync()),
    );
    expect([for (final b in reportBlocks([['Sales'], ['Rate', 'Tax'], ['5%', '1'], [], ['A', 'B'], ['x', '1']])) (b.heading, b.rows.length, b.hasHeader)],
        [('Sales', 2, true), (null, 2, false)]);
    expect([for (final b in reportBlocks([['Date', 'Total'], ['1', '2']])) (b.heading, b.rows.length, b.hasHeader)],
        [(null, 2, true)]);
    final bytes = await buildReportPdf(
        business: const BusinessProfile(name: 'Asha Stores'), title: 'T', period: 'P', rows: [['Sales'], ['Rate', 'Tax'], ['5%', '1']], fonts: fonts);
    expect(bytes, isNotEmpty);
  });

  testWidgets('a month picked from the list sets the period', (tester) async {
    final db = await books();
    await doc(db, TxnType.saleInvoice, date: DateTime(now.year - 1, 3, 10), taxable: 1000);
    await pumpScreen(tester, db, const RegisterReport(side: TxnSide.sale), size: _phone);
    await tester.tap(find.text('This month'));
    await tester.pumpAndSettle();
    expect(find.text('Last quarter'), findsOneWidget);
    await tester.tap(find.text('Choose a month'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Year before'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.widgetWithText(TextButton, 'Mar')).height, greaterThanOrEqualTo(48));
    await tester.tap(find.text('Mar'));
    await tester.pumpAndSettle();
    expect(find.text('Mar ${now.year - 1}'), findsOneWidget);
    expect(find.textContaining('1,180.00'), findsWidgets);
    await close(tester, db);
  });

  testWidgets('turning on quarterly filing shows the quarter and its due date', (tester) async {
    final db = await books();
    final lastMonth = DateTime(now.year, now.month - 1, 5);
    await doc(db, TxnType.saleInvoice, date: lastMonth, taxable: 1000);
    await pumpScreen(tester, db, const Gstr3bScreen(), size: _phone);
    expect(find.text('Last month'), findsOneWidget);
    expect(find.byKey(const Key('credit-from-books')), findsOneWidget);
    await tester.tap(find.byKey(const Key('gst-quarterly')));
    await tester.pumpAndSettle();
    final start = returnStart(lastMonth, quarterly: true);
    final due = DateTime(start.year, start.month + 3, 22);
    expect(find.textContaining('GSTR-3B for ${returnPeriodText(start, quarterly: true)}'), findsOneWidget);
    expect(find.textContaining(dateFmt(due)), findsOneWidget);
    expect((await SettingsRepo(db).all())[quarterlyKey], '1');
    await close(tester, db);
  });

  testWidgets('a year of GSTR-3B shows totals without tax to pay or a due date', (tester) async {
    final db = await books();
    await doc(db, TxnType.saleInvoice, date: DateTime(now.year, now.month - 1, 5), taxable: 1000);
    await pumpScreen(tester, db, const Gstr3bScreen(), size: _phone);
    expect(find.text('GST to pay in cash'), findsOneWidget);
    await tester.tap(find.text('Last month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('This FY'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('not-one-return')), findsOneWidget);
    expect(find.text('GST to pay in cash'), findsNothing);
    expect(find.text('6.1 Payment of tax'), findsNothing);
    expect(find.text('3.1 Outward supplies'), findsOneWidget);
    await close(tester, db);
  });

  testWidgets('profit warns about items without a purchase price and lists them', (tester) async {
    final db = await books();
    final item = await ItemRepo(db).save(ItemsCompanion.insert(name: 'Pen', salePrice: const Value(100)));
    await doc(db, TxnType.saleInvoice, item: item);
    await pumpScreen(tester, db, const ProfitLossReport(), size: _phone);
    await tester.tap(find.text('1 item sold has no purchase price, so profit looks higher than it is.'));
    await tester.pumpAndSettle();
    expect(find.text('No purchase price'), findsOneWidget);
    expect(find.text('Pen'), findsOneWidget);
    await close(tester, db);
  });

  testWidgets('a shop without a GSTIN is not told that amounts exclude GST', (tester) async {
    final db = await books(registered: false);
    await doc(db, TxnType.saleInvoice);
    await pumpScreen(tester, db, const ProfitLossReport(), size: const Size(360, 3200));
    expect(find.textContaining('without GST'), findsNothing);
    expect(find.textContaining('before GST'), findsNothing);
    expect(find.textContaining('GST you paid included'), findsOneWidget);
    await close(tester, db);
  });

  testWidgets('the day book shows the amount of a credit sale and the cash at both ends', (tester) async {
    final db = await books();
    await doc(db, TxnType.saleInvoice, taxable: 1000);
    await pumpScreen(tester, db, const DayBookReport(), size: _phone);
    expect(find.textContaining('Total ₹1,180.00'), findsOneWidget);
    expect(find.text('At the start'), findsOneWidget);
    expect(find.text('At the end'), findsOneWidget);
    await close(tester, db);
  });

  testWidgets('expense entries are a count, not money', (tester) async {
    final db = await books();
    await doc(db, TxnType.expense);
    await doc(db, TxnType.expense, number: 2);
    await pumpScreen(tester, db, const CategoryReport(), size: _phone);
    expect(find.text('Entries'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    expect(find.text('₹2.00'), findsNothing);
    await close(tester, db);
  });

  testWidgets('due in 7 days opens only what falls due soon', (tester) async {
    final db = await books();
    final soon = await party(db, 'Soon'), later = await party(db, 'Later');
    await doc(db, TxnType.saleInvoice, partyId: soon, name: 'Soon', due: DateTime(today.year, today.month, today.day + 3));
    await doc(db, TxnType.saleInvoice, partyId: later, name: 'Later', number: 2, due: DateTime(today.year, today.month, today.day + 20));
    await pumpScreen(tester, db, const TxnListScreen(type: TxnType.saleInvoice, dueSoon: true), size: const Size(360, 900));
    expect(find.text('Soon'), findsOneWidget);
    expect(find.text('Later'), findsNothing);
    await close(tester, db);
  });

  testWidgets('stock on a date changes with the date', (tester) async {
    final db = await books();
    final item = await ItemRepo(db).save(ItemsCompanion.insert(name: 'Pen', purchasePrice: const Value(10)));
    await ItemRepo(db).adjustStock(item, 7, today, 'Stock count');
    await pumpScreen(tester, db, const StockOnDateReport(), size: _phone);
    // It opens on the last day of last month.
    expect(find.text('0 PCS'), findsOneWidget);
    await tester.tap(find.byKey(const Key('report-as-on')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('${today.day}').last);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('7 PCS'), findsOneWidget);
    expect(find.text('70.00'), findsWidgets);
    await close(tester, db);
  });

  testWidgets('every report opens at 360 px with large text', (tester) async {
    final db = await books();
    final p = await party(db, 'Mehta Distributors Private Limited', opening: 125000);
    final item = await ItemRepo(db).save(ItemsCompanion.insert(name: 'Steel bottle 1 L', purchasePrice: const Value(60)));
    for (final (i, t) in [TxnType.saleInvoice, TxnType.saleReturn, TxnType.purchaseBill, TxnType.expense].indexed) {
      await doc(db, t, partyId: p, taxable: 123456, item: i == 3 ? null : item, date: DateTime(now.year, now.month - i % 2, 1));
    }
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final screen in <Widget>[
      const ReportsScreen(),
      const ProfitLossReport(),
      const BillProfitReport(),
      const ItemProfitReport(),
      const StockSummaryReport(),
      const StockOnDateReport(),
      const AgeingReport(),
      const AgeingReport(side: TxnSide.purchase),
      const GstByRateReport(),
      const PurchaseGstReport(),
      const Gstr1Screen(),
      const Gstr3bScreen(),
      const CashFlowReport(),
      const PartyBalancesReport(),
    ]) {
      await pumpScreen(tester, db, screen, size: const Size(360, 800));
      expect(tester.takeException(), isNull, reason: '$screen');
      await tester.pumpWidget(const SizedBox());
    }
    await db.close();
  });
}
