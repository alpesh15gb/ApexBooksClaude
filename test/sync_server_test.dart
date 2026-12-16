// Runs two devices against a real ApexBooks server (server/), end to end.
// Skipped unless APEX_TEST_SERVER is set, e.g.
//   APEX_TEST_SERVER=http://127.0.0.1:8080 flutter test test/sync_server_test.dart
// The server must allow a new account (a fresh database, SIGNUP_MODE=first).
import 'dart:io';

import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/companies.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/sync/sync_api.dart';
import 'package:apexbooks/data/sync/sync_service.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final url = Platform.environment['APEX_TEST_SERVER'];
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('two devices share books through the server', () async {
    final root = Directory.systemTemp.createTempSync('apexbooks_e2e');
    final opened = <(CompanyManager, SyncService)>[];
    Future<(CompanyManager, SyncService)> device(String name) async {
      final dir = Directory('${root.path}/$name')..createSync();
      AppDatabase open(Company c) => AppDatabase(
        DatabaseConnection(NativeDatabase(File('${dir.path}/${c.dbName}.sqlite')), closeStreamsSynchronously: true),
      );
      final store = MemoryCompanyStore();
      final m = await CompanyManager.load(store, open);
      final s = SyncService(
        manager: m,
        store: store,
        api: HttpSyncApi(url!),
        openDb: open,
        debounce: const Duration(milliseconds: 20),
      );
      await s.init();
      opened.add((m, s));
      return (m, s);
    }

    final email = 'e2e${DateTime.now().millisecondsSinceEpoch}@example.com';
    final (pcM, pc) = await device('pc');
    await SettingsRepo(pcM.db).saveBusiness(const BusinessProfile(name: 'Shree Traders', stateCode: '27'));
    await pcM.syncProfile(await SettingsRepo(pcM.db).business());
    await pcM.db.into(pcM.db.parties).insert(PartiesCompanion.insert(name: 'Ravi Kumar'));
    expect((await pc.serverConfig()).signup, isTrue);
    await pc.signUp(email: email, password: 'password123', name: 'Test');
    await pc.upload(pc.uploadOffer);
    expect(pc.state, SyncState.synced);

    final (phoneM, phone) = await device('phone');
    await phone.signIn(email: email, password: 'password123');
    expect(phone.state, SyncState.synced);
    expect([for (final p in await phoneM.db.select(phoneM.db.parties).get()) p.name], ['Ravi Kumar']);
    expect(phoneM.current.name, 'Shree Traders');

    await phoneM.db.into(phoneM.db.parties).insert(PartiesCompanion.insert(name: 'Meena Stores'));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await phone.syncNow();
    await pc.syncNow();
    expect([for (final p in await pcM.db.select(pcM.db.parties).get()) p.name], ['Ravi Kumar', 'Meena Stores']);

    Future<List<String>> names(CompanyManager m) async => [
      for (final p in await m.db.select(m.db.parties).get()) p.name,
    ];

    // Both change at once: whichever uploads second gets a clash.
    Future<((CompanyManager, SyncService), (CompanyManager, SyncService))> clash(String a, String b) async {
      await pcM.db.into(pcM.db.parties).insert(PartiesCompanion.insert(name: a));
      await phoneM.db.into(phoneM.db.parties).insert(PartiesCompanion.insert(name: b));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await phone.syncNow();
      await pc.syncNow();
      final states = [pc.state, phone.state];
      expect(states, containsAll([SyncState.synced, SyncState.conflict]));
      return pc.state == SyncState.conflict ? ((pcM, pc), (phoneM, phone)) : ((phoneM, phone), (pcM, pc));
    }

    // Settled by taking the other device's books.
    var (loser, winner) = await clash('PC 1', 'Phone 1');
    await loser.$2.useServerBooks();
    expect(loser.$2.state, SyncState.synced);
    expect(await names(loser.$1), await names(winner.$1));

    // Settled by keeping this device's books; the other device, whose own
    // change was already uploaded, simply takes them.
    (loser, winner) = await clash('PC 2', 'Phone 2');
    await loser.$2.keepThisDevice();
    expect(loser.$2.state, SyncState.synced);
    await winner.$2.syncNow();
    expect(winner.$2.state, SyncState.synced);
    expect(await names(winner.$1), await names(loser.$1));
    expect(await names(pcM), hasLength(4));

    // A new password signs the other device out; the books stay there.
    expect(await pc.changePassword(current: 'password123', password: 'new-password-1'), greaterThanOrEqualTo(1));
    expect(pc.signedIn, isTrue);
    await phone.syncNow(refreshList: true);
    expect(phone.signedIn, isFalse);
    expect(await names(phoneM), hasLength(4));
    await phone.signIn(email: email, password: 'new-password-1');
    expect(phone.state, SyncState.synced);

    // A second company: renamed on one device, then deleted there, and it
    // leaves the other device too and doesn't come back.
    await pcM.add();
    await SettingsRepo(pcM.db).saveBusiness(const BusinessProfile(name: 'Apex Integrations', stateCode: '29'));
    await pcM.syncProfile(await SettingsRepo(pcM.db).business());
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await pc.syncNow();
    await phone.syncNow(refreshList: true);
    expect(phoneM.companies.map((c) => c.name), ['Shree Traders', 'Apex Integrations']);
    final apexOnPc = pcM.current.id;
    await pc.renameCompany(pcM.companies.first.id, 'Shree Traders & Co');
    await phone.syncNow(refreshList: true);
    expect(phoneM.current.name, 'Shree Traders & Co');
    await pc.deleteCompany(apexOnPc);
    expect(pcM.companies.map((c) => c.name), ['Shree Traders & Co']);
    await phone.syncNow(refreshList: true);
    expect(phoneM.companies.map((c) => c.name), ['Shree Traders & Co']);
    await pc.syncNow(refreshList: true);
    expect(pcM.companies, hasLength(1));
    expect(pc.uploadOffer, isEmpty);

    await pc.signOut();
    for (final (m, s) in opened) {
      s.dispose();
      m.dispose();
    }
    root.deleteSync(recursive: true);
  }, skip: url == null ? 'APEX_TEST_SERVER not set' : false);
}
