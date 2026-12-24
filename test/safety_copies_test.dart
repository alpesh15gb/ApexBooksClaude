// Copies kept before the books are replaced, comparing two copies, and
// upgrading a database whose first upgrade was cut short.
import 'dart:io';

import 'package:apexbooks/data/backup.dart';
import 'package:apexbooks/data/books_diff.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/companies.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> addParty(AppDatabase db, String name) => db.into(db.parties).insert(PartiesCompanion.insert(name: name));

Future<int> addSale(AppDatabase db, int number, double total, DateTime updated) => db.into(db.txns).insert(
      TxnsCompanion.insert(
        type: TxnType.saleInvoice.name,
        date: DateTime(2026, 12, 1),
        number: Value(number),
        partyName: const Value('Ravi'),
        total: Value(total),
        updatedAt: Value(updated),
      ),
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('a copy is kept before the books are replaced and brings them back', () async {
    final store = MemoryCompanyStore();
    final m = await CompanyManager.load(store, (_) => AppDatabase(NativeDatabase.memory()));
    final copies = m.safetyCopies();
    await copies.keep(m.db, 'Before restoring a backup');
    expect(await copies.list(), isEmpty, reason: 'nothing to lose in empty books');

    await SettingsRepo(m.db).saveBusiness(const BusinessProfile(name: 'Shree Traders', stateCode: '27'));
    await addParty(m.db, 'Ravi');
    await copies.keep(m.db, 'Before restoring a backup');
    final copy = (await copies.list()).single;
    expect((copy.reason, copy.summary.parties), ('Before restoring a backup', 1));

    await eraseBooks(m.db);
    await restoreBackup(m.db, await copies.read(copy));
    expect((await m.db.select(m.db.parties).get()).single.name, 'Ravi');
    expect((await SettingsRepo(m.db).business()).name, 'Shree Traders');

    // Only the last three stay, and none of the data of the others.
    for (var i = 0; i < 4; i++) {
      await copies.keep(m.db, 'Copy $i', now: DateTime(2027, 1, 1 + i));
    }
    expect([for (final c in await copies.list()) c.reason], ['Copy 3', 'Copy 2', 'Copy 1']);
    expect(store.meta.keys.where((k) => k.startsWith('safety.')), hasLength(4));
    await copies.clear();
    expect(store.meta.keys.where((k) => k.startsWith('safety.')), isEmpty);
    m.dispose();
  });

  test('two copies of the books are compared by what they say', () async {
    final a = AppDatabase(NativeDatabase.memory()), b = AppDatabase(NativeDatabase.memory());
    for (final db in [a, b]) {
      await addParty(db, 'Ravi');
      await addSale(db, 1, 100, DateTime(2026, 12, 1));
    }
    // The same number was given to two different invoices, and one was edited.
    await addSale(a, 2, 250, DateTime(2026, 12, 3));
    await addSale(a, 3, 300, DateTime(2026, 12, 5));
    await addSale(b, 2, 999, DateTime(2026, 12, 4));
    await addParty(b, 'Meena');
    final d = compareBooks(await backupData(a), await backupData(b));
    expect((d.here.documents, d.there.documents), (3, 2));
    expect((d.here.ownDocuments, d.there.ownDocuments), (2, 1));
    expect([for (final t in d.here.newest) t.number], [3, 2], reason: 'last touched first');
    expect(d.there.newest.single.total, 999);
    expect((d.here.ownParties, d.there.ownParties), (0, 1));
    await a.close();
    await b.close();
  });

  test('an upgrade that was cut short runs again', () async {
    final dir = Directory.systemTemp.createTempSync('apexbooks_upgrade');
    final file = File('${dir.path}/books.sqlite');
    AppDatabase open() => AppDatabase(NativeDatabase(file));
    var db = open();
    await addParty(db, 'Ravi');
    // As after an upgrade that added the column but never finished.
    await db.customStatement('DROP TABLE txn_history');
    await db.customStatement('PRAGMA user_version = 1');
    await db.close();

    db = open();
    expect((await db.select(db.parties).get()).single.name, 'Ravi');
    expect(await db.select(db.txnHistory).get(), isEmpty);
    await db.close();
    dir.deleteSync(recursive: true);
  });
}
