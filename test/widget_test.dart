import 'package:apexbooks/app.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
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
    expect(find.text('New Sale'), findsOneWidget);

    for (final tab in ['Parties', 'Items', 'Reports', 'More']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
      await tester.pumpAndSettle();
    }
    expect(find.text('GSTR-1'), findsNothing); // Reports tab is no longer visible.

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Reports')));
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
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('Items')));
    await tester.pumpAndSettle();
    expect(find.text('Add Item'), findsOneWidget);
    await db.close();
  });
}
