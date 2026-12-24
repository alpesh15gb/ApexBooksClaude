import 'dart:io';

import 'package:apexbooks/app/company_host.dart';
import 'package:apexbooks/data/backup.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/companies.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/ui/motion.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Opens each company's books from its own file, like the app does on a
/// phone or desktop, so data survives switching away and back.
CompanyDbOpener fileOpener(Directory dir, [List<String>? opened]) => (c) {
      opened?.add(c.dbName);
      return AppDatabase(DatabaseConnection(
        NativeDatabase(File('${dir.path}/${c.dbName}.sqlite')),
        closeStreamsSynchronously: true,
      ));
    };

Future<void> seedOriginalBooks(Directory dir) async {
  final db = AppDatabase(NativeDatabase(File('${dir.path}/$defaultCompanyDb.sqlite')));
  await SettingsRepo(db).saveBusiness(
      const BusinessProfile(name: 'Shree Traders', stateCode: '27', gstin: '27AAPFU0939F1ZV'));
  await SettingsRepo(db).setMany({'app.theme': 'dark', 'prefix.${TxnType.saleInvoice.name}': 'ST-'});
  await db.into(db.parties).insert(PartiesCompanion.insert(name: 'Ravi Kumar'));
  await db.close();
}

Future<List<String>> partyNames(AppDatabase db) async =>
    [for (final p in await db.select(db.parties).get()) p.name];

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('apexbooks_companies'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('CompanyManager', () {
    test('existing books become the first company, untouched', () async {
      await seedOriginalBooks(dir);
      final store = MemoryCompanyStore();
      final opened = <String>[];
      final m = await CompanyManager.load(store, fileOpener(dir, opened));

      expect(m.companies, hasLength(1));
      expect(m.current.dbName, defaultCompanyDb);
      expect(opened, [defaultCompanyDb]);
      expect(await partyNames(m.db), ['Ravi Kumar']);
      expect((await SettingsRepo(m.db).business()).name, 'Shree Traders');
      expect(store.current, m.current.id);

      await m.syncProfile(await SettingsRepo(m.db).business());
      expect(m.current.name, 'Shree Traders');
      expect(store.companies.single.gstin, '27AAPFU0939F1ZV');
      m.dispose();
    });

    test('a new company has its own empty books, settings and numbering', () async {
      await seedOriginalBooks(dir);
      final store = MemoryCompanyStore();
      final m = await CompanyManager.load(store, fileOpener(dir));
      final first = m.current;

      final second = await m.add();
      expect(m.companies, hasLength(2));
      expect(m.current.id, second.id);
      expect(second.dbName, isNot(defaultCompanyDb));
      expect(await partyNames(m.db), isEmpty);
      expect(await m.db.select(m.db.accounts).get(), hasLength(1), reason: 'cash in hand is created');
      final settings = await SettingsRepo(m.db).all();
      expect((await SettingsRepo(m.db).business()).isSetUp, isFalse);
      expect(await m.devicePref(themeKey), 'dark', reason: 'the look carries over, kept with the device');
      expect(settings.containsKey(themeKey), isFalse);
      expect(AppPrefs.fromMap(settings).prefixFor(TxnType.saleInvoice), TxnType.saleInvoice.defaultPrefix);

      await SettingsRepo(m.db).saveBusiness(const BusinessProfile(name: 'Apex Integrations', stateCode: '29'));
      await m.db.into(m.db.parties).insert(PartiesCompanion.insert(name: 'Meena Rao'));

      await m.switchTo(first.id);
      expect(await partyNames(m.db), ['Ravi Kumar']);
      expect((await SettingsRepo(m.db).business()).name, 'Shree Traders');
      expect(AppPrefs.fromMap(await SettingsRepo(m.db).all()).prefixFor(TxnType.saleInvoice), 'ST-');

      await m.switchTo(second.id);
      expect(await partyNames(m.db), ['Meena Rao']);
      expect((await SettingsRepo(m.db).business()).name, 'Apex Integrations');
      m.dispose();
    });

    test('the list and the open company are remembered', () async {
      final store = MemoryCompanyStore();
      final m = await CompanyManager.load(store, fileOpener(dir));
      final second = await m.add();
      m.dispose();

      final again = await CompanyManager.load(store, fileOpener(dir));
      expect(again.companies.map((c) => c.id), [m.companies.first.id, second.id]);
      expect(again.current.id, second.id);
      again.dispose();
    });

    test('cancelling a new company goes back and drops it from the list', () async {
      await seedOriginalBooks(dir);
      final m = await CompanyManager.load(MemoryCompanyStore(), fileOpener(dir));
      final first = m.current;
      final added = await m.add();
      expect(m.previous?.id, first.id);

      await m.discardUnsetUp(added.id, backTo: first.id);
      expect(m.companies.map((c) => c.id), [first.id]);
      expect(m.current.id, first.id);
      expect(await partyNames(m.db), ['Ravi Kumar']);

      // A company that has been set up is never dropped this way.
      final other = await m.add();
      await SettingsRepo(m.db).saveBusiness(const BusinessProfile(name: 'Kept', stateCode: '29'));
      await m.discardUnsetUp(other.id, backTo: first.id);
      expect(m.companies, hasLength(2));
      // Nor is the first company.
      await m.discardUnsetUp(first.id, backTo: other.id);
      expect(m.companies, hasLength(2));
      m.dispose();
    });

    test('renaming changes the business name, open or not', () async {
      await seedOriginalBooks(dir);
      final store = MemoryCompanyStore();
      final m = await CompanyManager.load(store, fileOpener(dir));
      await m.syncProfile(await SettingsRepo(m.db).business());
      final first = m.current;
      await m.add();
      await SettingsRepo(m.db).saveBusiness(const BusinessProfile(name: 'Apex Integrations', stateCode: '29'));
      await m.syncProfile(await SettingsRepo(m.db).business());

      await m.rename(m.current.id, '  Apex Integrations Pvt Ltd ');
      expect((await SettingsRepo(m.db).business()).name, 'Apex Integrations Pvt Ltd');
      expect(m.current.name, 'Apex Integrations Pvt Ltd');

      await m.rename(first.id, 'Shree Traders & Co');
      expect(store.companies.firstWhere((c) => c.id == first.id).name, 'Shree Traders & Co');
      await m.switchTo(first.id);
      expect((await SettingsRepo(m.db).business()).name, 'Shree Traders & Co');
      expect(await partyNames(m.db), ['Ravi Kumar']);
      await expectLater(m.rename(first.id, '  '), throwsArgumentError);
      m.dispose();
    });

    test('deleting a company erases its books; the last one stays', () async {
      await seedOriginalBooks(dir);
      final store = MemoryCompanyStore();
      final m = await CompanyManager.load(store, fileOpener(dir));
      final first = m.current;
      await expectLater(m.remove(first.id), throwsStateError);

      final second = await m.add();
      await SettingsRepo(m.db).saveBusiness(const BusinessProfile(name: 'Apex', stateCode: '29'));
      await m.db.into(m.db.parties).insert(PartiesCompanion.insert(name: 'Apex customer'));
      final third = await m.add();
      await SettingsRepo(m.db).saveBusiness(const BusinessProfile(name: 'Third', stateCode: '29'));

      // Deleting another company leaves the open one open.
      await m.remove(second.id);
      expect(m.companies.map((c) => c.id), [first.id, third.id]);
      expect(m.current.id, third.id);
      final erased = fileOpener(dir)(second);
      expect(await partyNames(erased), isEmpty);
      expect(await SettingsRepo(erased).all(), isEmpty);
      await erased.close();

      // Deleting the open company opens the one used before it.
      await m.switchTo(first.id);
      await m.switchTo(third.id);
      await m.remove(third.id);
      expect(m.current.id, first.id);
      expect(await partyNames(m.db), ['Ravi Kumar']);
      expect(store.companies.map((c) => c.id), [first.id]);
      expect(store.current, first.id);
      await expectLater(m.remove(first.id), throwsStateError);

      // The original books can be deleted too, once another company exists.
      final fourth = await m.add();
      await m.remove(first.id);
      expect(m.current.id, fourth.id);
      expect(m.companies, hasLength(1));
      m.dispose();
    });

    test('the on-device list survives reopening', () async {
      final file = File('${dir.path}/apexbooks_companies.sqlite');
      final store = DriftCompanyStore(NativeDatabase(file));
      final a = Company(id: 'c1', dbName: defaultCompanyDb, name: 'Shree Traders', createdAt: DateTime(2026, 1, 1));
      final b = Company(id: 'cx', dbName: 'apexbooks_cx', name: 'Apex', gstin: '29ABCDE1234F1Z5', createdAt: DateTime(2026, 2, 1));
      await store.save([a, b], 'cx');
      await store.close();

      final reopened = DriftCompanyStore(NativeDatabase(file));
      expect(await reopened.load(), [a, b]);
      expect(await reopened.currentId(), 'cx');
      await reopened.close();
    });
  });

  test('backup file names carry the company when there are several', () {
    final at = DateTime(2026, 3, 4, 9, 5);
    expect(backupFileName(at), 'ApexBooks_backup_20260304_0905.json');
    expect(backupFileName(at, company: 'Shree Traders & Co.'), 'ApexBooks_backup_Shree_Traders_Co_20260304_0905.json');
  });

  testWidgets('switch company from More, add one, and go back', (tester) async {
    FadeSlideIn.enabled = false;
    await tester.runAsync(() => seedOriginalBooks(dir));
    final store = MemoryCompanyStore();
    await tester.pumpWidget(CompanyHost(store: store, openDb: fileOpener(dir)));
    await tester.pumpAndSettle();

    final bar = find.byKey(const Key('bottom-bar'));
    expect(bar, findsOneWidget);
    await tester.tap(find.descendant(of: bar, matching: find.text('More')));
    await tester.pumpAndSettle();
    expect(find.text('Switch company'), findsOneWidget);
    expect(find.text('1 company · add or open another'), findsOneWidget);

    await tester.tap(find.text('Switch company'));
    await tester.pumpAndSettle();
    expect(find.text('Companies'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('company-c1')), matching: find.text('Shree Traders')),
        findsWidgets);

    await tester.tap(find.byKey(const ValueKey('add-company')));
    await tester.pumpAndSettle();
    expect(find.text('Set up your business'), findsOneWidget);
    expect(store.companies, hasLength(2));
    expect(find.text('Back to Shree Traders'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cancel-new-company')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bottom-bar')), findsOneWidget);
    expect(store.companies, hasLength(1));
    expect(store.current, 'c1');

    // Unmount so the open database closes before the files are removed.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('rename and delete companies from the switcher', (tester) async {
    FadeSlideIn.enabled = false;
    await tester.runAsync(() async {
      await seedOriginalBooks(dir);
      final db = AppDatabase(NativeDatabase(File('${dir.path}/apexbooks_c2.sqlite')));
      await SettingsRepo(db).saveBusiness(const BusinessProfile(name: 'Apex', stateCode: '29'));
      await db.close();
    });
    final store = MemoryCompanyStore()
      ..companies = [
        Company(id: 'c1', dbName: defaultCompanyDb, name: 'Shree Traders', createdAt: DateTime(2026)),
        Company(id: 'c2', dbName: 'apexbooks_c2', name: 'Apex', createdAt: DateTime(2026, 2)),
      ]
      ..current = 'c1';
    await tester.pumpWidget(CompanyHost(store: store, openDb: fileOpener(dir)));
    await tester.pumpAndSettle();

    Future<void> openMenu(String id) async {
      final bar = find.byKey(const Key('bottom-bar'));
      await tester.tap(find.descendant(of: bar, matching: find.text('More')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Switch company'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('company-menu-$id')));
      await tester.pumpAndSettle();
    }

    // Rename the company that isn't open.
    await openMenu('c2');
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('rename-company-field')), 'Apex Integrations');
    await tester.tap(find.byKey(const Key('rename-company-save')));
    await tester.pumpAndSettle();
    expect(store.companies.map((c) => c.name), ['Shree Traders', 'Apex Integrations']);

    // Delete the open one: it asks for the name before deleting.
    await openMenu('c1');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Shree Traders?'), findsOneWidget);
    expect(find.textContaining("can't be undone"), findsOneWidget);
    expect(find.text('Apex Integrations opens after this one is deleted.'), findsOneWidget);
    final confirm = find.byKey(const Key('delete-company-confirm'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('delete-company-field')), 'Shree');
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('delete-company-field')), 'shree traders');
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(store.companies.map((c) => c.id), ['c2']);
    expect(store.current, 'c2');
    expect(find.byKey(const Key('bottom-bar')), findsOneWidget);

    // The last company can't be deleted.
    await openMenu('c2');
    final delete = tester.widget<PopupMenuItem<Object?>>(
        find.ancestor(of: find.text('Delete'), matching: find.byWidgetPredicate((w) => w is PopupMenuItem)));
    expect(delete.enabled, isFalse);
    expect(find.text("Your only company can't be deleted"), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
