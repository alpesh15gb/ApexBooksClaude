// Home, More, reports and settings on a 360 x 800 phone: the smallest
// common Android screen. Desktop layouts are covered by the other tests.
import 'package:apexbooks/app.dart';
import 'package:apexbooks/core/theme.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/features/reports/report_kit.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

AppDatabase memoryDb() =>
    AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));

Future<void> seed(AppDatabase db) async {
  await db.batch((b) => b.insertAll(db.appSettings, [
        AppSettingsCompanion.insert(key: 'business.name', value: 'Shree Traders'),
        AppSettingsCompanion.insert(key: 'business.stateCode', value: '27'),
        AppSettingsCompanion.insert(key: 'business.gstin', value: '27AAPFU0939F1ZV'),
      ]));
  await PartyRepo(db).save(PartiesCompanion.insert(name: 'Kaveri Stores', phone: const Value('9876543210')));
}

void setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> pumpApp(WidgetTester tester, AppDatabase db) async {
  setSize(tester, const Size(360, 800));
  await tester.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: const ApexBooksApp(),
  ));
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  final f = find.text(text).first;
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, Key key) async {
  final f = find.byKey(key);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> openMore(WidgetTester tester) async {
  await tester.tap(find.descendant(of: find.byKey(const Key('bottom-bar')), matching: find.text('More')));
  await tester.pumpAndSettle();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  testWidgets('phone home: sales card, money strip, quick create and activity', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpApp(tester, db);

    expect(find.byKey(const Key('phone-home')), findsOneWidget);
    expect(find.text('Shree Traders'), findsWidgets);
    expect(find.byKey(const Key('home-sales-card')), findsOneWidget);
    expect(find.text('Sales this month'), findsOneWidget);
    for (final t in ['To collect', 'To pay', 'Cash & bank']) {
      expect(find.text(t), findsWidgets);
    }
    expect(find.text('New sale'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('More tab lists Purchases and Items first, then reports and settings', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpApp(tester, db);
    await openMore(tester);

    expect(find.text('Buy and stock'), findsOneWidget);
    final purchases = tester.getTopLeft(find.text('Purchases').first).dy;
    final items = tester.getTopLeft(find.text('Items').first).dy;
    final reports = tester.getTopLeft(find.text('Reports').first).dy;
    expect(purchases, lessThan(items));
    expect(items, lessThan(reports));
    expect(find.text('Settings'), findsWidgets);
    expect(find.byKey(const Key('more-backup')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reports on a phone: one row per report, period sheet and share menu', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpApp(tester, db);
    await openMore(tester);
    await tapText(tester, 'Reports');

    // Rows, not cards with pin buttons; pinning moved to a long press.
    expect(find.byKey(const ValueKey('report-pl')), findsOneWidget);
    expect(find.byTooltip('Pin to top'), findsNothing);
    await tester.longPress(find.byKey(const ValueKey('report-pl')));
    await tester.pumpAndSettle();
    expect(find.text('Pin to top'), findsOneWidget);
    await tester.tap(find.text('Pin to top'));
    await tester.pumpAndSettle();
    expect(find.text('Pinned'), findsOneWidget);

    await tapKey(tester, const ValueKey('report-pl'));
    expect(find.text('Profit & Loss'), findsWidgets);
    // Period is one row; no chip strip on phones.
    expect(find.byKey(const Key('report-period')), findsOneWidget);
    expect(find.byType(PeriodChips), findsNothing);
    await tapKey(tester, const Key('report-period'));
    expect(find.text('Period'), findsWidgets);
    await tester.tap(find.text('Last month').last);
    await tester.pumpAndSettle();
    expect(
        find.descendant(of: find.byKey(const Key('report-period')), matching: find.text('Last month')), findsOneWidget);

    // Share sits in the app bar and offers PDF and CSV.
    await tapKey(tester, const Key('report-share'));
    expect(find.text('Share PDF'), findsOneWidget);
    expect(find.text('Share CSV'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings on a phone: compact profile row and print formats in a sheet', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpApp(tester, db);
    await openMore(tester);
    await tapText(tester, 'Settings');

    expect(find.byKey(const Key('settings-profile')), findsOneWidget);
    expect(find.textContaining('of 7 complete'), findsOneWidget);
    expect(find.byKey(const Key('preview-formats')), findsOneWidget);
    await tapKey(tester, const Key('print-format'));
    expect(find.text('Print format'), findsWidgets);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byKey(const Key('settings-sign-in')), findsNothing, reason: 'no sync service in this test');
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide report tables scroll sideways inside their card on phones only', (tester) async {
    const table = ReportTable(
      columns: [
        ReportCol('Party', flex: 3),
        ReportCol('Invoices', numeric: true),
        ReportCol('Sales', numeric: true),
        ReportCol('Received', numeric: true),
        ReportCol('Balance', numeric: true),
      ],
      rows: [
        ['Kaveri Stores', '3', '12,000.00', '9,000.00', '3,000.00'],
      ],
    );
    Future<void> pumpAt(Size size) async {
      setSize(tester, size);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: table)),
      ));
      await tester.pumpAndSettle();
    }

    await pumpAt(const Size(360, 800));
    expect(find.byKey(const Key('report-table-scroll')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await pumpAt(const Size(1366, 768));
    expect(find.byKey(const Key('report-table-scroll')), findsNothing);
  });
}
