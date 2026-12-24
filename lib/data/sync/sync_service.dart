import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../backup.dart';
import '../books_diff.dart';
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
  const SyncLink({
    required this.userId,
    this.remoteId,
    this.version = 0,
    this.hash,
    this.hashKind = currentHashKind,
    this.waiting = false,
  });

  /// How [hash] is worked out now. Kind 1 counted the settings of the device
  /// and depended on how it writes numbers.
  static const currentHashKind = 2;

  /// The account the company belongs to.
  final String userId;

  /// The server's id for the company; null until it is first uploaded.
  final String? remoteId;

  /// The server version these books were last in step with.
  final int version;

  /// Fingerprint of the books at that version, to tell whether they have
  /// changed here since.
  final String? hash;
  final int hashKind;

  /// These books have changes that must still go to the server. Kept for the
  /// companies that aren't open; for the open one it is worked out.
  final bool waiting;

  SyncLink copyWith({String? remoteId, int? version, String? hash, bool? waiting}) => SyncLink(
    userId: userId,
    remoteId: remoteId ?? this.remoteId,
    version: version ?? this.version,
    hash: hash ?? this.hash,
    hashKind: hash == null ? hashKind : currentHashKind,
    waiting: waiting ?? this.waiting,
  );

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'remoteId': remoteId,
    'version': version,
    'hash': hash,
    'hashKind': hashKind,
    if (waiting) 'waiting': true,
  };
  factory SyncLink.fromJson(Map<String, dynamic> j) => SyncLink(
    userId: j['userId'] as String,
    remoteId: j['remoteId'] as String?,
    version: (j['version'] as num?)?.toInt() ?? 0,
    hash: j['hash'] as String?,
    hashKind: (j['hashKind'] as num?)?.toInt() ?? 1,
    waiting: j['waiting'] == true,
  );
}

/// Where one company's books are, for the list of companies.
enum CompanySync {
  /// Only on this device.
  notKept,
  otherAccount,

  /// Has changes the server doesn't have yet.
  waiting,

  /// In the account, but never opened on this device.
  inAccount,
  synced,
}

/// The books changed on this device and on another one. [diff] says how.
class BooksConflict {
  const BooksConflict({
    required this.companyId,
    required this.version,
    required this.localHash,
    required this.updatedBy,
    required this.diff,
    required this.serverData,
    required this.serverFormat,
  });
  final String companyId;

  /// The server's version when the two were compared.
  final int version;
  final String localHash;

  /// The other device, e.g. "Android"; empty when not known.
  final String updatedBy;
  final BooksDiff diff;
  final Uint8List serverData;
  final int serverFormat;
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
  final raw = utf8.encode(jsonEncode(canonicalBooks(books)));
  return BooksPayload(Uint8List.fromList(GZipEncoder().encodeBytes(raw)), sha256.convert(raw).toString());
}

/// The fingerprint as earlier versions of the app worked it out.
Future<String> _oldHash(AppDatabase db) async =>
    sha256.convert(utf8.encode(jsonEncode(await backupData(db, deviceSettings: true)))).toString();

/// The fingerprint of the server's copy, and how it differs from [here].
(String, BooksDiff) _compareWithServer((Map<String, dynamic>, Uint8List) copies) {
  final there = canonicalBooks(jsonDecode(booksFromPayload(copies.$2)) as Map<String, dynamic>);
  final hash = sha256.convert(utf8.encode(jsonEncode(there))).toString();
  return (hash, compareBooks(copies.$1, there));
}

/// Whether there is anything in [db] worth keeping.
Future<bool> hasBooks(AppDatabase db) async {
  final data = await backupData(db);
  return const ['parties', 'items', 'txns'].any((k) => (data[k] as List).isNotEmpty) || await _isSetUp(db);
}

Future<bool> _isSetUp(AppDatabase db) async => (await SettingsRepo(db).business()).name.trim().isNotEmpty;

