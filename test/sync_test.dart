import 'dart:convert';
import 'dart:io';

import 'package:apexbooks/data/backup.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/companies.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/sync/sync_api.dart';
import 'package:apexbooks/data/sync/sync_service.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// The ApexBooks server, in memory: accounts, companies and their books,
/// with the same version rules as the real one.
class FakeServer implements SyncApi {
  final users = <String, ({String id, String password})>{};
  final tokens = <String, String>{}; // token -> user id
  final names = <String, String>{}; // email -> name
  final companiesById = <String, ({String owner, RemoteCompany info, Uint8List? data})>{};
  final conflictCopies = <String, List<Uint8List>>{};
  bool offline = false;

  /// Runs once while the next download is on its way.
  Future<void> Function()? duringDownload;

  /// Runs before a company is created or uploaded, to refuse it.
  void Function()? refuse;

  /// A server from before companies could be deleted.
  bool oldServer = false;
  int _n = 0;

  void _check() {
    if (offline) throw OfflineException('test');
  }

  String _user(String token) {
    final u = tokens[token];
    if (u == null) throw ApiException(401, 'signed_out', 'Please sign in again.');
    return u;
  }

  @override
  Future<ServerConfig> config() async {
    _check();
    return ServerConfig(signup: users.isEmpty, signupNeedsCode: false);
  }

  @override
  Future<SignInResult> signUp({
    required String email,
    required String password,
    String name = '',
    String code = '',
  }) async {
    _check();
    if (users.containsKey(email)) throw ApiException(409, 'email_taken', 'An account with this email already exists.');
    users[email] = (id: 'u${++_n}', password: password);
    names[email] = name;
    return signIn(email: email, password: password);
  }

  @override
  Future<SignInResult> signIn({required String email, required String password}) async {
    _check();
    final u = users[email];
    if (u == null || u.password != password) {
      throw ApiException(401, 'bad_login', "That email and password don't match an account.");
    }
    final token = 't${++_n}';
    tokens[token] = u.id;
    return SignInResult(token, SyncUser(id: u.id, email: email, name: names[email] ?? ''));
  }

  @override
  Future<void> signOut(String token) async => tokens.remove(token);

  @override
  Future<int> changePassword(String token, {required String current, required String password}) async {
    _check();
    final id = _user(token);
    final email = users.entries.firstWhere((e) => e.value.id == id).key;
    if (users[email]!.password != current) {
      throw ApiException(403, 'wrong_password', "Your current password isn't right.");
    }
    if (password.length < 8) throw ApiException(400, 'weak_password', 'Use a password of 8 to 72 characters.');
    users[email] = (id: id, password: password);
    return signOutOthers(token);
  }

  @override
  Future<int> signOutOthers(String token) async {
    _check();
    final id = _user(token);
    final others = [for (final e in tokens.entries) if (e.value == id && e.key != token) e.key];
    others.forEach(tokens.remove);
    return others.length;
  }

  @override
  Future<CompanyList> companies(String token) async {
    _check();
    final u = _user(token);
    return CompanyList([
      for (final c in companiesById.values)
        if (c.owner == u) c.info,
    ], {
      for (final e in deletedBy.entries)
        if (e.value == u) e.key,
    });
  }

  /// Deleted company id -> owner.
  final deletedBy = <String, String>{};

  @override
  Future<void> deleteCompany(String token, String id) async {
    if (oldServer) throw ApiException(404, 'not_found', 'No such API.');
    await company(token, id);
    deletedBy[id] = companiesById.remove(id)!.owner;
    conflictCopies.remove(id);
  }

  @override
  Future<RemoteCompany> company(String token, String id) async {
    _check();
    final c = companiesById[id];
    if (c == null || c.owner != _user(token)) throw ApiException(404, 'no_company', 'Not found');
    return c.info;
  }

  @override
  Future<RemoteCompany> createCompany(String token, {required String name, required String gstin}) async {
    _check();
    refuse?.call();
    final id = 'r${++_n}';
    final info = RemoteCompany(id: id, name: name, gstin: gstin, version: 0);
    companiesById[id] = (owner: _user(token), info: info, data: null);
    return info;
  }

  @override
  Future<(int, Uint8List)?> download(String token, String id) async {
    final c = companiesById[(await company(token, id)).id]!;
    final during = duringDownload;
    duringDownload = null;
    await during?.call();
    return c.data == null ? null : (c.info.version, c.data!);
  }

