import 'dart:io';

import 'package:apexbooks/app/company_host.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/companies.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/sync/sync_service.dart';
import 'package:apexbooks/features/account/sync_banner.dart';
import 'package:apexbooks/features/companies/company_switcher.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

  Future<void> localBooks(WidgetTester tester, FakeServer server) => tester.runAsync(() async {
    await server.signUp(email: 'alpesh@example.com', password: 'password123', name: 'Alpesh');
    final db = fileOpener(dir)(Company(id: 'c1', dbName: defaultCompanyDb, createdAt: DateTime(2026)));
    await SettingsRepo(db).saveBusiness(const BusinessProfile(name: 'Local Books', stateCode: '27'));
    await db.close();
  });

  Future<void> signInOnScreen(WidgetTester tester, {String password = 'password123'}) async {
    await tester.enterText(find.byKey(const Key('signin-email')), 'alpesh@example.com');
    await tester.enterText(find.byKey(const Key('signin-password')), password);
    await tester.tap(find.byKey(const Key('signin-submit')));
    await tester.pumpAndSettle();
  }

  testWidgets('the upload offer is about the open company only, and the list marks where books are', (tester) async {
    FadeSlideIn.enabled = false;
    final server = FakeServer();
    final store = MemoryCompanyStore()
      ..companies = [
        Company(id: 'c1', dbName: 'one', name: 'Ace', createdAt: DateTime(2026)),
        Company(id: 'c2', dbName: 'two', name: 'Ace', createdAt: DateTime(2026)),
      ]
      ..current = 'c1';
    late CompanyManager manager;
    late SyncService sync;
    await tester.runAsync(() async {
      await server.signUp(email: 'alpesh@example.com', password: 'password123');
      manager = await CompanyManager.load(store, (_) => AppDatabase(NativeDatabase.memory()));
      await SettingsRepo(manager.db).saveBusiness(const BusinessProfile(name: 'Ace', stateCode: '27'));
      sync = SyncService(manager: manager, store: store, api: server, openDb: (_) => AppDatabase(NativeDatabase.memory()));
      await sync.init();
      await sync.signIn(email: 'alpesh@example.com', password: 'password123');
    });
    Future<void> show(Widget child) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [syncServiceProvider.overrideWithValue(sync)],
        child: MaterialApp(home: Scaffold(body: child)),
      ));
      await tester.pump();
    }

    Widget banner() => SyncBanner(navigatorKey: GlobalKey<NavigatorState>(), child: const SizedBox());
    final offer = find.byKey(const Key('sync-upload-offer'));
    await show(banner());
    expect(offer, findsOneWidget);
    await show(CompanySwitcherSheet(manager: manager, sync: sync));
    expect(find.text('This device only'), findsNWidgets(2));

    // The open company goes to the account; the other one no longer nags.
    await tester.runAsync(() => sync.upload([manager.current]));
    await show(CompanySwitcherSheet(manager: manager, sync: sync));
    expect(find.text('Synced'), findsOneWidget);
    expect(find.text('This device only'), findsOneWidget);
    expect(sync.uploadOffer.map((c) => c.id), ['c2']);
    await show(banner());
    expect(offer, findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      sync.dispose();
      await manager.db.close();
    });
  });

  testWidgets('phone: the account button signs in, changes the password and signs out', (tester) async {
    FadeSlideIn.enabled = false;
    final server = FakeServer();
    await localBooks(tester, server);
    await tester.pumpWidget(CompanyHost(store: MemoryCompanyStore(), openDb: fileOpener(dir), api: server));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bottom-bar')), findsOneWidget);

    // Not signed in: the button on the home screen says so and offers sign-in.
    await tester.tap(find.byKey(const Key('header-account')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-signed-out')), findsOneWidget);
    expect(find.text("You're not signed in"), findsOneWidget);
    await tester.tap(find.byKey(const Key('account-sign-in')));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to ApexBooks'), findsOneWidget);
    await signInOnScreen(tester);
    await tester.tap(find.text('Add to my account'));
    await tester.pumpAndSettle();

    // Signed in: the same button shows the account, sync state and actions.
    await tester.tap(find.byKey(const Key('header-account')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-signed-in')), findsOneWidget);
    expect(find.text('alpesh@example.com'), findsOneWidget);
    expect(find.byKey(const Key('account-sign-out')), findsOneWidget);

    // Change password: a wrong current password is explained, then it works.
    await tester.tap(find.byKey(const Key('account-change-password')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('password-current')), 'not-it-at-all');
    await tester.enterText(find.byKey(const Key('password-new')), 'new-password-1');
    await tester.enterText(find.byKey(const Key('password-again')), 'new-password-1');
    await tester.tap(find.byKey(const Key('password-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('password-error')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('password-current')), 'password123');
    await tester.tap(find.byKey(const Key('password-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('password-submit')), findsNothing);
    expect(server.users['alpesh@example.com']!.password, 'new-password-1');

    // Sign out, after a confirmation; the books stay on this device.
    await tester.tap(find.byKey(const Key('account-sign-out')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-signed-in')), findsNothing);
    expect(find.text('Local Books'), findsWidgets);
    expect(server.tokens, isEmpty);

    await tester.tap(find.byKey(const Key('header-account')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-signed-out')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('desktop: the sidebar shows the account and signs out other devices', (tester) async {
    FadeSlideIn.enabled = false;
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = FakeServer();
    await localBooks(tester, server);
    // Another browser is already signed in to the same account.
    await tester.runAsync(() => server.signIn(email: 'alpesh@example.com', password: 'password123'));
    await tester.pumpWidget(CompanyHost(store: MemoryCompanyStore(), openDb: fileOpener(dir), api: server));
    await tester.pumpAndSettle();

    final sidebarAccount = find.byKey(const Key('sidebar-account'));
    expect(find.descendant(of: sidebarAccount, matching: find.text('Sign in')), findsOneWidget);
    await tester.tap(sidebarAccount);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('account-sign-in')));
    await tester.pumpAndSettle();
    await signInOnScreen(tester);
    await tester.tap(find.text('Add to my account'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: sidebarAccount, matching: find.text('Alpesh')), findsOneWidget);
    expect(find.descendant(of: sidebarAccount, matching: find.text('Synced')), findsOneWidget);

    await tester.tap(sidebarAccount);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('account-sign-out-others')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign them out'));
    await tester.pumpAndSettle();
    expect(server.tokens.length, 1);
    // Two others: the sign-in made when the account was created, and the other browser.
    expect(find.text('Signed out on 2 other devices.'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
