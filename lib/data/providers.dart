import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'backup.dart';
import 'books.dart';
import 'business.dart';
import 'companies.dart';
import 'db.dart';
import 'repos.dart';
import 'sync/sync_service.dart';

/// Overridden in main() and in tests.
final databaseProvider = Provider<AppDatabase>(
    (ref) => throw UnimplementedError('databaseProvider must be overridden'));

/// Every company and the open one. Set by the app's company host; null when
/// the app runs on a single database (tests), which hides the switcher.
final companyManagerProvider = Provider<CompanyManager?>((ref) => null);

/// Sign-in and sync with the ApexBooks server. Set by the app's company
/// host; null in tests that don't need it.
final syncServiceProvider = Provider<SyncService?>((ref) => null);

/// Ticks whenever any table changes, so derived data recomputes.
final dbVersionProvider = StreamProvider<int>((ref) async* {
  final db = ref.watch(databaseProvider);
  var version = 0;
  yield version;
  await for (final _ in db.tableUpdates()) {
    yield ++version;
  }
});

/// Ticks when the books change: documents, parties, items, accounts or
/// stock. A change of settings or of the edit history leaves every figure as
/// it was, so it doesn't reload them.
final booksVersionProvider = StreamProvider<int>((ref) async* {
  final db = ref.watch(databaseProvider);
  var version = 0;
  yield version;
  await for (final _ in db.tableUpdates(TableUpdateQuery.onAllTables(
      [db.parties, db.items, db.accounts, db.txns, db.txnLines, db.stockAdjustments]))) {
    yield ++version;
  }
});

/// Ticks when a setting changes.
final settingsVersionProvider = StreamProvider<int>((ref) async* {
  final db = ref.watch(databaseProvider);
  var version = 0;
  yield version;
  await for (final _ in db.tableUpdates(TableUpdateQuery.onTable(db.appSettings))) {
    yield ++version;
  }
});

final settingsRepoProvider = Provider((ref) => SettingsRepo(ref.watch(databaseProvider)));
final partyRepoProvider = Provider((ref) => PartyRepo(ref.watch(databaseProvider)));
final itemRepoProvider = Provider((ref) => ItemRepo(ref.watch(databaseProvider)));
final accountRepoProvider = Provider((ref) => AccountRepo(ref.watch(databaseProvider)));
final txnRepoProvider = Provider((ref) =>
    TxnRepo(ref.watch(databaseProvider), user: () => ref.read(syncServiceProvider)?.account?.user.email ?? ''));

/// The settings of this device ([deviceSettingKeys]): kept beside the list of
/// companies, never in the books, so changing one is not synced.
final deviceSettingsProvider =
    AsyncNotifierProvider<DeviceSettings, Map<String, String>>(DeviceSettings.new);

class DeviceSettings extends AsyncNotifier<Map<String, String>> {
  /// The theme is for the whole app; the last backup is each company's own.
  String _storedAs(String key) =>
      key == themeKey ? key : '$key.${ref.read(companyManagerProvider)?.current.id}';

  @override
  Future<Map<String, String>> build() async {
    final companies = ref.watch(companyManagerProvider);
    if (companies == null) return const {};
    return {for (final k in deviceSettingKeys) k: ?await companies.devicePref(_storedAs(k))};
  }

  Future<void> set(String key, String value) async {
    final companies = ref.read(companyManagerProvider);
    // On a single database (tests) there is nowhere else to keep it.
    if (companies == null) return ref.read(settingsRepoProvider).set(key, value);
    await companies.setDevicePref(_storedAs(key), value);
    state = AsyncData({...?state.value, key: value});
  }
}

/// Every setting. Books from before device settings moved out still hold
/// them, which counts until this device has its own.
final settingsMapProvider = FutureProvider<Map<String, String>>((ref) async {
  ref.watch(settingsVersionProvider);
  final device = await ref.watch(deviceSettingsProvider.future);
  return {...await ref.watch(settingsRepoProvider).all(), ...device};
});

final businessProvider = FutureProvider<BusinessProfile>((ref) async =>
    BusinessProfile.fromMap(await ref.watch(settingsMapProvider.future)));

final prefsProvider = FutureProvider<AppPrefs>((ref) async =>
    AppPrefs.fromMap(await ref.watch(settingsMapProvider.future)));

/// Everything most screens need, loaded together and recomputed on change.
class BooksSnapshot {
  BooksSnapshot({
    required this.parties,
    required this.allParties,
    required this.items,
    required this.allItems,
    required this.accounts,
    required this.txns,
    required this.stock,
    this.deleted = const [],
  }) : partyBalance = partyBalances(allParties, txns),
       accountBalance = accountBalances(accounts, txns),
       dues = documentDues(allParties, txns);

  /// Active parties and items (for pickers and lists).
  final List<Party> parties;
  final List<Party> allParties;
  final List<Item> items;
  final List<Item> allItems;
  final List<Account> accounts;

  /// All documents, newest first.
  final List<Txn> txns;

  /// Documents in the recycle bin, last deleted first.
  final List<Txn> deleted;
  final Map<int, double> stock;
  final Map<int, double> partyBalance;
  final Map<int, double> accountBalance;
  final Map<int, double> dues;

  late final Map<int, Party> partyById = {for (final p in allParties) p.id: p};
  late final Map<int, Item> itemById = {for (final i in allItems) i.id: i};
  late final Map<int, Account> accountById = {for (final a in accounts) a.id: a};

  late final DashboardSummary summary = dashboard(
    txns: txns,
    partyBal: partyBalance,
    accountBal: accountBalance,
    dues: dues,
    items: items,
    stock: stock,
  );

  double dueOf(Txn t) => dues[t.id] ?? 0;
}

final snapshotProvider = FutureProvider<BooksSnapshot>((ref) async {
  ref.watch(booksVersionProvider);
  final parties = ref.watch(partyRepoProvider);
  final items = ref.watch(itemRepoProvider);
  final accounts = ref.watch(accountRepoProvider);
  final txns = ref.watch(txnRepoProvider);
  final allParties = await parties.all(includeInactive: true);
  final allItems = await items.all(includeInactive: true);
  final movements = await txns.stockMovements();
  final adjustments = await txns.adjustmentTotals();
  return BooksSnapshot(
    parties: allParties.where((p) => p.isActive).toList(),
    allParties: allParties,
    items: allItems.where((i) => i.isActive).toList(),
    allItems: allItems,
    accounts: await accounts.all(),
    txns: await txns.all(),
    deleted: await txns.deleted(),
    stock: stockLevels(allItems, movements, adjustments),
  );
});

/// All document lines (for GST and item-wise reports).
final allLinesProvider = FutureProvider<List<TxnLine>>((ref) async {
  ref.watch(booksVersionProvider);
  return ref.watch(txnRepoProvider).allLines();
});

/// What happened to one document, oldest first.
final txnHistoryProvider = FutureProvider.family<List<TxnEvent>, int>((ref, id) async {
  ref.watch(dbVersionProvider);
  return ref.watch(txnRepoProvider).history(id);
});

final txnDetailProvider = FutureProvider.family<TxnWithLines?, int>((ref, id) async {
  ref.watch(dbVersionProvider);
  return ref.watch(txnRepoProvider).load(id);
});
