import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'backup.dart';
import 'business.dart';
import 'db.dart';
import 'safety_copies.dart';

/// One set of books. Each company has its own database, so its parties,
/// items, documents, settings, invoice numbering and backups never mix with
/// another company's.
@immutable
class Company {
  const Company({required this.id, required this.dbName, this.name = '', this.gstin = '', required this.createdAt});

  final String id;

  /// Name of the company's database. The first company keeps the original
  /// `apexbooks` database, so books made before companies existed carry over.
  final String dbName;

  /// Copies of the business name and GSTIN, kept so the switcher can list
  /// every company without opening each database.
  final String name;
  final String gstin;
  final DateTime createdAt;

  String get displayName => name.trim().isEmpty ? 'New company' : name.trim();

  Company copyWith({String? dbName, String? name, String? gstin}) =>
      Company(id: id, dbName: dbName ?? this.dbName, name: name ?? this.name, gstin: gstin ?? this.gstin, createdAt: createdAt);

  @override
  bool operator ==(Object other) =>
      other is Company &&
      other.id == id &&
      other.dbName == dbName &&
      other.name == name &&
      other.gstin == gstin &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(id, dbName, name, gstin, createdAt);
}

/// Database name of the books that existed before companies were added.
const defaultCompanyDb = 'apexbooks';

/// Where the list of companies and the open company are remembered.
abstract class CompanyStore {
  Future<List<Company>> load();
  Future<String?> currentId();
  Future<void> save(List<Company> companies, String currentId);

  /// Small values kept beside the list, such as the signed-in account and
  /// which companies sync with it. Null removes the value.
  Future<String?> getMeta(String key);
  Future<void> setMeta(String key, String? value);

  Future<void> close() async {}
}

/// Keeps the list in memory only (tests).
class MemoryCompanyStore extends CompanyStore {
  List<Company> companies = [];
  String? current;

  @override
  Future<List<Company>> load() async => List.of(companies);

  @override
  Future<String?> currentId() async => current;

  @override
  Future<void> save(List<Company> companies, String currentId) async {
    this.companies = List.of(companies);
    current = currentId;
  }

  final meta = <String, String>{};

  @override
  Future<String?> getMeta(String key) async => meta[key];

  @override
  Future<void> setMeta(String key, String? value) async =>
      value == null ? meta.remove(key) : meta[key] = value;
}

/// Keeps the list in its own small database (`apexbooks_companies`), apart
/// from every company's books, so restoring a backup or importing from
/// Vyapar into one company never touches the list.
class DriftCompanyStore extends CompanyStore {
  DriftCompanyStore(QueryExecutor e) : _db = _RegistryDb(e);

  factory DriftCompanyStore.open() => DriftCompanyStore(
        driftDatabase(
          name: 'apexbooks_companies',
          native: DriftNativeOptions(databaseDirectory: isDesktopPlatform ? getApplicationSupportDirectory : null),
          web: DriftWebOptions(
            sqlite3Wasm: Uri.parse('sqlite3.wasm'),
            driftWorker: Uri.parse('drift_worker.js'),
          ),
        ),
      );

  final _RegistryDb _db;

  @override
  Future<List<Company>> load() async {
    final rows = await _db.customSelect('SELECT * FROM companies ORDER BY sort, created_at').get();
    return [
      for (final r in rows)
        Company(
          id: r.read<String>('id'),
          dbName: r.read<String>('db_name'),
          name: r.read<String>('name'),
          gstin: r.read<String>('gstin'),
          createdAt: DateTime.tryParse(r.read<String>('created_at')) ?? DateTime(2026),
        ),
    ];
  }

  @override
  Future<String?> currentId() async {
    final row = await _db.customSelect("SELECT value FROM meta WHERE key = 'current'").getSingleOrNull();
    return row?.read<String>('value');
  }

  @override
  Future<void> save(List<Company> companies, String currentId) => _db.transaction(() async {
        await _db.customStatement('DELETE FROM companies');
        for (final (i, c) in companies.indexed) {
          await _db.customStatement(
            'INSERT INTO companies (id, db_name, name, gstin, created_at, sort) VALUES (?, ?, ?, ?, ?, ?)',
            [c.id, c.dbName, c.name, c.gstin, c.createdAt.toIso8601String(), i],
          );
        }
        await _db.customStatement("INSERT OR REPLACE INTO meta (key, value) VALUES ('current', ?)", [currentId]);
      });

  @override
  Future<String?> getMeta(String key) async {
    final row = await _db.customSelect('SELECT value FROM meta WHERE key = ?', variables: [Variable(key)]).getSingleOrNull();
    return row?.read<String>('value');
  }