  @override
  Future<UploadResult> upload(
    String token,
    String id, {
    required int base,
    required Uint8List data,
    required String name,
    required String gstin,
    required int format,
  }) async {
    final c = companiesById[(await company(token, id)).id]!;
    refuse?.call();
    if (format < c.info.format) throw ApiException(409, 'update_app', 'Update ApexBooks on this device.');
    if (c.info.version != base) return UploadResult.clash(c.info.version);
    final info = RemoteCompany(
      id: id,
      name: name.isEmpty ? c.info.name : name,
      gstin: gstin,
      version: c.info.version + 1,
      format: format,
    );
    companiesById[id] = (owner: c.owner, info: info, data: data);
    return UploadResult.ok(info);
  }

  @override
  Future<void> uploadConflictCopy(String token, String id, Uint8List data, {required int format}) async {
    await company(token, id);
    conflictCopies.putIfAbsent(id, () => []).add(data);
  }

  @override
  Future<List<ServerCopy>> history(String token, String id) async {
    await company(token, id);
    final copies = conflictCopies[id] ?? const [];
    return [
      for (var i = copies.length - 1; i >= 0; i--)
        ServerCopy(id: i, version: 1, at: DateTime(2026, 12, 20, 9, i), device: 'Android', replaced: true),
    ];
  }

  @override
  Future<Uint8List> oldCopy(String token, String id, int copyId) async => conflictCopies[id]![copyId];

  /// Books as another device would upload them.
  Future<void> putBooks(String id, AppDatabase from, {int format = 1}) async {
    final c = companiesById[id]!;
    final p = await booksPayload(from);
    companiesById[id] = (
      owner: c.owner,
      info: RemoteCompany(
        id: id,
        name: c.info.name,
        gstin: c.info.gstin,
        version: c.info.version + 1,
        updatedBy: 'Phone',
        format: format,
      ),
      data: p.data,
    );
  }
}

/// One device: its own folder of databases, company list and sync.
class Device {
  Device(this.dir, this.server);
  final Directory dir;
  final FakeServer server;
  final store = MemoryCompanyStore();
  late CompanyManager manager;
  late SyncService sync;

  CompanyDbOpener get opener =>
      (c) => AppDatabase(
        DatabaseConnection(NativeDatabase(File('${dir.path}/${c.dbName}.sqlite')), closeStreamsSynchronously: true),
      );

  Future<Device> start() async {
    manager = await CompanyManager.load(store, opener);
    sync = SyncService(
      manager: manager,
      store: store,
      api: server,
      openDb: opener,
      debounce: const Duration(milliseconds: 20),
      pollEvery: const Duration(hours: 1),
    );
    await sync.init();
    return this;
  }

  AppDatabase get db => manager.db;

  Future<void> setUpBusiness(String name) async {
    await SettingsRepo(db).saveBusiness(BusinessProfile(name: name, stateCode: '27'));
    await manager.syncProfile(await SettingsRepo(db).business());
  }

  Future<void> addParty(String name) => db.into(db.parties).insert(PartiesCompanion.insert(name: name));

  Future<List<String>> parties() async => [for (final p in await db.select(db.parties).get()) p.name];

  /// Waits for the debounced upload and the sync it starts.
  Future<void> settle() async {
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await sync.syncNow();
  }

  Future<void> stop() async {
    sync.dispose();
    manager.dispose();
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory root;
  late FakeServer server;
  final devices = <Device>[];

  Future<Device> device(String name) async {
    final d = Directory('${root.path}/$name')..createSync();
    final dev = await Device(d, server).start();
    devices.add(dev);
    return dev;
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('apexbooks_sync');
    server = FakeServer();
  });
  tearDown(() async {
    final all = List.of(devices);
    devices.clear();
    for (final d in all) {
      await d.stop();
    }
    root.deleteSync(recursive: true);
  });

  test('the same books always give the same fingerprint', () async {
    final a = await device('a');
    await a.setUpBusiness('Shree Traders');
    await a.addParty('Ravi Kumar');
    final p1 = await booksPayload(a.db);
    final p2 = await booksPayload(a.db);
    expect(p1.hash, p2.hash);
    await a.addParty('Meena');
    expect((await booksPayload(a.db)).hash, isNot(p1.hash));
  });