/// The books changed on this device while newer ones were on their way.
class _BooksChanged implements Exception {
  const _BooksChanged();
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
  static const noticesKey = 'sync.notices';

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
  AppDatabase? _attachedDb;
  StreamSubscription<void>? _changes;
  bool _applying = false;
  bool _hashStale = true;
  String? _cachedHash;
  Set<String> _knownIds = {};

  /// The open company has changes the server doesn't have.
  bool _dirty = false;

  BooksConflict? _conflict;
  List<String> _notices = [];

  /// Closed companies whose upload was refused. They are not tried again
  /// until they have been opened or the app restarts.
  final _held = <String>{};

  Timer? _pushTimer;
  Timer? _poll;
  bool _again = false;

  SyncAccount? get account => _account;
  bool get signedIn => _account != null;
  String? get email => _account?.user.email ?? _lastEmail;
  SyncState get state => _state;

  /// The server turned the open company's books down, for a reason that is
  /// in [message] and won't pass by itself.
  bool get refused => _state == SyncState.error && _refused;
  bool _refused = false;

  /// Something to tell the user about [state], if anything.
  String? get message => _message;
  DateTime? get lastSynced => _lastSynced;
  SyncLink? linkFor(String companyId) => _links[companyId];

  /// What the two copies hold while [state] is [SyncState.conflict].
  BooksConflict? get conflict => _state == SyncState.conflict ? _conflict : null;

  /// Something that happened to a company, to tell the user once.
  String? get notice => _notices.firstOrNull;

  Future<void> dismissNotice() async {
    if (_notices.isEmpty) return;
    _notices = _notices.sublist(1);
    notifyListeners();
    await store.setMeta(noticesKey, _notices.isEmpty ? null : jsonEncode(_notices));
  }

  Future<void> _notify(String text) async {
    _notices = [..._notices, text];
    if (!_disposed) notifyListeners();
    await store.setMeta(noticesKey, jsonEncode(_notices));
  }

  /// Whether replacing or deleting [c]'s books reaches the account's other
  /// devices.
  bool isOnServer(Company c) {
    final l = _links[c.id];
    return l != null && l.userId == _account?.user.id && l.remoteId != null;
  }

  CompanySync statusOf(Company c) {
    final l = _links[c.id];
    if (l == null) return CompanySync.notKept;
    if (l.userId != _account?.user.id) return CompanySync.otherAccount;
    if (l.waiting || (c.id == manager.current.id && _dirty)) return CompanySync.waiting;
    if (l.version > 0) return CompanySync.synced;
    return l.remoteId == null ? CompanySync.waiting : CompanySync.inAccount;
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
    _links = _decodeLinks(links);
    for (final e in _links.entries.toList()) {
      // Earlier versions didn't note changes made just before switching
      // company: look at those books once.
      if (e.value.hashKind < SyncLink.currentHashKind && e.value.hash != null && e.key != manager.current.id) {
        _links[e.key] = e.value.copyWith(waiting: true);
      }
    }
    _notices = [...?((jsonDecode(await store.getMeta(noticesKey) ?? '[]') as List?)?.cast<String>())];
    _dismissed = {...?((jsonDecode(await store.getMeta(dismissedKey) ?? '[]') as List?)?.cast<String>())};
    try {
      _pendingDeletes = (jsonDecode(await store.getMeta(pendingDeletesKey) ?? '{}') as Map<String, dynamic>)
          .cast<String, String>();
    } catch (_) {}
    _knownIds = {for (final c in manager.companies) c.id};
    manager
      ..addListener(_onCompanies)
      ..leaving = _leaving
      ..left = () {
        if (signedIn && !_disposed) unawaited(syncNow());
      };
    _attach();
    if (signedIn) {
      _state = SyncState.syncing;
      _startPolling();
      unawaited(syncNow(refreshList: true));
    }
  }

