import 'dart:io';

import 'package:apexbooks/data/companies.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:apexbooks/features/purchases/bill_attachments.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'sales_flow_test.dart' show memoryDb;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('bill_files');
    BillAttachments.rootDir = () async => root;
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<List<String>> names(String company, int id) async =>
      [for (final f in await BillFiles(company).list(id)) BillAttachments.displayName(f)];

  test('two companies with the same document id keep their own files', () async {
    const a = BillFiles('apexbooks'), b = BillFiles('apexbooks_c2');
    await a.add(1, 'a.pdf', [1]);
    await b.add(1, 'b.pdf', [2]);
    expect(await names('apexbooks', 1), ['a.pdf']);
    expect(await names('apexbooks_c2', 1), ['b.pdf']);
    await a.clear(1);
    expect(await names('apexbooks', 1), isEmpty);
    expect(await names('apexbooks_c2', 1), ['b.pdf']);
  });

  group('files shared by document id', () {
    /// A company's books holding documents with [ids].
    Future<AppDatabase> books(List<int> ids) async {
      final db = memoryDb();
      for (final id in ids) {
        await db.into(db.txns).insert(TxnsCompanion.insert(
            id: Value(id), type: TxnType.purchaseBill.name, date: DateTime(2026, 12, 1)));
      }
      return db;
    }

    void shared(int id, String name) => File('${root.path}/$id/100_$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(name);

    Future<CompanyManager> manager(CompanyDbOpener open) => CompanyManager.load(
        MemoryCompanyStore()
          ..companies = [
            Company(id: 'c1', dbName: 'apexbooks', createdAt: DateTime(2026)),
            Company(id: 'c2', dbName: 'apexbooks_c2', createdAt: DateTime(2026, 2)),
          ]
          ..current = 'c1',
        open);

    test('go to the company that has the document, or to each that does', () async {
      for (final id in [1, 2, 3, 4]) {
        shared(id, 'bill$id.pdf');
      }
      final first = await books([1, 3]);
      final second = await books([2, 3]);
      AppDatabase open(Company c) => c.id == 'c1' ? first : second;
      final m = await manager(open);
      await moveSharedBillFiles(m, open);

      expect(await names('apexbooks', 1), ['bill1.pdf']);
      expect(await names('apexbooks_c2', 1), isEmpty);
      expect(await names('apexbooks', 2), isEmpty);
      expect(await names('apexbooks_c2', 2), ['bill2.pdf']);
      // Both have document 3, so neither loses it.
      expect(await names('apexbooks', 3), ['bill3.pdf']);
      expect(await names('apexbooks_c2', 3), ['bill3.pdf']);
      // Nobody has document 4: kept, but shown to no one.
      expect(await names('unclaimed', 4), ['bill4.pdf']);
      expect(Directory('${root.path}/1').existsSync(), isFalse);

      // A second start leaves everything as it is.
      await BillFiles('apexbooks').clear(3);
      await moveSharedBillFiles(m, open);
      expect(await names('apexbooks', 3), isEmpty);
      expect(await names('apexbooks_c2', 3), ['bill3.pdf']);
      m.dispose();
    });

    test('are also copied to a company whose books cannot be read', () async {
      shared(1, 'bill1.pdf');
      final first = await books([1]);
      AppDatabase open(Company c) => c.id == 'c1' ? first : throw StateError('locked');
      final m = await manager(open);
      await moveSharedBillFiles(m, open);
      expect(await names('apexbooks', 1), ['bill1.pdf']);
      expect(await names('apexbooks_c2', 1), ['bill1.pdf']);
      m.dispose();
    });
  });
}
