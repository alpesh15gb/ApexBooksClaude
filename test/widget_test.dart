import 'package:apexbooks/app.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:flutter/services.dart';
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

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false; // no looping shimmer or entrance animations in tests

  testWidgets('first launch asks for business details', (tester) async {
    final db = memoryDb();
    await pumpApp(tester, db);
    expect(find.text('Set up your business'), findsOneWidget);
    expect(find.text('Business name *'), findsOneWidget);
    await db.close();
  });

  testWidgets('home tabs open once the business is set up', (tester) async {
    final db = memoryDb();
    await db.batch((b) => b.insertAll(db.appSettings, [
          AppSettingsCompanion.insert(key: 'business.name', value: 'Shree Traders'),
          AppSettingsCompanion.insert(key: 'business.stateCode', value: '27'),
          AppSettingsCompanion.insert(key: 'business.gstin', value: '27AAPFU0939F1ZV'),
        ]));
    await pumpApp(tester, db);
    final bar = find.byKey(const Key('bottom-bar'));
    expect(bar, findsOneWidget);

    for (final tab in ['Sales', 'Parties', 'More', 'Home']) {
      await tester.tap(find.descendant(of: bar, matching: find.text(tab)));
      await tester.pumpAndSettle();
    }

    // The centre button opens the Create menu.
    await tester.tap(find.bySemanticsLabel('Create'));
    await tester.pumpAndSettle();
    expect(find.text('New sale invoice'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Ctrl K opens search.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Search parties, items, invoices or type a command'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // Reports open from More.
    await tester.tap(find.descendant(of: bar, matching: find.text('More')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reports').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Profit & Loss'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Profit & Loss'));
    await tester.pumpAndSettle();
    expect(find.text('Net sales'), findsWidgets);
    await db.close();
  });

  testWidgets('wide windows use a side menu', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    await db.batch((b) => b.insertAll(db.appSettings, [
          AppSettingsCompanion.insert(key: 'business.name', value: 'Shree Traders'),
          AppSettingsCompanion.insert(key: 'business.stateCode', value: '27'),
        ]));
    await pumpApp(tester, db);
    final sidebar = find.byKey(const Key('sidebar'));
    expect(sidebar, findsOneWidget);
    expect(find.byKey(const Key('bottom-bar')), findsNothing);
    await tester.tap(find.descendant(of: sidebar, matching: find.text('Items')));
    await tester.pumpAndSettle();
    expect(find.text('Add Item'), findsOneWidget);
    await db.close();
  });
}
