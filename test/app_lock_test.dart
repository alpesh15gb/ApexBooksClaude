// The PIN lock, and the screen shown when the books can't be opened.
import 'dart:io';

import 'package:apexbooks/app/company_host.dart';
import 'package:apexbooks/app/lock_screen.dart';
import 'package:apexbooks/app/recovery_screen.dart';
import 'package:apexbooks/app/shell.dart';
import 'package:apexbooks/data/app_lock.dart';
import 'package:apexbooks/data/backup.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/companies.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/features/parties/party_form_screen.dart';
import 'package:apexbooks/features/nav.dart';
import 'package:apexbooks/features/settings/app_lock_screen.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sync_screens_test.dart' show fileOpener;
import 'sync_test.dart' show FakeServer;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FadeSlideIn.enabled = false;

  group('AppLock', () {
    test('keeps a salted hash, and only the right PIN opens it', () async {
      final store = MemoryCompanyStore();
      final lock = AppLock(store);
      await lock.load();
      expect((lock.enabled, lock.locked), (false, false));
      await lock.setPin('4821');
      final kept = store.meta[AppLock.pinKey]!;
      expect(kept, isNot(contains('4821')));
      await lock.setPin('4821');
      expect(store.meta[AppLock.pinKey], isNot(kept), reason: 'a new salt every time');

      final restarted = AppLock(store);
      await restarted.load();
      expect(restarted.locked, isTrue);
      expect(await restarted.unlock('4822'), isFalse);
      expect(restarted.locked, isTrue);
      expect(await restarted.unlock('4821'), isTrue);
      expect(restarted.locked, isFalse);
      for (final (pin, ok) in [('123', false), ('1234', true), ('123456', true), ('1234567', false), ('12a4', false)]) {
        expect(AppLock.isValidPin(pin), ok, reason: pin);
      }
    });

    test('five wrong tries make a growing wait, also after a restart', () async {
      var now = DateTime(2026, 12, 24, 10);
      final store = MemoryCompanyStore();
      var lock = AppLock(store, now: () => now);
      await lock.setPin('4821');
      for (var i = 0; i < 5; i++) {
        expect(lock.wait, Duration.zero);
        await lock.check('0000');
      }
      expect(lock.wait, const Duration(seconds: 30));
      expect(await lock.check('4821'), isFalse, reason: 'nothing is accepted while waiting');

      lock = AppLock(store, now: () => now);
      await lock.load();
      expect(lock.wait, const Duration(seconds: 30));
      now = now.add(const Duration(seconds: 31));
      await lock.check('0000');
      expect(lock.wait, const Duration(minutes: 1));
      for (var i = 0; i < 12; i++) {
        now = now.add(const Duration(hours: 2));
        await lock.check('0000');
      }
      expect(lock.wait, const Duration(hours: 1));
      now = now.add(const Duration(hours: 1));
      expect(await lock.unlock('4821'), isTrue);
      expect(lock.triesLeft, 5);
    });

    test('locks after a minute away, not after a moment', () async {
      var now = DateTime(2026, 12, 24, 10);
      final lock = AppLock(MemoryCompanyStore(), now: () => now);
      void away(Duration d) {
        lock.hidden();
        now = now.add(d);
        lock.shown();
      }

      away(const Duration(hours: 1));
      expect(lock.locked, isFalse, reason: 'no PIN set');
      await lock.setPin('4821');
      away(const Duration(seconds: 59));
      expect(lock.locked, isFalse);
      away(const Duration(minutes: 1));
      expect(lock.locked, isTrue);
    });
  });

  group('in the app', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('apexbooks_lock'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<void> books(WidgetTester tester) => tester.runAsync(() async {
          final db = fileOpener(dir)(Company(id: 'c1', dbName: defaultCompanyDb, createdAt: DateTime(2026)));
          await SettingsRepo(db).saveBusiness(const BusinessProfile(name: 'Shree Traders', stateCode: '27'));
          await db.close();
        });

    Future<void> start(WidgetTester tester, CompanyStore store, {FakeServer? server, CompanyDbOpener? openDb}) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
          CompanyHost(store: store, openDb: openDb ?? fileOpener(dir), api: server ?? FakeServer()));
      await tester.pumpAndSettle();
    }

    Future<void> type(WidgetTester tester, String pin) async {
      for (final d in pin.split('')) {
        await tester.tap(find.byKey(ValueKey('pin-$d')));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }

    testWidgets('set a PIN, be asked at start, and turn it off', (tester) async {
      await books(tester);
      final store = MemoryCompanyStore();
      await start(tester, store);
      push(tester.element(find.byType(AppShell)), const AppLockScreen());
      await tester.pumpAndSettle();
      expect(find.textContaining("doesn't encrypt"), findsOneWidget);
      await tester.tap(find.byKey(const Key('lock-set')));
      await tester.pumpAndSettle();
      await type(tester, '48216');
      await tester.tap(find.byKey(const Key('pin-ok')));
      await tester.pumpAndSettle();
      await type(tester, '48217');
      expect(find.textContaining("weren't the same"), findsOneWidget);
      await type(tester, '48216');
      await tester.tap(find.byKey(const Key('pin-ok')));
      await tester.pumpAndSettle();
      await type(tester, '48216');
      expect(find.text('App lock is on'), findsWidgets);
      await unmount(tester);

      // Next start: the books are not shown until the PIN is right.
      await start(tester, store);
      expect(find.byKey(const Key('lock-screen')), findsOneWidget);
      expect(find.text('Shree Traders'), findsNothing);
      expect(tester.takeException(), isNull);
      await type(tester, '11111');
      expect(find.textContaining('4 tries left'), findsOneWidget);
      // A keyboard works too.
      for (final k in [
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit8,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit6,
      ]) {
        await tester.sendKeyEvent(k);
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lock-screen')), findsNothing);
      expect(find.text('Shree Traders'), findsWidgets);

      push(tester.element(find.byType(AppShell)), const AppLockScreen());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lock-off')));
      await tester.pumpAndSettle();
      await type(tester, '48216');
      expect(find.text('App lock is off'), findsWidgets);
      expect(store.meta.containsKey(AppLock.pinKey), isFalse);
      await unmount(tester);
    });

    testWidgets('locking keeps a half-filled form, and Back does not touch it', (tester) async {
      await books(tester);
      final store = MemoryCompanyStore();
      await tester.runAsync(() => AppLock(store).setPin('4821'));
      await start(tester, store);
      await type(tester, '4821');
      push(tester.element(find.byType(AppShell)), const PartyFormScreen());
      await tester.pumpAndSettle();
      await tester.enterText(
          find.descendant(of: find.byType(PartyFormScreen), matching: find.byType(TextField)).first, 'Half typed');
      final lock = ProviderScope.containerOf(tester.element(find.byType(AppShell, skipOffstage: false)))
          .read(appLockProvider)!;
      // As after a long time in the background.
      await tester.runAsync(lock.load);
      tester.element(find.byType(AppLockGate)).markNeedsBuild();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lock-screen')), findsOneWidget);
      expect(find.text('Half typed'), findsNothing);
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        calls.add(c.method);
        return null;
      });
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(calls, contains('SystemNavigator.pop'));
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
      await type(tester, '4821');
      expect(find.text('Half typed'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('a forgotten PIN: the account password turns the lock off', (tester) async {
      await books(tester);
      final server = FakeServer();
      final store = MemoryCompanyStore();
      await start(tester, store, server: server);
      final scope = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
      final sync = scope.read(syncServiceProvider)!;
      await tester.runAsync(() async {
        await sync.signUp(email: 'ravi@example.com', password: 'password123');
        await sync.upload(sync.uploadable);
        await scope.read(appLockProvider)!.setPin('4821');
      });
      await unmount(tester);

      await start(tester, store, server: server);
      await tester.ensureVisible(find.byKey(const Key('forgot-pin')));
      await tester.tap(find.byKey(const Key('forgot-pin')));
      await tester.pumpAndSettle();
      expect(find.textContaining('r***@example.com'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('forgot-password')), 'wrong-password');
      await tester.tap(find.byKey(const Key('forgot-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lock-screen')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byKey(const Key('forgot-password')), 'password123');
      await tester.tap(find.byKey(const Key('forgot-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lock-screen')), findsNothing);
      expect(find.text('Shree Traders'), findsWidgets);
      expect(store.meta.containsKey(AppLock.pinKey), isFalse);
      await unmount(tester);
    });

    testWidgets('books that cannot be opened: try again, or restore into a new file', (tester) async {
      await books(tester);
      final file = File('${dir.path}/$defaultCompanyDb.sqlite');
      final good = file.readAsBytesSync();
      final broken = Uint8List.fromList(List.filled(8192, 7));
      file.writeAsBytesSync(broken);
      final store = MemoryCompanyStore();
      await start(tester, store);
      expect(find.byType(RecoveryScreen), findsOneWidget);
      expect(find.byKey(const Key('recovery-restore')), findsOneWidget);
      expect(tester.takeException(), isNull);

      final manager = ProviderScope.containerOf(tester.element(find.byType(RecoveryScreen))).read(companyManagerProvider)!;
      await tester.runAsync(() async {
        final other = AppDatabase(NativeDatabase.memory());
        await SettingsRepo(other).saveBusiness(const BusinessProfile(name: 'From the backup', stateCode: '27'));
        final backup = await exportBackup(other);
        await other.close();
        // A file that isn't a backup changes nothing.
        await expectLater(manager.replaceUnreadable('{}'), throwsA(isA<FormatException>()));
        expect(manager.current.dbName, defaultCompanyDb);
        await manager.replaceUnreadable(backup);
      });
      await tester.pumpAndSettle();
      expect(find.byType(RecoveryScreen), findsNothing);
      expect(find.text('From the backup'), findsWidgets);
      expect(file.readAsBytesSync(), broken, reason: 'the damaged file is left alone');
      expect(store.companies.single.dbName, isNot(defaultCompanyDb));
      await unmount(tester);

      // When the file is fine again, trying again is enough.
      final again = MemoryCompanyStore();
      await start(tester, again);
      expect(find.byType(RecoveryScreen), findsOneWidget);
      file.writeAsBytesSync(good);
      await tester.tap(find.byKey(const Key('recovery-retry')));
      await tester.pumpAndSettle();
      expect(find.byType(RecoveryScreen), findsNothing);
      expect(find.text('Shree Traders'), findsWidgets);
      await unmount(tester);
    });
  });
}