  test('a new browser signs in and gets the same books', () async {
    // The computer: books made before signing in, then added to the account.
    final pc = await device('pc');
    await pc.setUpBusiness('Shree Traders');
    await pc.addParty('Ravi Kumar');
    await pc.sync.signUp(email: 'alpesh@example.com', password: 'password123');
    expect(pc.sync.uploadOffer.map((c) => c.name), ['Shree Traders']);
    await pc.sync.upload(pc.sync.uploadOffer);
    await pc.settle();
    expect(pc.sync.state, SyncState.synced);
    expect(server.companiesById.values.single.info.version, 1);
    expect(pc.sync.uploadOffer, isEmpty);

    // A fresh browser: only the empty setup company.
    final browser = await device('browser');
    expect(browser.manager.current.name, '');
    await browser.sync.signIn(email: 'alpesh@example.com', password: 'password123');
    expect(browser.sync.state, SyncState.synced);
    expect(await browser.parties(), ['Ravi Kumar']);
    expect((await SettingsRepo(browser.db).business()).name, 'Shree Traders');
    expect(browser.manager.companies, hasLength(1), reason: 'the empty company takes the account\'s books');
    expect(browser.sync.uploadOffer, isEmpty);

    // A change in the browser reaches the computer.
    await browser.addParty('Meena Stores');
    await browser.settle();
    expect(server.companiesById.values.single.info.version, 2);
    await pc.sync.syncNow();
    expect(await pc.parties(), ['Ravi Kumar', 'Meena Stores']);
    expect(pc.sync.state, SyncState.synced);
  });

  test('a company set up after signing in goes to the account by itself', () async {
    final a = await device('a');
    await a.sync.signUp(email: 'new@example.com', password: 'password123');
    expect(server.companiesById, isEmpty, reason: 'nothing to upload before setup');
    await a.setUpBusiness('Fresh Start');
    await a.settle();
    expect(server.companiesById.values.single.info.name, 'Fresh Start');
    expect(server.companiesById.values.single.info.version, 1);
    expect(a.sync.uploadOffer, isEmpty);

    // So does a second company added on this device.
    await a.manager.add();
    await a.setUpBusiness('Second Shop');
    await a.settle();
    expect(server.companiesById.values.map((c) => c.info.name), unorderedEquals(['Fresh Start', 'Second Shop']));
  });

  test('companies from other devices are listed and load when opened', () async {
    final pc = await device('pc');
    await pc.sync.signUp(email: 'a@example.com', password: 'password123');
    await pc.setUpBusiness('First Co');
    await pc.settle();
    await pc.manager.add();
    await pc.setUpBusiness('Second Co');
    await pc.addParty('Second Co customer');
    await pc.settle();

    final phone = await device('phone');
    await phone.sync.signIn(email: 'a@example.com', password: 'password123');
    expect(phone.manager.companies.map((c) => c.name), ['First Co', 'Second Co']);
    final second = phone.manager.companies.firstWhere((c) => c.name == 'Second Co');
    await phone.manager.switchTo(second.id);
    await phone.sync.syncNow();
    expect(await phone.parties(), ['Second Co customer']);
  });

  /// A computer with two companies on the account, and a phone signed in.
  Future<(Device, Device)> twoCompanies() async {
    final pc = await device('pc');
    await pc.sync.signUp(email: 'a@example.com', password: 'password123');
    await pc.setUpBusiness('First Co');
    await pc.settle();
    await pc.manager.add();
    await pc.setUpBusiness('Second Co');
    await pc.addParty('Second Co customer');
    await pc.settle();
    final phone = await device('phone');
    await phone.sync.signIn(email: 'a@example.com', password: 'password123');
    expect(phone.manager.companies.map((c) => c.name), ['First Co', 'Second Co']);
    return (pc, phone);
  }

  Company named(Device d, String name) => d.manager.companies.firstWhere((c) => c.name == name);

  test('a deleted company leaves the account and the other devices for good', () async {
    final (pc, phone) = await twoCompanies();
    final second = named(pc, 'Second Co');
    expect(pc.manager.current.id, second.id);

    await pc.sync.deleteCompany(second.id);
    expect(pc.manager.companies.map((c) => c.name), ['First Co']);
    expect(pc.manager.current.name, 'First Co');
    expect(server.companiesById.values.map((c) => c.info.name), ['First Co']);
    expect(server.deletedBy, hasLength(1));

    await phone.sync.syncNow(refreshList: true);
    expect(phone.manager.companies.map((c) => c.name), ['First Co']);

    // Nothing brings it back: not the next sync, not an upload offer.
    await pc.settle();
    await pc.sync.syncNow(refreshList: true);
    await phone.sync.syncNow(refreshList: true);
    expect(server.companiesById, hasLength(1));
    expect(pc.manager.companies, hasLength(1));
    expect(phone.manager.companies, hasLength(1));
    expect(pc.sync.uploadOffer, isEmpty);
    expect(pc.sync.state, SyncState.synced);

    // The last company can't be deleted.
    await expectLater(pc.sync.deleteCompany(pc.manager.current.id), throwsStateError);
  });

