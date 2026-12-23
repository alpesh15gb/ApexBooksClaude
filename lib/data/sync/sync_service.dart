import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../backup.dart';
import '../business.dart';
import '../companies.dart';
import '../db.dart';
import 'sync_api.dart';

/// How the open company's books stand against the server.
enum SyncState {
  /// No account on this device: books stay on this device only.
  signedOut,

  /// Signed in, but the open company isn't kept on the server.
  localOnly,
  syncing,
  synced,

  /// The server couldn't be reached; changes wait on this device.
  offline,

  /// Both this device and another one changed the books.
  conflict,
  error,
}

/// The signed-in account, kept on this device.
class SyncAccount {
  const SyncAccount({required this.token, required this.user});
  final String token;
  final SyncUser user;

  Map<String, dynamic> toJson() => {'token': token, 'user': user.toJson()};
  factory SyncAccount.fromJson(Map<String, dynamic> j) =>
      SyncAccount(token: j['token'] as String, user: SyncUser.fromJson(j['user'] as Map<String, dynamic>));
}

/// Ties a company on this device to its copy on the server.
@immutable
class SyncLink {
  const SyncLink({required this.userId, this.remoteId, this.version = 0, this.hash});

  /// The account the company belongs to.
  final String userId;

  /// The server's id for the company; null until it is first uploaded.
  final String? remoteId;

  /// The server version these books were last in step with.
  final int version;

  /// Fingerprint of the books at that version, to tell whether they have
  /// changed here since.
  final String? hash;

  SyncLink copyWith({String? remoteId, int? version, String? hash}) => SyncLink(
    userId: userId,
    remoteId: remoteId ?? this.remoteId,
    version: version ?? this.version,
    hash: hash ?? this.hash,
  );

  Map<String, dynamic> toJson() => {'userId': userId, 'remoteId': remoteId, 'version': version, 'hash': hash};
  factory SyncLink.fromJson(Map<String, dynamic> j) => SyncLink(
    userId: j['userId'] as String,
    remoteId: j['remoteId'] as String?,
    version: (j['version'] as num?)?.toInt() ?? 0,
    hash: j['hash'] as String?,
  );
}

/// The books as uploaded: the backup's data, compressed, and its
/// fingerprint.
class BooksPayload {
  BooksPayload(this.data, this.hash);
  final Uint8List data;
  final String hash;
}

/// Packs the books on another core where there is one, so the screen doesn't
/// stop while typing on a phone with years of invoices.
Future<BooksPayload> booksPayload(AppDatabase db) async {
  final books = await backupData(db);
  // Starting another core costs more than packing a small set of books.
  final rows = books.values.whereType<List<dynamic>>().fold(0, (n, l) => n + l.length);
  return rows < 1000 ? _pack(books) : compute(_pack, books);
}

BooksPayload _pack(Map<String, dynamic> books) {
  final raw = utf8.encode(jsonEncode(books));
  return BooksPayload(Uint8List.fromList(GZipEncoder().encodeBytes(raw)), sha256.convert(raw).toString());
}

String booksFromPayload(Uint8List data) => utf8.decode(GZipDecoder().decodeBytes(data));

/// Keeps each company's books in step with the user's account on the
/// ApexBooks server.
///
/// The books stay on the device and work offline. Whenever they change,
/// the whole set (the same data as a backup) is uploaded a few seconds
/// later; when another device has uploaded newer books, they are downloaded
/// in their place. If both changed, the user picks which to keep, and the
/// other copy is parked on the server, so nothing is thrown away.
class SyncService extends ChangeNotifier {
  SyncService({
    required this.manager,
    required this.store,
    required this.api,
    required this.openDb,
    this.debounce = const Duration(seconds: 3),
    this.pollEvery = const Duration(seconds: 45),
  });

  final CompanyManager manager;
  final CompanyStore store;
  final SyncApi api;

  /// Opens a company that isn't the open one (to upload it).
  final CompanyDbOpener openDb;
  final Duration debounce;
  final Duration pollEvery;

  static const accountKey = 'sync.account';
  static const linksKey = 'sync.links';
  static const lastEmailKey = 'sync.lastEmail';
  static const dismissedKey = 'sync.dismissedUpload';
  static const pendingDeletesKey = 'sync.pendingDeletes';

  SyncAccount? _account;
  Map<String, SyncLink> _links = {};
  Set<String> _dismissed = {};