  @override
  Future<void> setMeta(String key, String? value) => value == null
      ? _db.customStatement('DELETE FROM meta WHERE key = ?', [key])
      : _db.customStatement('INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)', [key, value]);

  @override
  Future<void> close() => _db.close();
}

class _RegistryDb extends GeneratedDatabase {
  _RegistryDb(super.e);

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(onCreate: (m) async {
        await customStatement('CREATE TABLE companies ('
            'id TEXT NOT NULL PRIMARY KEY, db_name TEXT NOT NULL, name TEXT NOT NULL, '
            'gstin TEXT NOT NULL, created_at TEXT NOT NULL, sort INTEGER NOT NULL)');
        await customStatement('CREATE TABLE meta (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL)');
      });
}

/// Opens a company's books.
typedef CompanyDbOpener = AppDatabase Function(Company company);

/// Knows every company, which one is open, and holds its database.
///
/// Switching closes the open database and opens the other company's; the
/// app is rebuilt around the new database, so no screen shows one
/// company's data while another is open.
class CompanyManager extends ChangeNotifier {
  CompanyManager._(this._store, this._open, this._companies, this._current, this._db);

  final CompanyStore _store;
  final CompanyDbOpener _open;
  List<Company> _companies;
  Company _current;
  AppDatabase _db;
  String? _previousId;

  /// The company that was open before the current one, if still listed.
  Company? get previous => _companies.where((c) => c.id == _previousId).firstOrNull;

  List<Company> get companies => List.unmodifiable(_companies);
  Company get current => _current;
  AppDatabase get db => _db;

  /// Loads the list. On the first run after upgrading there is none yet, so
  /// the existing books become the first company, unchanged.
  static Future<CompanyManager> load(CompanyStore store, CompanyDbOpener open, {DateTime? now}) async {
    var companies = await store.load();
    var currentId = await store.currentId();
    if (companies.isEmpty) {
      companies = [Company(id: 'c1', dbName: defaultCompanyDb, createdAt: now ?? DateTime.now())];
    }
    final current = companies.firstWhere((c) => c.id == currentId, orElse: () => companies.first);
    if (current.id != currentId) await store.save(companies, current.id);
    return CompanyManager._(store, open, companies, current, open(current));
  }

  /// A preference of this device, shared by all companies and kept out of
  /// their books, so changing it is never synced or backed up.
  Future<String?> devicePref(String key) => _store.getMeta(key);
  Future<void> setDevicePref(String key, String? value) => _store.setMeta(key, value);

  /// Copies of a company's books made before something replaced them.
  SafetyCopies safetyCopies([String? companyId]) =>
      SafetyCopies(devicePref, setDevicePref, companyId ?? _current.id);

  /// Called with the books being left, before their database closes, and
  /// once it is closed. Sync uses them to send the last changes.
  Future<void> Function(Company company, AppDatabase db)? leaving;
  VoidCallback? left;

  /// Opens the current books again, after they failed to open.
  Future<void> reopen() => _swap(_current);

  /// Puts the books from a backup in place of ones that can't be opened. They
  /// go into a new database, so the damaged file stays as it is.
  Future<void> replaceUnreadable(String backup) async {
    final target = _current.copyWith(dbName: '${_current.dbName}_${_newId(DateTime.now())}');
    final db = _open(target);
    try {
      await restoreBackup(db, backup);
    } finally {
      await db.close();
    }
    await _swap(target);
  }

  Future<void> _swap(Company target) async {
    final old = _db;
    _current = target;
    _companies = [for (final c in _companies) c.id == target.id ? target : c];
    _db = _open(target);
    await _store.save(_companies, target.id);
    notifyListeners();
    await Future<void>.delayed(Duration.zero);
    try {
      await old.close();
    } catch (e) {
      debugPrint('Closing books that did not open: $e');
    }
  }

  /// Opens another company's books.
  Future<void> switchTo(String id) async {
    if (id == _current.id) return;
    final target = _companies.firstWhere((c) => c.id == id);
    await _activate(target);
  }

  /// Starts a new, empty company and opens it. The app then asks for its
  /// business details.
  Future<Company> add({DateTime? now}) async {
    final at = now ?? DateTime.now();
    // The theme used to be kept with the books: it stays the same for the
    // new company.
    if (await devicePref(themeKey) == null) {
      final theme = (await SettingsRepo(_db).all())[themeKey];
      if (theme != null) await setDevicePref(themeKey, theme);
    }
    final id = _newId(at);
    final company = Company(id: id, dbName: '${defaultCompanyDb}_$id', createdAt: at);
    _companies = [..._companies, company];
    await _activate(company);
    return company;
  }