  test('the open company deleted on another device closes there too', () async {
    final (pc, phone) = await twoCompanies();
    await phone.manager.switchTo(named(phone, 'Second Co').id);
    await phone.sync.syncNow();
    expect(await phone.parties(), ['Second Co customer']);

    await pc.sync.deleteCompany(named(pc, 'Second Co').id);
    await phone.sync.syncNow();
    expect(phone.manager.companies.map((c) => c.name), ['First Co']);
    expect(phone.manager.current.name, 'First Co');
    expect(phone.sync.notice, 'Second Co was deleted on another device, so it was removed from this one too.');
    expect(phone.sync.state, SyncState.synced);
  });

  test('a company deleted offline is deleted on the server when back online', () async {
    final (pc, phone) = await twoCompanies();
    server.offline = true;
    await pc.sync.deleteCompany(named(pc, 'First Co').id);
    expect(pc.manager.companies.map((c) => c.name), ['Second Co']);
    expect(server.companiesById, hasLength(2));

    server.offline = false;
    await pc.sync.syncNow(refreshList: true);
    expect(server.companiesById.values.map((c) => c.info.name), ['Second Co']);
    expect(pc.manager.companies.map((c) => c.name), ['Second Co'], reason: 'not listed again from the server');
    await phone.sync.syncNow(refreshList: true);
    expect(phone.manager.companies.map((c) => c.name), ['Second Co']);
  });