  /// Companies deleted on this device while the server couldn't be reached:
  /// server id -> account. They are deleted there at the next sync.
  Map<String, String> _pendingDeletes = {};
  String? _lastEmail;
  SyncState _state = SyncState.signedOut;
  String? _message;
  DateTime? _lastSynced;
  bool _disposed = false;

  // The open company's database and its change feed.
  String? _attachedId;
  StreamSubscription<void>? _changes;
  bool _applying = false;
  bool _hashStale = true;
  String? _cachedHash;
  Set<String> _knownIds = {};

  Timer? _pushTimer;
  Timer? _poll;
  bool _again = false;

  SyncAccount? get account => _account;
  bool get signedIn => _account != null;
  String? get email => _account?.user.email ?? _lastEmail;
  SyncState get state => _state;

  /// Something to tell the user about [state], if anything.
  String? get message => _message;
  DateTime? get lastSynced => _lastSynced;
  SyncLink? linkFor(String companyId) => _links[companyId];

  /// Whether [c] is kept on the server under the signed-in account.
  bool isSynced(Company c) {
    final l = _links[c.id];
    return l != null && l.userId == _account?.user.id;
  }

  /// Companies on this device that aren't on the server yet and could be
  /// uploaded to the signed-in account.
  List<Company> get uploadable => !signedIn
      ? const []
      : [
          for (final c in manager.companies)
            if (_links[c.id] == null && c.name.trim().isNotEmpty) c,
        ];

  /// [uploadable] minus those the user said not now to.
  List<Company> get uploadOffer => [
    for (final c in uploadable)
      if (!_dismissed.contains(c.id)) c,
  ];

  Future<void> init() async {
    _account = _decode(await store.getMeta(accountKey), SyncAccount.fromJson);
    _lastEmail = await store.getMeta(lastEmailKey);
    final links = await store.getMeta(linksKey);
    if (links != null) {
      try {
        _links = {
          for (final e in (jsonDecode(links) as Map<String, dynamic>).entries)
            e.key: SyncLink.fromJson(e.value as Map<String, dynamic>),
        };
      } catch (_) {}
    }
    _dismissed = {...?((jsonDecode(await store.getMeta(dismissedKey) ?? '[]') as List?)?.cast<String>())};
    try {
      _pendingDeletes = (jsonDecode(await store.getMeta(pendingDeletesKey) ?? '{}') as Map<String, dynamic>)
          .cast<String, String>();
    } catch (_) {}
    _knownIds = {for (final c in manager.companies) c.id};
    manager.addListener(_onCompanies);
    _attach();
    if (signedIn) {
      _state = SyncState.syncing;
      _startPolling();
      unawaited(syncNow(refreshList: true));
    }
  }

