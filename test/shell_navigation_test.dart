// Moving around without losing work: Back on a wide window, switching company
// with a form open, the setup steps, and choosing between two copies.
import 'dart:io';

import 'package:apexbooks/app/company_host.dart';
import 'package:apexbooks/app/sections.dart';
import 'package:apexbooks/app/shell.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/companies.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/sync/sync_service.dart';
import 'package:apexbooks/features/account/sign_in_screen.dart';
import 'package:apexbooks/features/account/sync_banner.dart';
import 'package:apexbooks/features/companies/company_switcher.dart';
import 'package:apexbooks/features/nav.dart';
import 'package:apexbooks/features/onboarding/onboarding_screen.dart';
import 'package:apexbooks/features/parties/party_form_screen.dart';
import 'package:apexbooks/features/settings/older_copies_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_flow_test.dart' show memoryDb, pumpScreen, seed;
import 'sync_screens_test.dart' show fileOpener;
import 'sync_test.dart' show FakeServer, restoreFromPayload;

const desk = Size(1280, 900);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  Future<void> typeName(WidgetTester tester, String name) async {
    await tester.enterText(find.descendant(of: find.byType(PartyFormScreen), matching: find.byType(TextField)).first, name);
    await tester.pumpAndSettle();
  }

  testWidgets('Back on a wide window closes the open form, not the app', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const AppShell(), size: desk);
    final scope = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
    BuildContext home() => scope.read(sectionNavigatorsProvider)[AppSection.home]!.currentContext!;

    push(home(), const PartyFormScreen());
    await tester.pumpAndSettle();
    await typeName(tester, 'Half typed');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Half typed'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(PartyFormScreen), findsNothing);
    expect(find.byKey(const Key('sidebar')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  group('two companies', () {
    late Directory dir;
    late MemoryCompanyStore store;
    setUp(() => dir = Directory.systemTemp.createTempSync('apexbooks_nav'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<void> start(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      store = MemoryCompanyStore()
        ..companies = [
          Company(id: 'c1', dbName: 'one', name: 'Ace', createdAt: DateTime(2026)),
          Company(id: 'c2', dbName: 'two', name: 'Bell', createdAt: DateTime(2026)),
        ]
        ..current = 'c1';
      await tester.runAsync(() async {
        for (final c in store.companies) {
          final db = fileOpener(dir)(c);
          await SettingsRepo(db).saveBusiness(BusinessProfile(name: c.name, stateCode: '27'));
          await db.close();
        }
      });
      await tester.pumpWidget(CompanyHost(store: store, openDb: fileOpener(dir), api: FakeServer()));
      await tester.pumpAndSettle();
    }

    for (final (label, size) in [('desktop', desk), ('phone', const Size(400, 850))]) {
      testWidgets('$label: switching company asks about an open form first', (tester) async {
        await start(tester, size);
        final context = tester.element(find.byType(AppShell));
        final scope = ProviderScope.containerOf(context);
        final host = scope.read(sectionNavigatorsProvider)[AppSection.home]!.currentContext ?? context;
        push(host, const PartyFormScreen());
        await tester.pumpAndSettle();
        await typeName(tester, 'Half typed');

        final manager = scope.read(companyManagerProvider)!;
        openCompany(context, manager, 'c2');
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsOneWidget);
        await tester.tap(find.text('Keep editing'));
        await tester.pumpAndSettle();
        expect(store.current, 'c1');
        expect(find.text('Half typed'), findsOneWidget);

        openCompany(context, manager, 'c2');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(store.current, 'c2');
        expect(find.text('Bell'), findsWidgets);
        expect(find.byType(PartyFormScreen), findsNothing);
        await unmount(tester);
      });
    }

    testWidgets('the sidebar row and the avatar in the rail open the companies', (tester) async {
      await start(tester, desk);
      final row = find.byKey(const Key('sidebar-company'));
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
      expect(find.descendant(of: row, matching: find.text('Ace')), findsOneWidget);
      await tester.tap(find.byKey(const Key('sidebar-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('company-c2')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('company-c2')));
      await tester.pumpAndSettle();
      expect(store.current, 'c2');
      await unmount(tester);
    });
  });

  testWidgets('sidebar rows are 48 px high where they are tapped with a finger', (tester) async {
    final db = memoryDb();
    await seed(db);
    await pumpScreen(tester, db, const AppShell(), size: desk);
    final row = find.ancestor(of: find.text('Purchases'), matching: find.byType(InkWell)).first;
    expect(tester.getSize(row).height, defaultTargetPlatform == TargetPlatform.android ? 48 : lessThan(48));
    expect(find.text(defaultTargetPlatform == TargetPlatform.macOS ? '⌘ K' : 'Ctrl K'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.windows, TargetPlatform.macOS}));

  testWidgets('Back in the setup goes back one step', (tester) async {
    final db = memoryDb();
    await pumpScreen(tester, db, const SizedBox(), size: const Size(400, 850));
    push(tester.element(find.byType(SizedBox).first), const OnboardingScreen());
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(tester.element(find.byType(OnboardingScreen)));
    scope.read(onboardingDraftProvider).step = 2;
    tester.element(find.byType(OnboardingScreen)).markNeedsBuild();
    await tester.pumpAndSettle();
    for (final step in [1, 0]) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(scope.read(onboardingDraftProvider).step, step);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('two devices: the banner compares, asks and keeps the replaced copy', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = FakeServer();
    final store = MemoryCompanyStore();
    late CompanyManager manager;
    late SyncService sync;
    AppDatabase memory(Company _) =>
        AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    Future<List<String>> parties() async => [for (final p in await manager.db.select(manager.db.parties).get()) p.name];
    await tester.runAsync(() async {
      manager = await CompanyManager.load(store, memory);
      await SettingsRepo(manager.db).saveBusiness(const BusinessProfile(name: 'Ace', stateCode: '27'));
      sync = SyncService(
          manager: manager, store: store, api: server, openDb: memory, pollEvery: const Duration(days: 1));
      await sync.init();
      await sync.signUp(email: 'a@example.com', password: 'password123');
      await sync.upload([manager.current]);
      final id = sync.linkFor(manager.current.id)!.remoteId!;
      final other = memory(manager.current);
      await restoreFromPayload(other, server.companiesById[id]!.data!);
      await other.into(other.parties).insert(PartiesCompanion.insert(name: 'From the phone'));
      await other.into(other.parties).insert(PartiesCompanion.insert(name: 'Another one'));
      await server.putBooks(id, other);
      await other.close();
      await manager.db.into(manager.db.parties).insert(PartiesCompanion.insert(name: 'From the laptop'));
      await sync.syncNow();
    });
    expect(sync.state, SyncState.conflict);

    // The screens wait for the database, which needs real time.
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        syncServiceProvider.overrideWithValue(sync),
        companyManagerProvider.overrideWithValue(manager),
        databaseProvider.overrideWithValue(manager.db),
      ],
      child: MaterialApp(
        navigatorKey: nav,
        builder: (_, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: 1.3, child: SyncBanner(navigatorKey: nav, child: child!)),
        home: const Scaffold(body: OlderCopiesScreen()),
      ),
    ));
    await settle();
    await tester.tap(find.byKey(const Key('sync-compare')));
    await settle();
    expect(find.text('New or changed only here: 1 party.'), findsOneWidget);
    expect(find.text('New or changed only here: 2 parties.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final other = find.byKey(const Key('conflict-use-other'));
    await tester.ensureVisible(other);
    await settle();
    await tester.tap(other);
    await settle();
    expect(find.text("Use the other device's books?"), findsOneWidget);
    expect(await tester.runAsync(parties), ['From the laptop'], reason: 'nothing changes before the second yes');
    await tester.tap(find.widgetWithText(FilledButton, "Use the other device's"));
    await settle();
    expect(find.byKey(const Key('sync-conflict')), findsNothing);
    expect(await tester.runAsync(parties), ['From the phone', 'Another one']);
    expect(server.conflictCopies.values.single, hasLength(1));

    // The replaced books are among the older copies, and come back whole.
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const OlderCopiesScreen()));
    await settle();
    await tester.tap(find.text('Set aside when two devices had changes'));
    await settle();
    expect(find.textContaining('replaced on all your devices'), findsOneWidget);
    await tester.tap(find.text('Go back to it'));
    await settle();
    expect(await tester.runAsync(parties), ['From the laptop']);
    expect(find.text('Before going back to an older copy'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      sync.dispose();
      await manager.db.close();
    });
  });

  testWidgets('a server that takes no new accounts says so instead of showing the form', (tester) async {
    final server = FakeServer();
    final store = MemoryCompanyStore();
    late CompanyManager manager;
    late SyncService sync;
    await tester.runAsync(() async {
      // The fake server closes sign-up once it has an account.
      await server.signUp(email: 'owner@example.com', password: 'password123');
      manager = await CompanyManager.load(store, (_) => AppDatabase(NativeDatabase.memory()));
      sync = SyncService(manager: manager, store: store, api: server, openDb: (_) => AppDatabase(NativeDatabase.memory()));
      await sync.init();
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [syncServiceProvider.overrideWithValue(sync)],
      child: const MaterialApp(home: SignInScreen(create: true)),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signup-closed')), findsOneWidget);
    expect(find.byKey(const Key('signin-email')), findsNothing);
    await tester.tap(find.byKey(const Key('signin-to-signin')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('signin-email')), findsOneWidget);
    expect(find.byKey(const Key('signin-to-create')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      sync.dispose();
      await manager.db.close();
    });
  });
}