  test('a server that can\'t delete yet keeps the company everywhere', () async {
    final (pc, _) = await twoCompanies();
    server.oldServer = true;
    await expectLater(
      pc.sync.deleteCompany(named(pc, 'First Co').id),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('needs an update'))),
    );
    expect(pc.manager.companies, hasLength(2));
    expect(server.companiesById, hasLength(2));
  });

  test('renaming a company reaches the server and the other devices', () async {
    final (pc, phone) = await twoCompanies();
    // Not the open one: its books are updated and uploaded.
    final first = named(pc, 'First Co');
    final versionBefore = server.companiesById.values.firstWhere((c) => c.info.name == 'First Co').info.version;
    await pc.sync.renameCompany(first.id, 'First Company Ltd');
    final onServer = server.companiesById.values.firstWhere((c) => c.info.name == 'First Company Ltd');
    expect(onServer.info.version, versionBefore + 1);

    // The open one: through the normal sync.
    await pc.sync.renameCompany(pc.manager.current.id, 'Second Company Ltd');
    await pc.settle();
    expect(server.companiesById.values.map((c) => c.info.name), unorderedEquals(['First Company Ltd', 'Second Company Ltd']));

    await phone.sync.syncNow(refreshList: true);
    expect(phone.manager.companies.map((c) => c.name), ['First Company Ltd', 'Second Company Ltd']);
    await phone.manager.switchTo(named(phone, 'Second Company Ltd').id);
    await phone.sync.syncNow();
    expect((await SettingsRepo(phone.db).business()).name, 'Second Company Ltd');
    expect(await phone.parties(), ['Second Co customer']);
  });

  test('changes on two devices: keep this device\'s books', () async {
    final a = await device('a');
    await a.setUpBusiness('Shree Traders');
    await a.sync.signUp(email: 'a@example.com', password: 'password123');
    await a.sync.upload(a.sync.uploadOffer);
    await a.settle();
    final remoteId = a.sync.linkFor(a.manager.current.id)!.remoteId!;

    // Another device uploads while this one is offline with its own change.
    final other = AppDatabase(NativeDatabase.memory());
    await SettingsRepo(other).saveBusiness(const BusinessProfile(name: 'Shree Traders', stateCode: '27'));
    await other.into(other.parties).insert(PartiesCompanion.insert(name: 'From the phone'));
    await server.putBooks(remoteId, other);
    await other.close();
    server.offline = true;
    await a.addParty('From the laptop');
    await a.settle();
    expect(a.sync.state, SyncState.offline);
    server.offline = false;
    await a.sync.syncNow();
    expect(a.sync.state, SyncState.conflict);
    expect(await a.parties(), ['From the laptop'], reason: 'nothing is overwritten until the user chooses');

    await a.sync.keepThisDevice();
    expect(a.sync.state, SyncState.synced);
    expect(server.companiesById[remoteId]!.info.version, 3);
    final onServer = AppDatabase(NativeDatabase.memory());
    await restoreFromPayload(onServer, server.companiesById[remoteId]!.data!);
    expect([for (final p in await onServer.select(onServer.parties).get()) p.name], ['From the laptop']);
    await onServer.close();
  });

  test('changes on two devices: use the other device\'s books, keeping a copy', () async {
    final a = await device('a');
    await a.setUpBusiness('Shree Traders');
    await a.sync.signUp(email: 'a@example.com', password: 'password123');
    await a.sync.upload(a.sync.uploadOffer);
    await a.settle();
    final remoteId = a.sync.linkFor(a.manager.current.id)!.remoteId!;

    final other = AppDatabase(NativeDatabase.memory());
    await SettingsRepo(other).saveBusiness(const BusinessProfile(name: 'Shree Traders', stateCode: '27'));
    await other.into(other.parties).insert(PartiesCompanion.insert(name: 'From the phone'));
    await server.putBooks(remoteId, other);
    await other.close();
    await a.addParty('From the laptop');
    await a.settle();
    expect(a.sync.state, SyncState.conflict);

    await a.sync.useServerBooks();
    expect(a.sync.state, SyncState.synced);
    expect(await a.parties(), ['From the phone']);
    expect(server.conflictCopies[remoteId], hasLength(1), reason: 'the laptop\'s books are parked on the server');
    // In step now: no more uploads or clashes.
    await a.settle();
    expect(a.sync.state, SyncState.synced);
    expect(server.companiesById[remoteId]!.info.version, 2);
  });

  /// A device whose company is in the account, and its id there.
  Future<(Device, String)> synced() async {
    final a = await device('a');
    await a.setUpBusiness('Shree Traders');
    await a.sync.signUp(email: 'a@example.com', password: 'password123');
    await a.sync.upload(a.sync.uploadOffer);
    await a.settle();
    return (a, a.sync.linkFor(a.manager.current.id)!.remoteId!);
  }

  /// The same company, changed on another device, uploaded.
  Future<void> otherDeviceAdds(String remoteId, String party, {int format = 1}) async {
    final other = AppDatabase(NativeDatabase.memory());
    await restoreFromPayload(other, server.companiesById[remoteId]!.data!);
    await other.into(other.parties).insert(PartiesCompanion.insert(name: party));
    await server.putBooks(remoteId, other, format: format);
    await other.close();
  }

  test('something saved while newer books download is not lost', () async {
    final (a, remoteId) = await synced();
    await otherDeviceAdds(remoteId, 'From the phone');
    server.duringDownload = () => a.addParty('Typed meanwhile');
    await a.sync.syncNow();
    expect(await a.parties(), ['Typed meanwhile'], reason: 'the download must not replace it');
    expect(a.sync.state, SyncState.conflict);
    final diff = a.sync.conflict!.diff;
    expect((diff.here.ownParties, diff.there.ownParties), (1, 1));

    // The same while the user is settling a clash.
    server.duringDownload = () => a.addParty('And this');
    await a.sync.useServerBooks();
    expect(a.sync.state, SyncState.conflict);
    expect(await a.parties(), ['Typed meanwhile', 'And this']);
    await a.sync.useServerBooks();
    expect(a.sync.state, SyncState.synced);
    expect(await a.parties(), ['From the phone']);
  });

  test('keeping this device\'s books sets the other copy aside, and it can be read again', () async {
    final (a, remoteId) = await synced();
    await otherDeviceAdds(remoteId, 'From the phone');
    await a.addParty('From the laptop');
    await a.settle();
    expect(a.sync.state, SyncState.conflict);
    await a.sync.keepThisDevice();
    expect(a.sync.state, SyncState.synced);
    final copy = (await a.sync.olderCopies()).single;
    expect(copy.replaced, isTrue);
    expect(inspectBackup(await a.sync.readOlderCopy(copy)).parties, 1);
    expect(await a.sync.readOlderCopy(copy), contains('From the phone'));
  });

  test('the same books on both sides are not a clash', () async {
    final (a, remoteId) = await synced();
    // Another device already uploaded the change this one also has.
    server.offline = true;
    await a.addParty('Ravi');
    await a.settle();
    server.offline = false;
    await server.putBooks(remoteId, a.db);
    await a.sync.syncNow();
    expect(a.sync.state, SyncState.synced);
    expect(a.sync.linkFor(a.manager.current.id)!.version, 2);
    expect(server.companiesById[remoteId]!.info.version, 2);
  });

  test('another window that synced already is not a clash', () async {
    final (a, remoteId) = await synced();
    await otherDeviceAdds(remoteId, 'Meena');
    // The other window restored version 2 into the same database.
    final id = a.manager.current.id;
    await restoreFromPayload(a.db, server.companiesById[remoteId]!.data!);
    final link = a.sync.linkFor(id)!.copyWith(version: 2, hash: (await booksPayload(a.db)).hash);
    a.store.meta[SyncService.linksKey] = jsonEncode({id: link.toJson()});
    server.duringDownload = () async => fail('nothing to download');
    await a.sync.syncNow();
    expect(a.sync.state, SyncState.synced);
    server.duringDownload = null;
  });

  test('the theme and the last backup of a device never count as a change', () async {
    final (a, remoteId) = await synced();
    await SettingsRepo(a.db).setMany({themeKey: 'dark', lastBackupKey: '2026-12-01T10:00:00.000'});
    await a.settle();
    expect(server.companiesById[remoteId]!.info.version, 1);
    expect(utf8.decode(utf8.encode(await exportBackup(a.db))), isNot(contains(themeKey)));

    // Newer books don't touch them either, whatever they carry.
    final other = AppDatabase(NativeDatabase.memory());
    await SettingsRepo(other).setMany({'business.name': 'Shree Traders', themeKey: 'light'});
    final raw = utf8.encode(jsonEncode(await backupData(other, deviceSettings: true)));
    final c = server.companiesById[remoteId]!;
    server.companiesById[remoteId] = (
      owner: c.owner,
      info: RemoteCompany(id: remoteId, name: c.info.name, gstin: '', version: 2),
      data: Uint8List.fromList(gzip.encode(raw)),
    );
    await other.close();
    await a.sync.syncNow();
    expect(a.sync.state, SyncState.synced);
    expect((await SettingsRepo(a.db).all())[themeKey], 'dark');
  });

  test('updating the app does not look like a change to the books', () async {
    final (a, remoteId) = await synced();
    await SettingsRepo(a.db).set(themeKey, 'dark');
    // The fingerprint an earlier version kept: over the raw backup data.
    final old = sha256.convert(utf8.encode(jsonEncode(await backupData(a.db, deviceSettings: true)))).toString();
    final id = a.manager.current.id;
    a.store.meta[SyncService.linksKey] = jsonEncode({
      id: {'userId': a.sync.linkFor(id)!.userId, 'remoteId': remoteId, 'version': 1, 'hash': old},
    });
    a.sync.dispose();
    a.sync = SyncService(manager: a.manager, store: a.store, api: server, openDb: a.opener);
    await a.sync.init();
    await a.sync.syncNow();
    expect(a.sync.state, SyncState.synced);
    expect(server.companiesById[remoteId]!.info.version, 1);

    // So newer books still come down without a question.
    await otherDeviceAdds(remoteId, 'Meena');
    await a.sync.syncNow();
    expect(await a.parties(), ['Meena']);
  });

  test('changes made just before switching company still go up', () async {
    final (pc, _) = await twoCompanies();
    int version(String name) =>
        server.companiesById.values.firstWhere((c) => c.info.name == name).info.version;
    final second = named(pc, 'Second Co'), first = named(pc, 'First Co');
    final before = version('Second Co');

    server.offline = true;
    await pc.addParty('Just before leaving');
    await pc.manager.switchTo(first.id);
    await pc.sync.syncNow();
    expect(pc.sync.statusOf(second), CompanySync.waiting);
    expect(version('Second Co'), before);

    // It survives a restart, and goes up without opening the company.
    pc.sync.dispose();
    server.offline = false;
    pc.sync = SyncService(manager: pc.manager, store: pc.store, api: server, openDb: pc.opener);
    await pc.sync.init();
    await pc.sync.syncNow();
    expect(pc.manager.current.id, first.id);
    expect(version('Second Co'), before + 1);
    expect(pc.sync.statusOf(second), CompanySync.synced);

    // Left without changes: nothing to upload.
    await pc.manager.switchTo(second.id);
    await pc.sync.syncNow();
    await pc.manager.switchTo(first.id);
    await pc.sync.syncNow();
    expect(version('Second Co'), before + 1);
  });

  test('a refused upload is told, and a created company is not made twice', () async {
    final a = await device('a');
    await a.setUpBusiness('First Co');
    final first = a.manager.current;
    await a.manager.add();
    await a.setUpBusiness('Second Co');
    await a.sync.signUp(email: 'a@example.com', password: 'password123');

    server.refuse = () => throw ApiException(403, 'too_many_companies', 'This account already has the most companies.');
    await a.sync.upload([first]);
    expect(a.sync.notice, contains('First Co'));
    expect(a.sync.notice, contains('the most companies'));
    expect(a.sync.statusOf(first), CompanySync.notKept);
    await a.sync.dismissNotice();
    expect(a.sync.notice, isNull);

    // Created, but the books didn't get through.
    var calls = 0;
    server.refuse = () {
      if (++calls == 2) throw OfflineException('test');
    };
    await a.sync.upload([first]);
    expect(a.sync.statusOf(first), CompanySync.waiting, reason: 'not "Synced" while nothing is uploaded');
    expect(server.companiesById, hasLength(1));
    server.refuse = null;
    await a.sync.syncNow();
    expect(a.sync.statusOf(first), CompanySync.synced);
    expect(server.companiesById, hasLength(1));

    // The open one says so in its state.
    server.refuse = () => throw ApiException(403, 'too_many_companies', 'This account already has the most companies.');
    await a.sync.upload([a.manager.current]);
    expect(a.sync.refused, isTrue);
    expect(a.sync.message, contains('the most companies'));
  });

  test('an app older than the books on the server is told to update', () async {
    final (a, remoteId) = await synced();
    expect(server.companiesById[remoteId]!.info.format, booksFormat);
    expect(booksFormat, a.db.schemaVersion);
    await otherDeviceAdds(remoteId, 'From a newer app', format: booksFormat + 1);
    await a.sync.syncNow();
    expect(a.sync.refused, isTrue);
    expect(a.sync.message, contains('Update ApexBooks'));
    expect(await a.parties(), isEmpty, reason: 'books it may not understand are not taken');
  });

  test('a company listed on another device before its books arrive never uploads empty ones', () async {
    final (a, _) = await synced();
    await a.manager.add();
    server.refuse = null;
    var calls = 0;
    server.refuse = () {
      if (++calls == 2) throw OfflineException('test');
    };
    await a.setUpBusiness('Second Co');
    await a.addParty('Second Co customer');
    await a.settle();
    server.refuse = null;
    final phone = await device('phone');
    await phone.sync.signIn(email: 'a@example.com', password: 'password123');
    final second = named(phone, 'Second Co');
    expect(phone.sync.statusOf(second), CompanySync.inAccount);
    await phone.manager.switchTo(second.id);
    await phone.sync.syncNow();
    await a.sync.syncNow();
    await phone.sync.syncNow();
    expect(await a.parties(), ['Second Co customer']);
    expect(await phone.parties(), ['Second Co customer']);
  });

  test('a company deleted elsewhere stays here when it has changes of its own', () async {
    final (pc, phone) = await twoCompanies();
    await phone.manager.switchTo(named(phone, 'Second Co').id);
    await phone.sync.syncNow();
    server.offline = true;
    await phone.addParty('Typed on the phone');
    await phone.settle();
    server.offline = false;
    await pc.sync.deleteCompany(named(pc, 'Second Co').id);
    await phone.sync.syncNow(refreshList: true);
    expect(phone.manager.current.name, 'Second Co');
    expect(await phone.parties(), contains('Typed on the phone'));
    expect(phone.sync.statusOf(phone.manager.current), CompanySync.notKept);
    expect(phone.sync.notice, contains('on this device only'));
    expect(server.companiesById, hasLength(1));
  });

  test('books that can\'t be opened come back from the account', () async {
    final (a, _) = await synced();
    await a.addParty('Ravi');
    await a.settle();
    final before = a.manager.current.dbName;
    await a.sync.fetchBooks();
    expect(a.manager.current.dbName, isNot(before));
    expect(a.store.companies.single.dbName, a.manager.current.dbName);
    expect(await a.parties(), ['Ravi']);
    expect(a.sync.state, SyncState.synced);
  });

  test('signing in again vouches only for the account of these books', () async {
    final (a, _) = await synced();
    expect(a.sync.canConfirmAccount, isTrue);
    await expectLater(a.sync.confirmAccount('nope'), throwsA(isA<ApiException>()));
    await a.sync.confirmAccount('password123');
    await a.sync.signOut();
    // Somebody else's account on the same server doesn't open these books.
    server.users['a@example.com'] = (id: 'stranger', password: 'password123');
    await expectLater(a.sync.confirmAccount('password123'), throwsA(isA<ApiException>()));
    expect(a.sync.signedIn, isFalse);
  });

  test('offline changes wait and upload when the server is back', () async {
    final a = await device('a');
    await a.setUpBusiness('Shree Traders');
    await a.sync.signUp(email: 'a@example.com', password: 'password123');
    await a.sync.upload(a.sync.uploadOffer);
    await a.settle();
    server.offline = true;
    await a.addParty('Typed offline');
    await a.settle();
    expect(a.sync.state, SyncState.offline);
    server.offline = false;
    await a.sync.syncNow();
    expect(a.sync.state, SyncState.synced);
    expect(server.companiesById.values.single.info.version, 2);
  });

  test('a dead sign-in signs out and asks to sign in again', () async {
    final a = await device('a');
    await a.setUpBusiness('Shree Traders');
    await a.sync.signUp(email: 'a@example.com', password: 'password123');
    server.tokens.clear();
    await a.sync.syncNow(refreshList: true);
    expect(a.sync.signedIn, isFalse);
    expect(a.sync.state, SyncState.signedOut);
    expect(a.sync.message, contains('Sign in again'));
    expect(a.sync.email, 'a@example.com');
  });

  test('signing in survives a restart, and signing out keeps the books', () async {
    final a = await device('a');
    await a.setUpBusiness('Shree Traders');
    await a.addParty('Ravi Kumar');
    await a.sync.signUp(email: 'a@example.com', password: 'password123');
    await a.sync.upload(a.sync.uploadOffer);
    await a.settle();
    a.sync.dispose();

    final again = SyncService(manager: a.manager, store: a.store, api: server, openDb: a.opener);
    a.sync = again; // stopped in tearDown
    await again.init();
    await again.syncNow();
    expect(again.signedIn, isTrue);
    expect(again.state, SyncState.synced);
    await again.signOut();
    expect(again.signedIn, isFalse);
    expect(await a.parties(), ['Ravi Kumar']);
  });

  test('wrong password is reported, not thrown away', () async {
    final a = await device('a');
    await a.sync.signUp(email: 'a@example.com', password: 'password123');
    await a.sync.signOut();
    await expectLater(
      a.sync.signIn(email: 'a@example.com', password: 'nope'),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', contains("don't match"))),
    );
    expect(a.sync.signedIn, isFalse);
  });

  test('changing the password signs out the other devices only', () async {
    final a = await device('a');
    await a.sync.signUp(email: 'a@example.com', password: 'password123');
    final b = await device('b');
    await b.sync.signIn(email: 'a@example.com', password: 'password123');

    await expectLater(
      a.sync.changePassword(current: 'wrong-one', password: 'new-password-1'),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 403)),
    );
    expect(a.sync.signedIn, isTrue, reason: 'a wrong current password is not a dead sign-in');

    expect(await a.sync.changePassword(current: 'password123', password: 'new-password-1'), 1);
    expect(a.sync.signedIn, isTrue);

    // The other device finds out on its next sync and asks to sign in again.
    await b.sync.syncNow(refreshList: true);
    expect(b.sync.signedIn, isFalse);
    expect(b.sync.message, contains('signed out'));
    await expectLater(b.sync.signIn(email: 'a@example.com', password: 'password123'), throwsA(isA<ApiException>()));
    await b.sync.signIn(email: 'a@example.com', password: 'new-password-1');
    expect(b.sync.signedIn, isTrue);
  });

  test('signing out other devices keeps this one', () async {
    final a = await device('a');
    await a.sync.signUp(email: 'a@example.com', password: 'password123');
    final b = await device('b');
    await b.sync.signIn(email: 'a@example.com', password: 'password123');
    expect(await b.sync.signOutOtherDevices(), 1);
    await a.sync.syncNow(refreshList: true);
    expect(a.sync.signedIn, isFalse);
    expect(b.sync.signedIn, isTrue);
  });
}

Future<void> restoreFromPayload(AppDatabase db, Uint8List data) => restoreBackup(db, booksFromPayload(data));
