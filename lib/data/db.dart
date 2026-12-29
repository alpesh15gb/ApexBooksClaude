import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:path_provider/path_provider.dart';

part 'db.g.dart';

/// [Parties.creditDays] of a party that pays on receipt.
const dueOnReceipt = -1;

class Parties extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();

  /// customer, supplier or both
  TextColumn get partyType => text().withDefault(const Constant('customer'))();
  TextColumn get phone => text().withDefault(const Constant(''))();
  TextColumn get email => text().withDefault(const Constant(''))();
  TextColumn get gstin => text().withDefault(const Constant(''))();
  TextColumn get stateCode => text().withDefault(const Constant(''))();
  TextColumn get billingAddress => text().withDefault(const Constant(''))();
  TextColumn get shippingAddress => text().withDefault(const Constant(''))();

  /// Positive: party owes us (to receive). Negative: we owe them (to pay).
  RealColumn get openingBalance => real().withDefault(const Constant(0))();
  DateTimeColumn get openingDate => dateTime().withDefault(currentDateAndTime)();
  RealColumn get creditLimit => real().withDefault(const Constant(0))();

  /// Days to pay. 0 uses the usual term from Settings, and [dueOnReceipt]
  /// means due the same day. 0 has always worked that way, so books from
  /// before the choice existed keep their due dates.
  IntColumn get creditDays => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class Items extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();

  /// product or service
  TextColumn get itemType => text().withDefault(const Constant('product'))();
  TextColumn get code => text().withDefault(const Constant(''))();
  TextColumn get hsn => text().withDefault(const Constant(''))();
  TextColumn get unit => text().withDefault(const Constant('PCS'))();

  /// A bigger unit the item is also bought or sold in, and how many of
  /// [unit] are in one: BOX and 12. Empty and 0 without one.
  TextColumn get secondUnit => text().withDefault(const Constant(''))();
  RealColumn get secondUnitSize => real().withDefault(const Constant(0))();
  TextColumn get category => text().withDefault(const Constant(''))();
  RealColumn get salePrice => real().withDefault(const Constant(0))();
  BoolColumn get salePriceInclTax => boolean().withDefault(const Constant(false))();
  RealColumn get purchasePrice => real().withDefault(const Constant(0))();
  BoolColumn get purchasePriceInclTax => boolean().withDefault(const Constant(false))();
  RealColumn get mrp => real().withDefault(const Constant(0))();
  RealColumn get taxRate => real().withDefault(const Constant(0))();
  RealColumn get openingStock => real().withDefault(const Constant(0))();

  /// What one unit of the opening stock cost. Kept when the purchase price
  /// changes; null until then, when the purchase price is the cost.
  RealColumn get openingCost => real().nullable()();
  RealColumn get lowStockAlert => real().withDefault(const Constant(0))();
  TextColumn get description => text().withDefault(const Constant(''))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class Accounts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();

  /// cash or bank
  TextColumn get kind => text().withDefault(const Constant('bank'))();
  TextColumn get bankName => text().withDefault(const Constant(''))();
  TextColumn get accountNumber => text().withDefault(const Constant(''))();
  TextColumn get ifsc => text().withDefault(const Constant(''))();
  TextColumn get upiId => text().withDefault(const Constant(''))();
  RealColumn get openingBalance => real().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