  Map<String, SyncLink> _decodeLinks(String? s) {
    try {
      return {
        for (final e in (jsonDecode(s ?? '{}') as Map<String, dynamic>).entries)
          e.key: SyncLink.fromJson(e.value as Map<String, dynamic>),
      };
    } catch (_) {
      return {};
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

  /// Adds companies on this device to the account. The next sync uploads
  /// them, or a later one when the server can't be reached now.
  Future<void> upload(List<Company> companies) async {
    final a = _account;
    if (a == null) return;
    for (final c in companies) {
      _links.putIfAbsent(c.id, () => SyncLink(userId: a.user.id, waiting: true));
      _held.remove(c.id);
    }
    await _saveLinks();
    notifyListeners();
    await syncNow();
  }

  /// Uploads the companies that aren't open and have changes waiting.
  Future<void> _uploadWaiting(SyncAccount a) async {
    for (final c in manager.companies) {
      final link = _links[c.id];
      if (c.id == manager.current.id || link == null || !link.waiting) continue;
      if (link.userId != a.user.id || _held.contains(c.id)) continue;
      final db = openDb(c);
      try {
        await _uploadClosed(a, c, db);
      } on ApiException catch (e) {
        if (e.signedOut) rethrow;
        // Its server copy may have been deleted; the list of companies says.
        if (e.code == 'no_company') continue;
        _held.add(c.id);
        if (_links[c.id]?.remoteId == null) _links.remove(c.id);
        await _saveLinks();
        await _notify("Couldn't upload ${c.displayName}. ${e.message}");
      } on OfflineException {
        rethrow;
      } catch (e) {
        debugPrint('Could not upload ${c.id}: $e');
        _held.add(c.id);
      } finally {
        await db.close();
      }
    }
  }

  Future<void> _uploadClosed(SyncAccount a, Company c, AppDatabase db) async {
    if (!await _isSetUp(db)) {
      _held.add(c.id);
      return;
    }
    if (_links[c.id]!.remoteId == null) {
      final remote = await api.createCompany(a.token, name: c.name, gstin: c.gstin);
      _update(c.id, (l) => l.copyWith(remoteId: remote.id));
      await _saveLinks();
    }
    final p = await booksPayload(db);
    final link = await _currentLink(c.id, db, p.hash);
    if (link == null) return;
    if (link.hash == p.hash) {
      _update(c.id, (l) => l.copyWith(waiting: false));
    } else {
      final r = await api.upload(a.token, link.remoteId!,
          base: link.version, data: p.data, name: c.name, gstin: c.gstin, format: booksFormat);
      // Changed on another device too: the user decides when it is opened.
      if (r.company == null) {
        _held.add(c.id);
        return;
      }
      _update(c.id, (l) => l.copyWith(version: r.company!.version, hash: p.hash, waiting: false));
    }
    await _saveLinks();
    if (!_disposed) notifyListeners();
  }

  void _update(String id, SyncLink Function(SyncLink link) change) {
    final l = _links[id];
    if (l != null) _links[id] = change(l);
  }

  /// The link of a company whose books now have the fingerprint [hash]. A
  /// link from an earlier version of the app gets the new kind of
  /// fingerprint, so the update alone doesn't look like a change.
  Future<SyncLink?> _currentLink(String id, AppDatabase db, String hash) async {
    final l = _links[id];
    if (l == null || l.hash == null || l.hashKind == SyncLink.currentHashKind) return l;
    if (await _oldHash(db) == l.hash) {
      _update(id, (l) => l.copyWith(hash: hash));
      await _saveLinks();
    }
    return _links[id];
  }

  /// Whether a company has changes the server never got.
  Future<bool> _hasUnsent(String id, AppDatabase db) async {
    final l = _links[id];
    if (l == null) return true;
    if (l.version == 0) return hasBooks(db);
    final hash = (await booksPayload(db)).hash;
    return hash != (await _currentLink(id, db, hash))?.hash;
  }

  /// Notes changes made just before switching company, so they still go up.
  Future<void> _leaving(Company c, AppDatabase db) async {
    _held.remove(c.id);
    if (_links[c.id] == null || !await _hasUnsent(c.id, db)) return;
    _update(c.id, (l) => l.copyWith(waiting: true));
    await _saveLinks();
    if (!_disposed) notifyListeners();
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
        final hash = (await booksPayload(db)).hash;
        l = (await _currentLink(id, db, hash))!;
        final fresh = l.version == 0 && !await hasBooks(db);
        // Bring the books up to date first, so renaming doesn't send old books.
        if (remote.version > l.version && remote.format <= booksFormat && (hash == l.hash || fresh)) {
          final got = await api.download(a.token, l.remoteId!);
          if (got != null) {
            final restored = await _replaceBooks(db, booksFromPayload(got.$2), expected: hash);
            l = l.copyWith(version: got.$1, hash: restored);
            _links[id] = l;
            await _saveLinks();
          }
        }
        await manager.rename(id, name, db: db);
        renamed = true;
        // Until the new name has gone up.
        _links[id] = l.copyWith(waiting: true);
        await _saveLinks();
        if (l.version >= remote.version && l.hash != null) {
          final p = await booksPayload(db);
          final listed = manager.companies.firstWhere((c) => c.id == id);
          final r = await api.upload(a.token, l.remoteId!, base: l.version, data: p.data, name: listed.name, gstin: listed.gstin, format: booksFormat);
          if (r.company != null) {
            _links[id] = l.copyWith(version: r.company!.version, hash: p.hash, waiting: false);
            await _saveLinks();
          }
        }
      } on OfflineException {
        // Renamed here; the new name goes up when the server is back.
        if (!renamed) await manager.rename(id, name, db: db);
        _update(id, (l) => l.copyWith(waiting: true));
        await _saveLinks();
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
        _links.putIfAbsent(id, () => SyncLink(userId: a.user.id, waiting: true));
      }
    }
    _knownIds = ids;
    final gone = _links.keys.where((id) => !ids.contains(id)).toList();
    for (final id in gone) {
      _links.remove(id);
    }
    unawaited(_saveLinks());
    if (manager.current.id != _attachedId || !identical(manager.db, _attachedDb)) {
      _attach();
      unawaited(syncNow());
    } else {
      notifyListeners();
    }
  }

