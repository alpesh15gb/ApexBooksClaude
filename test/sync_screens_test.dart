import 'dart:io';

import 'package:apexbooks/app/company_host.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/companies.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sync_test.dart' show FakeServer;

CompanyDbOpener fileOpener(Directory dir) =>
    (c) => AppDatabase(
      DatabaseConnection(NativeDatabase(File('${dir.path}/${c.dbName}.sqlite')), closeStreamsSynchronously: true),
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('apexbooks_sync_screens'));
  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets('a new browser signs in from the setup screen and opens the books', (tester) async {
    FadeSlideIn.enabled = false;
    final server = FakeServer();
    await tester.runAsync(() async {
      final s = await server.signUp(email: 'alpesh@example.com', password: 'password123');
      final c = await server.createCompany(s.token, name: 'Shree Traders', gstin: '');
      final other = AppDatabase(NativeDatabase.memory());
      await SettingsRepo(other).saveBusiness(const BusinessProfile(name: 'Shree Traders', stateCode: '27'));
      await other.into(other.parties).insert(PartiesCompanion.insert(name: 'Ravi Kumar'));
      await server.putBooks(c.id, other);
      await other.close();
    });

    await tester.pumpWidget(CompanyHost(store: MemoryCompanyStore(), openDb: fileOpener(dir), api: server));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('setup-sign-in')), findsOneWidget);

    await tester.tap(find.byKey(const Key('setup-sign-in')));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to ApexBooks'), findsOneWidget);

    // A wrong password is explained on the screen.
    await tester.enterText(find.byKey(const Key('signin-email')), 'alpesh@example.com');
    await tester.enterText(find.byKey(const Key('signin-password')), 'wrong-password');
    await tester.tap(find.byKey(const Key('signin-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signin-error')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('signin-password')), 'password123');
    await tester.tap(find.byKey(const Key('signin-submit')));
    await tester.pumpAndSettle();

    // The account's books open in place of setup.
    expect(find.byKey(const Key('bottom-bar')), findsOneWidget);
    expect(find.text('Shree Traders'), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('books already on this device are offered for upload', (tester) async {
    FadeSlideIn.enabled = false;
    final server = FakeServer();
    await tester.runAsync(() async {
      await server.signUp(email: 'alpesh@example.com', password: 'password123');
      final db = fileOpener(dir)(Company(id: 'c1', dbName: defaultCompanyDb, createdAt: DateTime(2026)));
      await SettingsRepo(db).saveBusiness(const BusinessProfile(name: 'Local Books', stateCode: '27'));
      await db.close();
    });
    await tester.pumpWidget(CompanyHost(store: MemoryCompanyStore(), openDb: fileOpener(dir), api: server));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bottom-bar')), findsOneWidget);

    // Sign in from Settings (in More on a phone).
    await tester.tap(find.descendant(of: find.byKey(const Key('bottom-bar')), matching: find.text('More')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('settings-sign-in')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-sign-in')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('signin-email')), 'alpesh@example.com');
    await tester.enterText(find.byKey(const Key('signin-password')), 'password123');
    await tester.tap(find.byKey(const Key('signin-submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sync-upload-offer')), findsOneWidget);
    await tester.tap(find.text('Add to my account'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sync-upload-offer')), findsNothing);
    expect(server.companiesById.values.single.info.name, 'Local Books');
    expect(server.companiesById.values.single.info.version, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