@DataClassName('Txn')
class Txns extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// [TxnType.name]
  TextColumn get type => text()();
  TextColumn get prefix => text().withDefault(const Constant(''))();
  IntColumn get number => integer().withDefault(const Constant(0))();

  /// Free reference: supplier bill no, original invoice no, cheque no.
  TextColumn get refNo => text().withDefault(const Constant(''))();
  DateTimeColumn get date => dateTime()();
  DateTimeColumn get dueDate => dateTime().nullable()();
  IntColumn get partyId => integer().nullable().references(Parties, #id)();
  TextColumn get partyName => text().withDefault(const Constant(''))();
  TextColumn get partyGstin => text().withDefault(const Constant(''))();
  TextColumn get partyPhone => text().withDefault(const Constant(''))();
  TextColumn get billingAddress => text().withDefault(const Constant(''))();
  TextColumn get shippingAddress => text().withDefault(const Constant(''))();
  TextColumn get placeOfSupply => text().withDefault(const Constant(''))();
  BoolColumn get interState => boolean().withDefault(const Constant(false))();
  RealColumn get gross => real().withDefault(const Constant(0))();
  RealColumn get discount => real().withDefault(const Constant(0))();
  RealColumn get taxable => real().withDefault(const Constant(0))();
  RealColumn get cgst => real().withDefault(const Constant(0))();
  RealColumn get sgst => real().withDefault(const Constant(0))();
  RealColumn get igst => real().withDefault(const Constant(0))();
  RealColumn get additionalCharges => real().withDefault(const Constant(0))();
  RealColumn get roundOff => real().withDefault(const Constant(0))();
  RealColumn get total => real().withDefault(const Constant(0))();

  /// Amount received or paid at the time of the document.
  RealColumn get paid => real().withDefault(const Constant(0))();
  IntColumn get accountId => integer().nullable().references(Accounts, #id)();
  IntColumn get toAccountId => integer().nullable().references(Accounts, #id)();
  TextColumn get paymentMode => text().withDefault(const Constant('Cash'))();
  TextColumn get category => text().withDefault(const Constant(''))();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get terms => text().withDefault(const Constant(''))();

  /// active, converted or cancelled; with `deleted:` in front while the
  /// document is in the recycle bin (see `isDeleted` in books.dart).
  TextColumn get status => text().withDefault(const Constant('active'))();
  IntColumn get linkedTxnId => integer().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

class TxnLines extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get txnId =>
      integer().references(Txns, #id, onDelete: KeyAction.cascade)();
  IntColumn get itemId => integer().nullable().references(Items, #id)();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get name => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get hsn => text().withDefault(const Constant(''))();
  TextColumn get unit => text().withDefault(const Constant(''))();
  RealColumn get qty => real().withDefault(const Constant(1))();

  /// How many of the item's own unit are in one [unit] of this line: 12 for
  /// a BOX of 12 PCS. Stock moves by [qty] times this.
  RealColumn get unitFactor => real().withDefault(const Constant(1))();
  RealColumn get rate => real().withDefault(const Constant(0))();
  RealColumn get discountPercent => real().withDefault(const Constant(0))();
  RealColumn get discount => real().withDefault(const Constant(0))();
  RealColumn get taxRate => real().withDefault(const Constant(0))();
  BoolColumn get priceIncludesTax => boolean().withDefault(const Constant(false))();
  RealColumn get taxable => real().withDefault(const Constant(0))();
  RealColumn get cgst => real().withDefault(const Constant(0))();
  RealColumn get sgst => real().withDefault(const Constant(0))();
  RealColumn get igst => real().withDefault(const Constant(0))();
  RealColumn get total => real().withDefault(const Constant(0))();

  /// What one unit of the item cost when this line was saved, so a later
  /// price change doesn't alter past profit. Null on lines saved before
  /// this was kept; those use the item's current purchase price.
  RealColumn get unitCost => real().nullable()();
}

/// What happened to a document and when: created, edited, cancelled,
/// deleted and so on.
@DataClassName('TxnEvent')
class TxnHistory extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get txnId => integer().references(Txns, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get at => dateTime()();
  TextColumn get action => text()();

  /// What changed, in words. Empty when the action says it all.
  TextColumn get detail => text().withDefault(const Constant(''))();

  /// Signed-in account that did it; empty when nobody was signed in.
  TextColumn get byUser => text().withDefault(const Constant(''))();
}

/// Which document settles which: a payment or credit note against an
/// invoice, a payment out or debit note against a bill, or a bill against an
/// invoice of the same party (a set-off).
///
/// Only what is linked here settles anything; the rest of a payment stays an
/// advance (see `settleBooks` in books.dart). An [amount] of 0 is kept: with
/// a document it only records which invoice a return belongs to, and without
/// one it means nothing (an earlier version wrote it). An opening credit used
/// on a document has that document as its source and no [docId].
@DataClassName('Settlement')
class Settlements extends Table {
  IntColumn get id => integer().autoIncrement()();
  @ReferenceName('settledBySource')
  IntColumn get sourceId => integer().references(Txns, #id, onDelete: KeyAction.cascade)();

  /// Null for the party's opening balance.
  @ReferenceName('settledByDoc')
  IntColumn get docId => integer().nullable().references(Txns, #id, onDelete: KeyAction.cascade)();
  RealColumn get amount => real().withDefault(const Constant(0))();
}

class StockAdjustments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get itemId =>
      integer().references(Items, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get date => dateTime()();

  /// Signed quantity: positive adds stock, negative removes it.
  RealColumn get qty => real()();
  TextColumn get note => text().withDefault(const Constant(''))();
}

class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Linux, macOS or Windows.
bool get isDesktopPlatform =>
    !kIsWeb &&
    const {TargetPlatform.linux, TargetPlatform.macOS, TargetPlatform.windows}
        .contains(defaultTargetPlatform);

@DriftDatabase(tables: [
  Parties,
  Items,
  Accounts,
  Txns,
  TxnLines,
  TxnHistory,
  Settlements,
  StockAdjustments,
  AppSettings,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Opens the on-device database (SQLite on mobile/desktop, WASM on web).
  /// Each company has its own [name]; the first company keeps `apexbooks`.
  factory AppDatabase.open({String name = 'apexbooks'}) => AppDatabase(
        driftDatabase(
          name: name,
          native: DriftNativeOptions(
            // Desktop keeps app data in the per-user app data folder
            // (e.g. ~/.local/share, %APPDATA%, ~/Library/Application Support)
            // rather than the Documents folder, which may not exist on Linux.
            databaseDirectory: isDesktopPlatform ? getApplicationSupportDirectory : null,
          ),
          web: DriftWebOptions(
            sqlite3Wasm: Uri.parse('sqlite3.wasm'),
            driftWorker: Uri.parse('drift_worker.js'),
          ),
        ),
      );

  /// Where [open] keeps the books on this device (not on the web).
  static Future<String> filePath(String name) async {
    final dir = await (isDesktopPlatform ? getApplicationSupportDirectory() : getApplicationDocumentsDirectory());
    return '${dir.path}/$name.sqlite';
  }

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await into(accounts).insert(
              AccountsCompanion.insert(name: 'Cash in Hand', kind: const Value('cash')));
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await _addColumn(m, txnLines, txnLines.unitCost);
            await m.createTable(txnHistory);
            await m.createTable(settlements);
          }
          if (from < 3) {
            await _addColumn(m, items, items.secondUnit);
            await _addColumn(m, items, items.secondUnitSize);
            await _addColumn(m, items, items.openingCost);
            await _addColumn(m, txnLines, txnLines.unitFactor);
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  /// Adds a column unless it is there already, so an upgrade that was cut
  /// short can simply run again. (Tables are only created when missing.)
  Future<void> _addColumn(Migrator m, TableInfo<Table, dynamic> table, GeneratedColumn<Object> column) async {
    final columns = await customSelect('PRAGMA table_info(${table.actualTableName})').get();
    if (columns.any((c) => c.read<String>('name') == column.name)) return;
    await m.addColumn(table, column);
  }

  /// Id of the default cash account (created on first run).
  Future<int> cashAccountId() async {
    final row = await (select(accounts)
          ..where((a) => a.kind.equals('cash'))
          ..orderBy([(a) => OrderingTerm.asc(a.id)])
          ..limit(1))
        .getSingleOrNull();
    if (row != null) return row.id;
    return into(accounts).insert(
        AccountsCompanion.insert(name: 'Cash in Hand', kind: const Value('cash')));
  }
}