  void _attach() {
    _changes?.cancel();
    _attachedId = manager.current.id;
    _attachedDb = manager.db;
    _conflict = null;
    _dirty = false;
    _hashStale = true;
    _cachedHash = null;
    _packed = null;
    _changes = manager.db.tableUpdates().listen((_) {
      _hashStale = true;
      if (_applying) return;
      final link = _links[_attachedId];
      if (!_dirty && link != null && signedIn) {
        _dirty = true;
        notifyListeners();
      }
      _schedulePush();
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

  /// Checks for books from other devices when the app comes back to the
  /// front, unless it just did.
  void resumed() {
    final last = _lastSynced;
    if (!signedIn || (last != null && DateTime.now().difference(last) < const Duration(seconds: 10))) return;
    unawaited(syncNow(refreshList: true));
  }

  /// Sends changes still waiting for the pause after typing, before the
  /// phone stops the app.
  void pausing() {
    if (_pushTimer?.isActive ?? false) {
      _pushTimer!.cancel();
      unawaited(syncNow());
    }
  }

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
      await _uploadWaiting(a);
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
        _refused = e.status < 500;
        _set(SyncState.error);
      }
    } catch (e) {
      debugPrint('Sync failed: $e');
      _message = 'Sync stopped because of an error. It will try again shortly.';
      _refused = false;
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
      final company = manager.companies.where((c) => c.id == e.key).firstOrNull;
      final unsent = company != null && await _openedHasUnsent(company);
      _links.remove(e.key);
      changed = true;
      if (company == null) continue;
      final name = company.displayName;
      if (unsent) {
        await _saveLinks();
        await _notify('$name was deleted on another device. This device had changes that were never uploaded, '
            'so its books stay here, on this device only.');
      } else if (manager.companies.length > 1) {
        _knownIds.remove(e.key);
        await _saveLinks();
        await manager.remove(e.key);
        await _notify('$name was deleted on another device, so it was removed from this one too.');
      } else {
        await _notify('$name was deleted on another device. It is the only company here, '
            'so its books stay on this device only.');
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

  Future<bool> _openedHasUnsent(Company c) async {
    if (c.id == manager.current.id) return _hasUnsent(c.id, manager.db);
    final db = openDb(c);
    try {
      return await _hasUnsent(c.id, db);
    } catch (e) {
      debugPrint('Could not read ${c.id}: $e');
      return true; // Better one company too many than books lost.
    } finally {
      await db.close();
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
    // Another company was opened meanwhile: what is remembered is about that one.
    if (!identical(db, _attachedDb)) return (await booksPayload(db)).hash;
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
    final before = await _localHash(db);
    link = await _currentLink(company.id, db, before);
    if (link == null || !_stillOpen(company)) return;
    _dirty = before != link.hash && (link.version > 0 || link.waiting);

    if (link.remoteId == null) {
      if (!await _isSetUp(db)) return _done();
      _set(SyncState.syncing);
      final remote = await api.createCompany(a.token, name: manager.current.name, gstin: manager.current.gstin);
      _update(company.id, (l) => l.copyWith(remoteId: remote.id, version: 0));
      await _saveLinks();
      link = _links[company.id];
      if (link == null) return;
    }

    final remote = await api.company(a.token, link.remoteId!);
    if (!_stillOpen(company)) return;
    if (remote.format > booksFormat) {
      _message = 'Update ApexBooks on this device to sync. '
          'These books were saved by a newer version of the app on another device.';
      _refused = true;
      _set(SyncState.error);
      return;
    }
    if (company.name.trim().isEmpty && remote.name.isNotEmpty) {
      await manager.updateListing(company.id, name: remote.name, gstin: remote.gstin);
    }
    final hash = await _localHash(db);
    final localChanged = hash != link.hash;
    final remoteChanged = remote.version > link.version;

    if (remoteChanged) {
      // Books never synced here may only be replaced while they are empty.
      if (localChanged && (link.version > 0 || await hasBooks(db))) return _clash(a, company, db, remote);
      _set(SyncState.syncing);
      if (!await _pull(a, company, db, expected: hash)) return _clash(a, company, db);
    } else if (localChanged && await _isSetUp(db)) {
      _set(SyncState.syncing);
      if (!await _push(a, company, db, base: link.version)) return _clash(a, company, db);
    } else if (!localChanged && link.waiting) {
      _update(company.id, (l) => l.copyWith(waiting: false));
      await _saveLinks();
    }
    _done();
  }

  void _done() {
    _message = null;
    _packed = null;
    _conflict = null;
    // Something may have been saved while the last upload was on its way.
    _dirty = _dirty && _hashStale;
    _lastSynced = DateTime.now();
    _set(SyncState.synced);
  }

  bool _stillOpen(Company c) => manager.current.id == c.id && !_disposed;

  /// Replaces the books in [db], but only while their fingerprint is still
  /// [expected]: something saved during a download must not be lost. Returns
  /// the new fingerprint.
  Future<String> _replaceBooks(AppDatabase db, String books, {required String expected}) => db.transaction(() async {
    if ((await booksPayload(db)).hash != expected) throw const _BooksChanged();
    await restoreBackup(db, books);
    return (await booksPayload(db)).hash;
  });

  /// Downloads the server's books in place of these. False when these are no
  /// longer what they were ([expected]); nothing is replaced then.
  Future<bool> _pull(SyncAccount a, Company company, AppDatabase db, {required String expected}) async {
    final got = await api.download(a.token, _links[company.id]!.remoteId!);
    if (got == null || !_stillOpen(company)) return true;
    final (version, data) = got;
    final books = booksFromPayload(data);
    final String hash;
    _applying = true;
    try {
      hash = await _replaceBooks(db, books, expected: expected);
      // Let the change feed report the restore before listening again.
      await Future<void>.delayed(const Duration(milliseconds: 20));
    } on _BooksChanged {
      _hashStale = true;
      return false;
    } finally {
      _applying = false;
    }
    _dirty = false;
    _update(company.id, (l) => l.copyWith(version: version, hash: hash, waiting: false));
    await _saveLinks();
    if (!_stillOpen(company)) return true;
    // Saved just after the restore, while the feed wasn't listened to.
    _hashStale = true;
    if (await _localHash(db) != hash) _again = true;
    // The name may have changed on the other device.
    if (_stillOpen(company)) await manager.syncProfile(await SettingsRepo(db).business());
    return true;
  }

  /// Uploads the open books on top of version [base]. False when another
  /// device uploaded first.
  Future<bool> _push(SyncAccount a, Company company, AppDatabase db, {required int base}) async {
    final attached = identical(db, _attachedDb);
    final ready = _hashStale || !attached ? null : _packed;
    if (attached) _hashStale = false;
    final p = ready ?? await booksPayload(db);
    if (attached) {
      _packed = null;
      _cachedHash = p.hash;
    }
    final listed = manager.companies.firstWhere((c) => c.id == company.id, orElse: () => company);
    final r = await api.upload(
      a.token,
      _links[company.id]!.remoteId!,
      base: base,
      data: p.data,
      name: listed.name,
      gstin: listed.gstin,
      format: booksFormat,
    );
    if (r.clashVersion != null) return false;
    // Left meanwhile: changes made since stay marked as waiting.
    final open = _stillOpen(company);
    _update(company.id, (l) => l.copyWith(version: r.company!.version, hash: p.hash, waiting: open ? false : null));
    await _saveLinks();
    return true;
  }

  /// This device and another one both changed the books. Works out whether
  /// they really differ and, if so, how, and leaves the choice to the user.
  Future<void> _clash(SyncAccount a, Company company, AppDatabase db, [RemoteCompany? seen]) async {
    final link = _links[company.id];
    if (link == null || !_stillOpen(company)) return;
    // Another window of the app may have synced these same books already.
    final stored = _decodeLinks(await store.getMeta(linksKey))[company.id];
    if (stored != null && stored.remoteId == link.remoteId && stored.version > link.version) {
      _links[company.id] = stored;
      _again = true;
      return;
    }
    final remote = seen ?? await api.company(a.token, link.remoteId!);
    final hash = await _localHash(db);
    final known = _conflict;
    if (known == null || known.version != remote.version || known.localHash != hash) {
      final got = await api.download(a.token, link.remoteId!);
      if (got == null || !_stillOpen(company)) return;
      final (version, data) = got;
      final copies = (await backupData(db), data);
      final (serverHash, diff) =
          data.length < 50000 ? _compareWithServer(copies) : await compute(_compareWithServer, copies);
      if (serverHash == hash) {
        _update(company.id, (l) => l.copyWith(version: version, hash: hash, waiting: false));
        await _saveLinks();
        return _done();
      }
      _conflict = BooksConflict(
        companyId: company.id,
        version: version,
        localHash: hash,
        updatedBy: remote.updatedBy,
        diff: diff,
        serverData: data,
        serverFormat: remote.format,
      );
    }
    _message = remote.updatedBy.isEmpty
        ? 'These books were changed on another device while this one had changes of its own.'
        : 'These books were changed on another device (${remote.updatedBy}) while this one had changes of its own.';
    _set(SyncState.conflict);
  }

  /// Settles a clash by keeping this device's books; the other device's are
  /// set aside on the server, among the older copies.
  Future<void> keepThisDevice() => _resolve((a, company, db, clash) async {
    await api.uploadConflictCopy(a.token, _links[company.id]!.remoteId!, clash.serverData, format: clash.serverFormat);
    return _push(a, company, db, base: clash.version);
  });

  /// Settles a clash by taking the server's books; this device's are first
  /// set aside on the server, so they aren't lost.
  Future<void> useServerBooks() => _resolve((a, company, db, clash) async {
    final p = await booksPayload(db);
    await api.uploadConflictCopy(a.token, _links[company.id]!.remoteId!, p.data, format: booksFormat);
    return _pull(a, company, db, expected: p.hash);
  });

  /// Runs the user's choice. When it returns false, the books changed again
  /// meanwhile, so they are compared again.
  Future<void> _resolve(Future<bool> Function(SyncAccount, Company, AppDatabase, BooksConflict) act) async {
    final a = _account;
    if (a == null || _links[manager.current.id]?.remoteId == null) return;
    await _exclusive(() async {
      final company = manager.current, db = manager.db;
      try {
        final clash = _conflict;
        if (clash == null || clash.companyId != company.id) return;
        _set(SyncState.syncing);
        if (await act(a, company, db, clash)) {
          _done();
        } else {
          await _clash(a, company, db);
        }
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
      }
    });
  }

  // ------------------------------------------------------------ older copies

  /// The copies of the open company's books the server still has, newest
  /// first.
  Future<List<ServerCopy>> olderCopies() =>
      _withAccount((a) => api.history(a.token, _links[manager.current.id]!.remoteId!));

  /// The books in one of [olderCopies], as a backup.
  Future<String> readOlderCopy(ServerCopy copy) => _withAccount((a) async {
    if (copy.format > booksFormat) {
      throw ApiException(409, 'update_app', 'That copy was saved by a newer version of ApexBooks. Update the app first.');
    }
    return booksFromPayload(await api.oldCopy(a.token, _links[manager.current.id]!.remoteId!, copy.id));
  });

  /// Whether the open company's books can be fetched again from the account.
  bool get canFetchBooks => isOnServer(manager.current) && _links[manager.current.id]!.version > 0;

  /// Puts the account's books in place of ones that can't be opened here.
  Future<void> fetchBooks() async {
    final company = manager.current;
    await _exclusive(() async {
      await _withAccount((a) async {
        final remoteId = _links[company.id]!.remoteId!;
        if ((await api.company(a.token, remoteId)).format > booksFormat) {
          throw ApiException(409, 'update_app', 'These books were saved by a newer version of ApexBooks. Update the app first.');
        }
        final got = await api.download(a.token, remoteId);
        if (got == null) throw ApiException(404, 'no_books', 'There are no books for this company in your account.');
        await manager.replaceUnreadable(booksFromPayload(got.$2));
        final hash = (await booksPayload(manager.db)).hash;
        _update(company.id, (l) => l.copyWith(version: got.$1, hash: hash, waiting: false));
        await _saveLinks();
      });
    });
    await syncNow();
  }

  // ---------------------------------------------------------------- identity

  /// Whether this device's books belong to an account that can vouch for the
  /// user (to remove a forgotten PIN).
  bool get canConfirmAccount => email != null && _ownerIds.isNotEmpty;

  Set<String> get _ownerIds => {?_account?.user.id, for (final l in _links.values) l.userId};

  /// Signs in again to the account these books belong to. Throws when the
  /// password is wrong, or the account is another one.
  Future<void> confirmAccount(String password) async {
    final owners = _ownerIds;
    final r = await api.signIn(email: email!, password: password);
    if (!owners.contains(r.user.id)) {
      throw ApiException(403, 'other_account', "These books don't belong to that account.");
    }
    final old = _account?.token;
    unawaited(_signedIn(r));
    if (old != null) unawaited(api.signOut(old).catchError((_) {}));
  }

  void _set(SyncState s) {
    _state = s;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    manager
      ..removeListener(_onCompanies)
      ..leaving = null
      ..left = null;
    _changes?.cancel();
    _pushTimer?.cancel();
    _poll?.cancel();
    super.dispose();
  }
}