  T? _decode<T>(String? s, T Function(Map<String, dynamic>) f) {
    if (s == null) return null;
    try {
      return f(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------- account

  Future<ServerConfig> serverConfig() => api.config();

  Future<void> signIn({required String email, required String password}) async =>
      _signedIn(await api.signIn(email: email.trim(), password: password));

  Future<void> signUp({required String email, required String password, String name = '', String code = ''}) async =>
      _signedIn(await api.signUp(email: email.trim(), password: password, name: name.trim(), code: code.trim()));

  Future<void> _signedIn(SignInResult r) async {
    _account = SyncAccount(token: r.token, user: r.user);
    _lastEmail = r.user.email;
    await store.setMeta(accountKey, jsonEncode(_account!.toJson()));
    await store.setMeta(lastEmailKey, r.user.email);
    _message = null;
    _set(SyncState.syncing);
    _startPolling();
    await syncNow(refreshList: true);
  }

  /// Signs out on this device. The books stay here; they stop syncing until
  /// the same account signs in again.
  Future<void> signOut() async {
    final a = _account;
    _account = null;
    _poll?.cancel();
    _pushTimer?.cancel();
    await store.setMeta(accountKey, null);
    _message = null;
    _set(SyncState.signedOut);
    if (a != null) {
      try {
        await api.signOut(a.token);
      } catch (_) {}
    }
  }

  /// Sets a new password. Every other device is signed out; this one stays
  /// signed in. Returns how many other sign-ins ended.
  Future<int> changePassword({required String current, required String password}) =>
      _withAccount((a) => api.changePassword(a.token, current: current, password: password));

  /// Signs this account out on every other browser and device.
  Future<int> signOutOtherDevices() => _withAccount((a) => api.signOutOthers(a.token));

  Future<T> _withAccount<T>(Future<T> Function(SyncAccount a) call) async {
    final a = _account;
    if (a == null) throw ApiException(401, 'signed_out', 'Please sign in first.');
    try {
      return await call(a);
    } on ApiException catch (e) {
      if (e.status == 401 && identical(_account, a)) await _expired();
      rethrow;
    }
  }

  Future<void> _expired() async {
    _account = null;
    _poll?.cancel();
    _pushTimer?.cancel();
    await store.setMeta(accountKey, null);
    _message = 'You were signed out. Sign in again to keep your books in sync.';
    _set(SyncState.signedOut);
  }

  // --------------------------------------------------------------- companies

  /// Uploads companies from this device to the account. The open company
  /// uploads through the normal sync; others are opened one at a time.
  Future<void> upload(List<Company> companies) async {
    final a = _account;
    if (a == null) return;
    for (final c in companies) {
      if (_links[c.id] != null) continue;
      _links[c.id] = SyncLink(userId: a.user.id);
      await _saveLinks();
      if (c.id == manager.current.id) continue;
      final db = openDb(c);
      try {
        final remote = await api.createCompany(a.token, name: c.name, gstin: c.gstin);
        final p = await booksPayload(db);
        final r = await api.upload(a.token, remote.id, base: 0, data: p.data, name: c.name, gstin: c.gstin);
        _links[c.id] = _links[c.id]!.copyWith(remoteId: remote.id, version: r.company?.version ?? 0, hash: p.hash);
        await _saveLinks();
      } on OfflineException {
        // Linked, so it uploads when it is next opened.
        _set(SyncState.offline);
      } finally {
        await db.close();
      }
    }
    notifyListeners();
    await syncNow();
  }

  /// Stops offering to upload [only], or every company not uploaded yet.
  Future<void> dismissUploadOffer({Company? only}) async {
    _dismissed = {..._dismissed, if (only != null) only.id else for (final c in uploadable) c.id};
    await store.setMeta(dismissedKey, jsonEncode(_dismissed.toList()));
    notifyListeners();
  }

  /// Renames a company on this device and, when it is kept on the server,
  /// for the account's other devices too.
  Future<void> renameCompany(String id, String name) async {
    final a = _account;
    final link = _links[id];
    final onServer = a != null && link != null && link.userId == a.user.id && link.remoteId != null;
    // The open company's change is uploaded by the normal sync.
    if (id == manager.current.id || !onServer) return manager.rename(id, name);
    await _exclusive(() async {
      final company = manager.companies.firstWhere((c) => c.id == id);
      final db = openDb(company);
      var renamed = false;
      try {
        var l = _links[id]!;
        final remote = await api.company(a.token, l.remoteId!);
        final changedHere = (await booksPayload(db)).hash != l.hash;
        // Bring the books up to date first, so renaming doesn't send old books.
        if (remote.version > l.version && (!changedHere || l.version == 0)) {
          final got = await api.download(a.token, l.remoteId!);
          if (got != null) {
            await restoreBackup(db, booksFromPayload(got.$2));
            l = l.copyWith(version: got.$1, hash: (await booksPayload(db)).hash);
            _links[id] = l;
            await _saveLinks();
          }
        }
        await manager.rename(id, name, db: db);
        renamed = true;
        if (l.version >= remote.version && l.hash != null) {
          final p = await booksPayload(db);
          final listed = manager.companies.firstWhere((c) => c.id == id);
          final r = await api.upload(a.token, l.remoteId!, base: l.version, data: p.data, name: listed.name, gstin: listed.gstin);
          if (r.company != null) {
            _links[id] = l.copyWith(version: r.company!.version, hash: p.hash);
            await _saveLinks();
          }
        }
      } on OfflineException {
        // Renamed here; the new name goes up when the company is next opened.
        if (!renamed) await manager.rename(id, name, db: db);
      } finally {
        await db.close();
      }
    });
  }

  /// Deletes a company from this device and, when it is kept on the
  /// server, from the account, so it is removed from the account's other
  /// devices too. The last company can't be deleted.
  Future<void> deleteCompany(String id) async {
    if (manager.companies.length < 2) throw StateError("The last company can't be deleted.");
    await _exclusive(() async {
      final a = _account;
      final link = _links[id];
      final remoteId = a != null && link?.userId == a.user.id ? link?.remoteId : null;
      if (remoteId != null) {
        try {
          await api.deleteCompany(a!.token, remoteId);
        } on OfflineException {
          await _queueDelete(remoteId, a!.user.id);
        } on ApiException catch (e) {
          if (e.signedOut) {
            await _queueDelete(remoteId, a!.user.id);
            await _expired();
          } else if (e.code == 'not_found') {
            throw ApiException(e.status, e.code, 'The ApexBooks server needs an update before it can delete companies.');
          } else if (e.code != 'no_company') {
            rethrow;
          }
        }
      }
      _links.remove(id);
      await _saveLinks();
      await manager.remove(id);
    });
  }

  Future<void> _queueDelete(String remoteId, String userId) async {
    _pendingDeletes = {..._pendingDeletes, remoteId: userId};
    await store.setMeta(pendingDeletesKey, jsonEncode(_pendingDeletes));
  }

  /// Deletes on the server what was deleted here while offline.
  Future<void> _sendPendingDeletes(SyncAccount a) async {
    final mine = [for (final e in _pendingDeletes.entries) if (e.value == a.user.id) e.key];
    if (mine.isEmpty) return;
    for (final rid in mine) {
      try {
        await api.deleteCompany(a.token, rid);
      } on ApiException catch (e) {
        // An older server that can't delete yet: try again later.
        if (e.code == 'not_found') return;
        if (e.code != 'no_company') rethrow;
      }
      _pendingDeletes = {..._pendingDeletes}..remove(rid);
      await store.setMeta(pendingDeletesKey, jsonEncode(_pendingDeletes));
    }
  }

  /// Runs [act] while no sync is running, and keeps syncs out until it ends.
  Future<void> _exclusive(Future<void> Function() act) async {
    while (_run != null) {
      await _run;
    }
    final done = Completer<void>();
    _run = done.future;
    try {
      await act();
    } finally {
      _run = null;
      done.complete();
    }
    // Catch up on syncs asked for meanwhile (for example by a switch).
    final again = _again;
    final refresh = _refreshAgain;
    _again = false;
    _refreshAgain = false;
    if (again && signedIn) unawaited(syncNow(refreshList: refresh));
  }

  void _onCompanies() {
    final ids = {for (final c in manager.companies) c.id};
    // A company added on this device while signed in is kept on the server
    // too, once it is set up.
    final a = _account;
    if (a != null) {
      for (final id in ids.difference(_knownIds)) {
        _links.putIfAbsent(id, () => SyncLink(userId: a.user.id));
      }
    }
    _knownIds = ids;
    final gone = _links.keys.where((id) => !ids.contains(id)).toList();
    for (final id in gone) {
      _links.remove(id);
    }
    unawaited(_saveLinks());
    if (manager.current.id != _attachedId) {
      _attach();
      unawaited(syncNow());
    } else {
      notifyListeners();
    }
  }

  void _attach() {
    _changes?.cancel();
    _attachedId = manager.current.id;
    _hashStale = true;
    _cachedHash = null;
    _packed = null;
    _changes = manager.db.tableUpdates().listen((_) {
      _hashStale = true;
      if (!_applying) _schedulePush();
    });
  }

  void _schedulePush() {
    if (!signedIn || _links[manager.current.id] == null) return;
    _pushTimer?.cancel();
    _pushTimer = Timer(debounce, () => unawaited(syncNow()));
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(pollEvery, (_) => unawaited(syncNow(refreshList: true)));
  }

  Future<void> _saveLinks() =>
      store.setMeta(linksKey, jsonEncode({for (final e in _links.entries) e.key: e.value.toJson()}));

  // -------------------------------------------------------------------- sync

  /// Brings the open company in step with the server now. With
  /// [refreshList], also picks up companies added on other devices.
  Future<void> syncNow({bool refreshList = false}) {
    final running = _run;
    if (running != null) {
      _again = true;
      _refreshAgain = _refreshAgain || refreshList;
      return running;
    }
    final run = _loop(refreshList);
    _run = run;
    return run.whenComplete(() {
      if (identical(_run, run)) _run = null;
    });
  }

  Future<void> _loop(bool refreshList) async {
    var refresh = refreshList;
    do {
      _again = false;
      if (_disposed || !signedIn) break;
      await _cycle(refresh);
      refresh = _refreshAgain;
      _refreshAgain = false;
    } while (_again);
  }

  Future<void>? _run;
  bool _refreshAgain = false;

  Future<void> _cycle(bool refreshList) async {
    final a = _account!;
    try {
      if (refreshList) await _refreshCompanies(a);
      await _syncOpenCompany(a);
    } on OfflineException {
      _message = null;
      _set(SyncState.offline);
    } on ApiException catch (e) {
      if (e.signedOut) {
        await _expired();
      } else if (e.code == 'no_company' && !refreshList) {
        // Probably deleted on another device: look at the list again.
        _again = true;
        _refreshAgain = true;
      } else {
        _message = e.message;
        _set(SyncState.error);
      }
    } catch (e) {
      debugPrint('Sync failed: $e');
      _message = 'Sync stopped because of an error. It will try again shortly.';
      _set(SyncState.error);
    }
  }

  /// Lists the account's companies on this device and links a fresh
  /// device's empty first company to the first of them.
  Future<void> _refreshCompanies(SyncAccount a) async {
    await _sendPendingDeletes(a);
    final list = await api.companies(a.token);
    final remote = [
      for (final r in list.companies)
        if (!_pendingDeletes.containsKey(r.id)) r,
    ];
    var changed = false;

    // Companies deleted on another device are deleted here too, unless it
    // is the only company left, which stays here without syncing.
    for (final e in _links.entries.toList()) {
      final rid = e.value.remoteId;
      if (e.value.userId != a.user.id || rid == null || !list.deleted.contains(rid)) continue;
      _links.remove(e.key);
      changed = true;
      if (manager.companies.length > 1 && manager.companies.any((c) => c.id == e.key)) {
        _knownIds.remove(e.key);
        await _saveLinks();
        await manager.remove(e.key);
      }
    }

    final byRemote = {
      for (final e in _links.entries)
        if (e.value.remoteId != null) e.value.remoteId!: e.key,
    };
    final remoteIds = {for (final r in remote) r.id};

    // Companies deleted on the server stop syncing; their books stay here.
    for (final e in _links.entries.toList()) {
      final rid = e.value.remoteId;
      if (e.value.userId == a.user.id && rid != null && !remoteIds.contains(rid)) {
        _links.remove(e.key);
        changed = true;
      }
    }

    for (final r in remote) {
      final localId = byRemote[r.id];
      if (localId != null) {
        if (localId != manager.current.id && r.name.isNotEmpty) {
          await manager.updateListing(localId, name: r.name, gstin: r.gstin);
        }
        continue;
      }
      final cur = manager.current;
      if (_links[cur.id] == null && cur.name.trim().isEmpty) {
        // A device that hasn't been set up yet: its empty books become
        // this company's.
        _links[cur.id] = SyncLink(userId: a.user.id, remoteId: r.id);
        _knownIds.add(cur.id);
        await manager.updateListing(cur.id, name: r.name, gstin: r.gstin);
      } else {
        final added = await _addListed(r);
        _links[added.id] = SyncLink(userId: a.user.id, remoteId: r.id);
      }
      changed = true;
    }

    // Signed in before setting up: the company being set up goes to the
    // account once it has a name.
    final cur = manager.current;
    if (_links[cur.id] == null && cur.name.trim().isEmpty) {
      _links[cur.id] = SyncLink(userId: a.user.id);
      changed = true;
    }
    if (changed) {
      await _saveLinks();
      notifyListeners();
    }
  }

  Future<Company> _addListed(RemoteCompany r) async {
    // Added by sync, not by the user: don't treat it as a new local company.
    final before = {for (final c in manager.companies) c.id};
    final c = await manager.addListed(name: r.name, gstin: r.gstin);
    _knownIds = {...before, c.id};
    return c;
  }

  /// The books as last packed, so finding out that they changed and then
  /// uploading them does the work once.
  BooksPayload? _packed;

  Future<String> _localHash(AppDatabase db) async {
    if (!_hashStale && _cachedHash != null) return _cachedHash!;
    _hashStale = false;
    final p = await booksPayload(db);
    _cachedHash = p.hash;
    _packed = p;
    return p.hash;
  }

  Future<void> _syncOpenCompany(SyncAccount a) async {
    final company = manager.current;
    final db = manager.db;
    var link = _links[company.id];
    if (link == null || link.userId != a.user.id) {
      _message = null;
      _set(SyncState.localOnly);
      return;
    }
    bool setUp() => manager.current.name.trim().isNotEmpty;

    if (link.remoteId == null) {
      if (!setUp()) return _done();
      _set(SyncState.syncing);
      final remote = await api.createCompany(a.token, name: manager.current.name, gstin: manager.current.gstin);
      link = link.copyWith(remoteId: remote.id, version: 0);
      _links[company.id] = link;
      await _saveLinks();
    }

    final remote = await api.company(a.token, link.remoteId!);
    if (!_stillOpen(company)) return;
    if (company.name.trim().isEmpty && remote.name.isNotEmpty) {
      await manager.updateListing(company.id, name: remote.name, gstin: remote.gstin);
    }
    final localChanged = await _localHash(db) != link.hash;
    final remoteChanged = remote.version > link.version;

    if (remoteChanged && (!localChanged || link.version == 0)) {
      _set(SyncState.syncing);
      await _pull(a, company, db);
    } else if (remoteChanged) {
      _message = remote.updatedBy.isEmpty
          ? 'These books were changed on another device while this one had changes of its own.'
          : 'These books were changed on another device (${remote.updatedBy}) while this one had changes of its own.';
      _set(SyncState.conflict);
      return;
    } else if (localChanged && setUp()) {
      _set(SyncState.syncing);
      if (!await _push(a, company, db, force: false)) return;
    }
    _done();
  }

  void _done() {
    _message = null;
    _packed = null;
    _lastSynced = DateTime.now();
    _set(SyncState.synced);
  }

  bool _stillOpen(Company c) => manager.current.id == c.id && !_disposed;

  Future<void> _pull(SyncAccount a, Company company, AppDatabase db) async {
    final link = _links[company.id]!;
    final got = await api.download(a.token, link.remoteId!);
    if (got == null || !_stillOpen(company)) return;
    final (version, data) = got;
    final books = booksFromPayload(data);
    _applying = true;
    try {
      await restoreBackup(db, books);
      // Let the change feed report the restore before listening again.
      await Future<void>.delayed(const Duration(milliseconds: 20));
    } finally {
      _applying = false;
    }
    _hashStale = true;
    final hash = await _localHash(db);
    _links[company.id] = link.copyWith(version: version, hash: hash);
    await _saveLinks();
    // The name may have changed on the other device.
    if (_stillOpen(company)) await manager.syncProfile(await SettingsRepo(db).business());
  }

  /// Uploads the open books. False when another device uploaded first.
  Future<bool> _push(SyncAccount a, Company company, AppDatabase db, {required bool force}) async {
    final link = _links[company.id]!;
    final ready = _hashStale ? null : _packed;
    _hashStale = false;
    final p = ready ?? await booksPayload(db);
    _packed = null;
    _cachedHash = p.hash;
    final listed = manager.companies.firstWhere((c) => c.id == company.id, orElse: () => company);
    final r = await api.upload(
      a.token,
      link.remoteId!,
      base: link.version,
      data: p.data,
      name: listed.name,
      gstin: listed.gstin,
      force: force,
    );
    if (r.clashVersion != null) {
      _message = 'These books were changed on another device while this one had changes of its own.';
      _set(SyncState.conflict);
      return false;
    }
    _links[company.id] = link.copyWith(version: r.company!.version, hash: p.hash);
    await _saveLinks();
    return true;
  }

  /// Settles a clash by keeping this device's books; the other device's
  /// stay on the server as an older version.
  Future<void> keepThisDevice() => _resolve((a, company, db) async {
    await _push(a, company, db, force: true);
  });

  /// Settles a clash by taking the server's books; this device's are first
  /// parked on the server, so they aren't lost.
  Future<void> useServerBooks() => _resolve((a, company, db) async {
    final link = _links[company.id]!;
    final p = await booksPayload(db);
    await api.uploadConflictCopy(a.token, link.remoteId!, p.data);
    await _pull(a, company, db);
  });

  Future<void> _resolve(Future<void> Function(SyncAccount, Company, AppDatabase) act) async {
    final a = _account;
    if (a == null || _links[manager.current.id]?.remoteId == null) return;
    while (_run != null) {
      await _run;
    }
    final done = Completer<void>();
    _run = done.future;
    try {
      _set(SyncState.syncing);
      await act(a, manager.current, manager.db);
      if (_state != SyncState.conflict) _done();
    } on OfflineException {
      _message = "Couldn't reach the server, so nothing changed. Try again when you're online.";
      _set(SyncState.conflict);
    } on ApiException catch (e) {
      if (e.signedOut) {
        await _expired();
      } else {
        _message = e.message;
        _set(SyncState.conflict);
      }
    } finally {
      _run = null;
      done.complete();
    }
  }

  void _set(SyncState s) {
    _state = s;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    manager.removeListener(_onCompanies);
    _changes?.cancel();
    _pushTimer?.cancel();
    _poll?.cancel();
    super.dispose();
  }
}