  /// Lists a company whose books are on the server but not yet on this
  /// device. It isn't opened; its books arrive when it is.
  Future<Company> addListed({String name = '', String gstin = '', DateTime? now}) async {
    final at = now ?? DateTime.now();
    final id = _newId(at);
    final company = Company(id: id, dbName: '${defaultCompanyDb}_$id', name: name, gstin: gstin, createdAt: at);
    _companies = [..._companies, company];
    await _store.save(_companies, _current.id);
    notifyListeners();
    return company;
  }

  /// Updates the list's copy of a company's name and GSTIN (for example
  /// from the server, for a company that isn't open).
  Future<void> updateListing(String id, {required String name, required String gstin}) async {
    final c = _companies.where((x) => x.id == id).firstOrNull;
    if (c == null || (c.name == name && c.gstin == gstin)) return;
    final updated = c.copyWith(name: name, gstin: gstin);
    if (id == _current.id) _current = updated;
    _companies = [for (final x in _companies) x.id == id ? updated : x];
    await _store.save(_companies, _current.id);
    notifyListeners();
  }

  /// Renames a company. The name lives in the company's business details,
  /// so it changes on its invoices too. [db] is the company's database when
  /// the caller already has it open.
  Future<void> rename(String id, String name, {AppDatabase? db}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('A company needs a name.');
    final c = _companies.firstWhere((x) => x.id == id);
    if (id == _current.id) {
      await SettingsRepo(_db).set('business.name', trimmed);
    } else if (db != null) {
      await SettingsRepo(db).set('business.name', trimmed);
    } else {
      final opened = _open(c);
      try {
        await SettingsRepo(opened).set('business.name', trimmed);
      } finally {
        await opened.close();
      }
    }
    await updateListing(id, name: trimmed, gstin: c.gstin);
  }

  /// Deletes a company from this device: it leaves the list and its books
  /// are erased. When it is the open company, the one opened before it (or
  /// the first) opens in its place. The last company can't be deleted.
  Future<void> remove(String id) async {
    if (_companies.length < 2) throw StateError("The last company can't be deleted.");
    final c = _companies.firstWhere((x) => x.id == id);
    _companies = _companies.where((x) => x.id != id).toList();
    if (id == _current.id) {
      await _activate(previous ?? _companies.first);
    } else {
      await _store.save(_companies, _current.id);
      notifyListeners();
    }
    final db = _open(c);
    try {
      await eraseBooks(db);
    } finally {
      await db.close();
    }
    await safetyCopies(id).clear();
  }

  /// Takes a company that was never set up off the list and goes back to
  /// [backTo] (used when adding a company is cancelled). Its empty database
  /// is left behind and never reused.
  Future<void> discardUnsetUp(String id, {required String backTo}) async {
    final c = _companies.firstWhere((x) => x.id == id);
    if (c.dbName == defaultCompanyDb || _companies.length < 2) return;
    final wasCurrent = c.id == _current.id;
    if (wasCurrent && (await SettingsRepo(_db).business()).isSetUp) return;
    _companies = _companies.where((x) => x.id != id).toList();
    if (wasCurrent) {
      await _activate(_companies.firstWhere((x) => x.id == backTo, orElse: () => _companies.first));
    } else {
      await _store.save(_companies, _current.id);
      notifyListeners();
    }
  }

  /// Keeps the list's copy of the open company's name and GSTIN current.
  Future<void> syncProfile(BusinessProfile p) async {
    final name = p.name.trim();
    final gstin = p.gstin.trim();
    if (name == _current.name && gstin == _current.gstin) return;
    _current = _current.copyWith(name: name, gstin: gstin);
    _companies = [for (final c in _companies) c.id == _current.id ? _current : c];
    await _store.save(_companies, _current.id);
    notifyListeners();
  }

  Future<void> _activate(Company target) async {
    final old = _db;
    final from = _current;
    _previousId = _current.id;
    _current = target;
    _db = _open(target);
    await _store.save(_companies, target.id);
    notifyListeners();
    // Let the app rebuild around the new database before closing the old one.
    await Future<void>.delayed(Duration.zero);
    try {
      if (_companies.any((c) => c.id == from.id)) await leaving?.call(from, old);
    } catch (e) {
      debugPrint('Leaving ${from.id}: $e');
    }
    await old.close();
    left?.call();
  }

  String _newId(DateTime at) {
    var id = 'c${at.microsecondsSinceEpoch.toRadixString(36)}';
    while (_companies.any((c) => c.id == id)) {
      id = '${id}x';
    }
    return id;
  }

  @override
  void dispose() {
    _db.close();
    _store.close();
    super.dispose();
  }
}
