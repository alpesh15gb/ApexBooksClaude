import 'package:apexbooks/app.dart';
import 'package:apexbooks/core/theme.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/features/onboarding/onboarding_screen.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/features/transactions/txn_form_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

AppDatabase memoryDb() =>
    AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));

Future<void> pumpApp(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: const ApexBooksApp(),
  ));
  await tester.pumpAndSettle();
}

Future<Map<String, String>> settingsOf(AppDatabase db) async =>
    {for (final r in await db.select(db.appSettings).get()) r.key: r.value};

Finder field(String label) => find.widgetWithText(TextFormField, label);

Future<void> tapText(WidgetTester tester, String text) async {
  final f = find.text(text, skipOffstage: false).last;
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  testWidgets('phone onboarding: basics, payments, finish to dashboard', (tester) async {
    tester.view.physicalSize = const Size(480, 1000); // test font glyphs are 1em wide, so give long labels room
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    await pumpApp(tester, db);

    // Continue without a name or state shows inline errors and stays put.
    await tapText(tester, 'Continue');
    expect(find.text('Enter your business name'), findsOneWidget);
    expect(find.text('Select your state'), findsOneWidget);

    await tester.enterText(field('Business name *'), 'Shree Traders');
    await tester.enterText(field('GSTIN'), '27AAPFU0939F1ZV');
    await tester.pumpAndSettle();
    expect(find.text('Valid GSTIN for Maharashtra'), findsOneWidget);
    await tapText(tester, 'Retail');
    await tapText(tester, 'Continue');

    expect(find.text('Get paid faster'), findsOneWidget);
    expect(find.text('2 of 3'), findsOneWidget);
    await tester.enterText(field('UPI ID'), 'shree');
    await tapText(tester, 'Continue');
    expect(find.text('Enter a UPI ID like yourname@bank'), findsOneWidget);
    await tester.enterText(field('UPI ID'), 'shree@okhdfc');
    await tapText(tester, 'INV/${_fy()}/');
    expect(find.text('INV/${_fy()}/1'), findsOneWidget);
    await tapText(tester, 'Continue');

    expect(find.text('You\'re all set, Shree Traders!'), findsOneWidget);
    expect(await settingsOf(db), isEmpty, reason: 'nothing is saved before the last step');
    tester.view.physicalSize = const Size(800, 1000); // the dashboard is another area's screen
    await tester.pumpAndSettle();
    await tapText(tester, 'Go to dashboard');

    expect(find.byKey(const Key('bottom-bar')), findsOneWidget);
    final s = await settingsOf(db);
    expect(s['business.name'], 'Shree Traders');
    expect(s['business.stateCode'], '27');
    expect(s['business.gstin'], '27AAPFU0939F1ZV');
    expect(s['business.pan'], 'AAPFU0939F');
    expect(s['business.businessType'], 'Retail');
    expect(s['business.upiId'], 'shree@okhdfc');
    expect(s['prefix.saleInvoice'], 'INV/${_fy()}/');
    await db.close();
  });

  testWidgets('desktop onboarding is split and leads into the first invoice', (tester) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    // Pumped on its own: the app's first-run gate is shared (lead) code.
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(theme: AppTheme.light(), home: const OnboardingScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('GST billing that feels effortless.'), findsOneWidget);
    expect(find.text('Set up your business'), findsOneWidget);
    expect(find.text('Step 1 of 3'), findsOneWidget);

    await tester.enterText(field('Business name *'), 'Asha Stores');
    await tester.tap(find.text('State *'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Karnataka');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Karnataka').last);
    await tester.pumpAndSettle();
    await tapText(tester, 'Continue');
    await tapText(tester, 'Skip for now');
    // The invoice form is another area's screen; give its long labels room under the test font.
    tester.view.physicalSize = const Size(800, 1000);
    await tester.pumpAndSettle();
    await tapText(tester, 'Create your first invoice');

    expect(find.byType(TxnFormScreen), findsOneWidget);
    final s = await settingsOf(db);
    expect(s['business.stateCode'], '29');
    expect(s['prefix.saleInvoice'], 'INV-');
    await db.close();
  });

  testWidgets('settings: template, theme and profile editor', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    await db.batch((b) => b.insertAll(db.appSettings, [
          AppSettingsCompanion.insert(key: 'business.name', value: 'Shree Traders'),
          AppSettingsCompanion.insert(key: 'business.stateCode', value: '27'),
        ]));
    await pumpApp(tester, db);
    await tester.tap(find.descendant(of: find.byKey(const Key('sidebar')), matching: find.text('Settings')));
    await tester.pumpAndSettle();

    expect(find.text('Profile 2 of 7 complete'), findsOneWidget);
    expect(find.text('No backup yet'), findsOneWidget);
    expect(find.textContaining('Please find your invoice INV42'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('GST detailed invoice format'));
    await tester.pumpAndSettle();
    expect((await settingsOf(db))['invoice.template'], 'gstDetailed');
    await tester.tap(find.bySemanticsLabel('Modern invoice format'));
    await tester.pumpAndSettle();
    expect((await settingsOf(db))['invoice.template'], 'modern');
    for (final t in ['Classic', 'Minimal', 'Thermal 80 mm', 'Thermal 58 mm']) {
      expect(find.bySemanticsLabel('$t invoice format'), findsOneWidget);
    }
    expect(find.text('Add your business logo for printed documents'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Dark theme'));
    await tester.pumpAndSettle();
    expect((await settingsOf(db))['app.theme'], 'dark');

    await tapText(tester, 'Attach the PDF');
    expect((await settingsOf(db))['share.attachPdf'], '0');

    final page = find.ancestor(of: find.text('Attach the PDF'), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Edit'), -300, scrollable: page);
    await tapText(tester, 'Edit');
    expect(find.text('Business profile'), findsWidgets);
    await tester.enterText(field('UPI ID'), 'shree@okhdfc');
    await tapText(tester, 'Save changes');
    expect((await settingsOf(db))['business.upiId'], 'shree@okhdfc');

    // The preview shows a sample invoice and can change the default format.
    await tester.scrollUntilVisible(find.byKey(const Key('preview-formats')), -300, scrollable: page);
    await tester.ensureVisible(find.byKey(const Key('preview-formats')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('preview-formats')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Document formats'), findsOneWidget);
    expect(find.text('Modern (default)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('format-minimal')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('format-make-default')));
    await tester.pump(const Duration(milliseconds: 300));
    expect((await settingsOf(db))['invoice.template'], 'minimal');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Minimal (default)'), findsOneWidget);
    await db.close();
  });
}

String _fy() {
  final d = DateTime.now();
  final y = d.month >= 4 ? d.year : d.year - 1;
  return '${y % 100}-${(y + 1) % 100}';
}
