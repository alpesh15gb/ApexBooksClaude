import 'dart:io';

import 'package:apexbooks/app/shell.dart';
import 'package:apexbooks/data/companies.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/features/cashbank/cash_bank_screen.dart';
import 'package:apexbooks/features/companies/company_switcher.dart';
import 'package:apexbooks/features/home/dashboard_screen.dart';
import 'package:apexbooks/features/items/item_detail_screen.dart';
import 'package:apexbooks/features/nav.dart';
import 'package:apexbooks/features/onboarding/business_form_screen.dart';
import 'package:apexbooks/features/onboarding/onboarding_screen.dart' show validatePhone;
import 'package:apexbooks/features/reports/gst_report_screens.dart';
import 'package:apexbooks/ui/ui.dart';
import 'package:apexbooks/widgets/common.dart';
import 'package:apexbooks/widgets/period.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_flow_test.dart' show memoryDb, pumpScreen, seed;

Future<void> close(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await db.close();
}

Future<void> ctrlK(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Future<Map<String, String>> settingsOf(AppDatabase db) async =>
    {for (final r in await db.select(db.appSettings).get()) r.key: r.value};

Finder field(String label) => find.widgetWithText(TextFormField, label);

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  test('phone numbers: 10 digits, with or without 0 or +91', () {
    for (final ok in ['', '9876543210', '+91 98765 43210', '09876543210', '2223456789']) {
      expect(validatePhone(ok), isNull, reason: ok);
    }
    for (final bad in ['123', '98765', '0000000000', '98765432101']) {
      expect(validatePhone(bad), isNotNull, reason: bad);
    }
  });

  testWidgets('Ctrl K works on an item with nothing focused, and finds the GST returns', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const AppShell(), size: const Size(1400, 1000));
    final item = (await db.select(db.items).get()).first;
    openItem(tester.element(find.byType(DashboardScreen)), item.id);
    await tester.pumpAndSettle();
    expect(find.byType(ItemDetailScreen), findsOneWidget);
    FocusManager.instance.rootScope.requestFocus();
    await tester.pumpAndSettle();
    await ctrlK(tester);
    // Exactly one palette: the shortcut is not handled twice.
    final box = find.widgetWithText(TextField, 'Search parties, items, invoices or type a command');
    expect(box, findsOneWidget);
    await ctrlK(tester);
    expect(box, findsOneWidget);
    await tester.enterText(box, 'gst');
    await tester.pumpAndSettle();
    expect(find.text('GSTR-1'), findsOneWidget);
    await tester.tap(find.text('GSTR-3B'));
    await tester.pumpAndSettle();
    expect(find.byType(Gstr3bScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, db);
  });

  testWidgets('GST returns open on this month when last month has no documents', (tester) async {
    final db = memoryDb();
    final ids = await seed(db);
    final now = DateTime.now();
    final lastMonth = DateTime(now.year, now.month - 1, 15);
    await db.update(db.txns).write(TxnsCompanion(date: Value(now)));
    await pumpScreen(tester, db, const Gstr1Screen(), size: const Size(1200, 1000));
    expect(find.textContaining(Period.of(PeriodPreset.thisMonth).rangeText), findsWidgets);
    await tester.pumpWidget(const SizedBox());

    await (db.update(db.txns)..where((t) => t.id.equals(ids.inv1))).write(TxnsCompanion(date: Value(lastMonth)));
    await pumpScreen(tester, db, const Gstr1Screen(), size: const Size(1200, 1000));
    expect(find.textContaining(Period.of(PeriodPreset.lastMonth).rangeText), findsWidgets);
    await close(tester, db);
  });

  testWidgets('an item page has no progress bar role', (tester) async {
    final handle = tester.ensureSemantics();
    final db = memoryDb();
    await seed(db);
    final item = (await db.select(db.items).get()).first;
    await db.customStatement('UPDATE items SET low_stock_alert = 5 WHERE id = ${item.id}');
    await pumpScreen(tester, db, ItemDetailScreen(itemId: item.id), size: const Size(1200, 1000));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    final roles = <SemanticsRole>{};
    bool visit(SemanticsNode n) {
      roles.add(n.role);
      n.visitChildren(visit);
      return true;
    }

    visit(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
    expect(roles, isNot(contains(SemanticsRole.progressBar)));
    handle.dispose();
    await close(tester, db);
  });

  testWidgets('a new bank account goes onto invoices, and the profile can pick it', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const CashBankScreen(), size: const Size(1200, 1400));
    expect(find.text('Add bank account'), findsOneWidget);
    await tester.tap(find.text('Add bank account'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Display name *'), 'HDFC Current');
    await tester.enterText(field('Bank name'), 'HDFC Bank');
    await tester.enterText(field('Account number'), '5010 0012 3456');
    await tester.enterText(field('IFSC'), 'hdfc0001234');
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('account-on-invoices'))).value, isTrue);
    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    var s = await settingsOf(db);
    expect(s['business.accountNo'], '501000123456');
    expect(s['business.ifsc'], 'HDFC0001234');
    expect(s['business.bankName'], 'HDFC Bank');

    // A second account leaves the first one on invoices.
    await tester.tap(find.text('Add bank account'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Display name *'), 'SBI');
    await tester.enterText(field('Account number'), '999');
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('account-on-invoices'))).value, isFalse);
    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    s = await settingsOf(db);
    expect(s['business.accountNo'], '501000123456');
    expect(s['business.showBankDetails'], '1');

    await pumpScreen(tester, db, const BusinessFormScreen(), size: const Size(1200, 1400));
    await tester.tap(find.byKey(const Key('use-bank-account')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SBI'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(field('Account number')).controller!.text, '999');
    await close(tester, db);
  });

  testWidgets('the company list is searchable once it is long', (tester) async {
    final store = MemoryCompanyStore()
      ..companies = [
        for (var i = 1; i <= 5; i++)
          Company(id: 'c$i', dbName: 'd$i', name: 'Company $i', createdAt: DateTime(2026)),
      ]
      ..current = 'c1';
    late CompanyManager manager;
    await tester.runAsync(() async {
      manager = await CompanyManager.load(store, (_) => AppDatabase(NativeDatabase.memory()));
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CompanySwitcherSheet(manager: manager))));
    await tester.enterText(find.byKey(const Key('company-search')), 'company 4');
    await tester.pump();
    expect(find.byKey(const ValueKey('company-c4')), findsOneWidget);
    expect(find.byKey(const ValueKey('company-c1')), findsNothing);
    await tester.enterText(find.byKey(const Key('company-search')), 'zzz');
    await tester.pump();
    expect(find.text('No company matches that.'), findsOneWidget);
    expect(find.byKey(const ValueKey('add-company')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => manager.db.close());
  });

  testWidgets('initials are readable in dark mode', (tester) async {
    for (final name in ['AM', 'Anil K', 'Shree Traders', 'Kaveri', 'CloudHost India', 'Ravi', 'Zed', 'Q']) {
      await tester.pumpWidget(MaterialApp(theme: AppTheme.dark(), home: InitialsAvatar(name)));
      final box = tester.widget<Container>(find.byType(Container).first);
      final tint = ((box.decoration! as BoxDecoration).gradient! as LinearGradient).colors.first;
      final text = tester.widget<Text>(find.byType(Text)).style!.color!;
      expect(contrast(text, Color.alphaBlend(tint, AppColors.canvasDark)), greaterThan(4.5), reason: name);
    }
  });

  test('the web page has a loading screen, robots.txt and a sitemap', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('id="loading"'));
    expect(html, contains('flutter-first-frame'));
    expect(File('web/robots.txt').readAsStringSync(), startsWith('User-agent: *'));
    expect(File('web/sitemap.xml').readAsStringSync(), contains('<loc>https://apexbooks.in/</loc>'));
  });
}
