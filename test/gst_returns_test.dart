import 'dart:convert';
import 'dart:io';

import 'package:apexbooks/data/backup.dart';
import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/business.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/gst_filing.dart';
import 'package:apexbooks/data/gst_reports.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

final _from = DateTime(2026, 11), _to = DateTime(2026, 11, 30);

void main() {
  late AppDatabase db;
  late TxnRepo repo;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = TxnRepo(db);
  });
  tearDown(() => db.close());

  Future<int> doc(TxnType type, List<(double taxable, double rate)> lines,
      {String gstin = '',
      bool inter = false,
      int number = 1,
      String ref = '',
      DateTime? date,
      int? itemId,
      double charges = 0,
      int? id}) {
    double tax((double, double) l) => l.$1 * l.$2 / 100;
    final taxable = lines.fold(0.0, (a, l) => a + l.$1), t = lines.fold(0.0, (a, l) => a + tax(l));
    return repo.save(
      TxnsCompanion(
        id: id == null ? const Value.absent() : Value(id),
        type: Value(type.name),
        prefix: Value('${type.defaultPrefix}-'),
        number: Value(number),
        date: Value(date ?? DateTime(2026, 11, 5)),
        partyGstin: Value(gstin),
        placeOfSupply: Value(inter ? '29' : '27'),
        interState: Value(inter),
        refNo: Value(ref),
        taxable: Value(taxable),
        igst: Value(inter ? t : 0),
        cgst: Value(inter ? 0 : t / 2),
        sgst: Value(inter ? 0 : t / 2),
        additionalCharges: Value(charges),
        total: Value(taxable + t + charges),
      ),
      [
        for (final l in lines)
          TxnLinesCompanion.insert(
            txnId: 0,
            itemId: Value(itemId),
            name: 'Line ${l.$2}',
            rate: Value(l.$1),
            taxRate: Value(l.$2),
            taxable: Value(l.$1),
            igst: Value(inter ? tax(l) : 0),
            cgst: Value(inter ? 0 : tax(l) / 2),
            sgst: Value(inter ? 0 : tax(l) / 2),
            total: Value(l.$1 + tax(l)),
          ),
      ],
    );
  }

  Future<Gstr1Report> g1() async => buildGstr1(await repo.all(), await repo.allLines(),
      from: _from, to: _to, businessState: '27', deleted: await repo.deleted());

  group('set-off', () {
    TaxHeads h(double i, double c, double s) => (igst: i, cgst: c, sgst: s);

    test('IGST credit is shared so nothing is paid when the credit covers the tax', () {
      final r = setOffCredit(h(0, 180, 180), h(360, 0, 0));
      expect(r.payable, h(0, 0, 0));
      expect(r.left, h(0, 0, 0));
      expect(setOffCredit(h(0, 180, 180), h(180, 180, 0)).payable, h(0, 0, 0));
      expect(setOffCredit(h(0, 180, 180), h(180, 0, 180)).payable, h(0, 0, 0));
    });
    test('IGST credit is used up before CGST and SGST credit', () {
      final r = setOffCredit(h(100, 50, 50), h(150, 50, 50));
      expect(r.payable, h(0, 0, 0));
      expect(r.left.igst, 0);
      expect(r.left.cgst + r.left.sgst, 50);
    });
    test('CGST and SGST credit pay IGST but never each other', () {
      expect(setOffCredit(h(0, 100, 0), h(0, 0, 100)).payable, h(0, 100, 0));
      expect(setOffCredit(h(100, 0, 0), h(0, 60, 60)), (payable: h(0, 0, 0), left: h(0, 0, 20)));
    });
    test('never pays more than the least possible', () {
      double pos(double v) => v > 0 ? v : 0;
      const v = [0.0, 40.0, 100.0, 250.0];
      for (final oi in v) {
        for (final oc in v) {
          for (final os in v) {
            for (final ci in v) {
              for (final cc in v) {
                for (final cs in v) {
                  final p = setOffCredit(h(oi, oc, os), h(ci, cc, cs)).payable;
                  // Best over every way of sharing the IGST credit.
                  final left = pos(ci - oi), needI = pos(oi - ci);
                  var best = double.infinity;
                  for (var x = 0.0; x <= left; x += 10) {
                    final c = oc - (x < oc ? x : oc), s = os - ((left - x) < os ? left - x : os);
                    final cash = pos(c - cc) + pos(s - cs) + pos(needI - pos(cc - c) - pos(cs - s));
                    if (cash < best) best = cash;
                  }
                  expect(p.igst + p.cgst + p.sgst, closeTo(best, 0.001), reason: '$oi $oc $os / $ci $cc $cs');
                }
              }
            }
          }
        }
      }
    });
  });

  group('GSTR-1', () {
    test('counts every sale once, 0% sales included', () async {
      const reg = '27AAPFU0939F1ZV';
      await doc(TxnType.saleInvoice, [(1000, 18), (200, 0)], gstin: reg);
      await doc(TxnType.saleInvoice, [(300, 0)], number: 2);
      await doc(TxnType.saleInvoice, [(150000, 18), (500, 0)], number: 3, inter: true);
      await doc(TxnType.saleInvoice, [(400, 5)], number: 4);
      await doc(TxnType.saleReturn, [(100, 18), (50, 0)], gstin: reg);
      final r = await g1();
      expect(r.b2b.single.byRate.keys, [18]);
      expect(r.b2cs.keys, [('27', 5.0)]);
      expect(r.nil, {NilKind.intraRegistered: 150, NilKind.intraUnregistered: 300, NilKind.interUnregistered: 500});
      expect(r.total.taxable, 1000 + 200 + 300 + 150500 + 400 - 150);
      expect(r.booksTaxable, r.total.taxable);
      expect(r.matchesBooks, isTrue);
      expect(r.hsnB2b.values.fold(0.0, (a, v) => a + v.taxable), 1050);
      expect(r.hsnB2c.values.fold(0.0, (a, v) => a + v.taxable), 151200);
    });

    test('a return against a large interstate invoice is listed on its own', () async {
      await doc(TxnType.saleInvoice, [(150000, 18)], number: 9, inter: true, date: DateTime(2026, 10, 3));
      await doc(TxnType.saleReturn, [(1000, 18)], inter: true, ref: 'INV-9');
      await doc(TxnType.saleReturn, [(500, 18)], inter: true, number: 2);
      final r = await g1();
      expect(r.cdnur.single.txn.number, 1);
      expect(r.b2cs[('29', 18.0)]!.taxable, -500);
      expect(r.matchesBooks, isTrue);
    });

    test('documents issued lists each run of numbers, deleted ones as cancelled', () async {
      for (var n = 1; n <= 4; n++) {
        await doc(TxnType.saleInvoice, [(100, 18)], number: n);
      }
      await doc(TxnType.saleReturn, [(100, 18)]);
      final all = await repo.all();
      int id(int n) => all.firstWhere((t) => t.number == n && t.type == 'saleInvoice').id;
      await repo.setStatus(id(2), 'cancelled');
      await repo.delete(id(4));
      final r = await g1();
      expect([for (final s in r.series) (s.label, s.firstNumber, s.lastNumber, s.total, s.cancelled, s.net)], [
        ('Invoices', 'INV-1', 'INV-4', 4, 2, 2),
        ('Credit notes', 'CN-1', 'CN-1', 1, 0, 1),
      ]);
    });

    test('points out missing HSN codes and GSTINs that do not fit the state', () async {
      await doc(TxnType.saleInvoice, [(100, 18)], gstin: '27AAPFU0939F1ZV', inter: true);
      await doc(TxnType.saleInvoice, [(100, 18)], gstin: '27AAPFU0939F1ZX', number: 2);
      final issues = gstr1Issues(await repo.all(), await repo.allLines(), from: _from, to: _to);
      expect(issues.map((i) => i.problem), containsAll([
        'No HSN or SAC code: Line 18.0',
        'The GSTIN is from Maharashtra, but the place of supply is Karnataka',
        'Check the GSTIN 27AAPFU0939F1ZX: GSTIN check digit does not match',
      ]));
    });
  });

  group('profit', () {
    Future<ProfitLoss> pl({bool registered = true}) async =>
        buildProfitLoss(await repo.all(), await repo.allLines(), await db.select(db.items).get(),
            from: _from, to: _to, registered: registered);

    test('GST that is claimed back is not an expense; other GST is', () async {
      await doc(TxnType.expense, [(1000, 18)], gstin: '27AAPFU0939F1ZV');
      await doc(TxnType.expense, [(100, 18)], number: 2);
      expect((await pl()).totalExpenses, 1118);
      expect((await pl(registered: false)).totalExpenses, 1298);
    });

    test('past profit stays when the purchase price changes', () async {
      await SettingsRepo(db).setMany({'business.gstin': '27AAPFU0939F1ZV'});
      final items = ItemRepo(db);
      final item = await items.save(
          ItemsCompanion.insert(name: 'Pen', purchasePrice: const Value(60), taxRate: const Value(18)));
      final id = await doc(TxnType.saleInvoice, [(100, 18)], itemId: item);
      expect((await pl()).costOfGoodsSold, 60);
      await items.save(ItemsCompanion(id: Value(item), purchasePrice: const Value(90)));
      expect((await pl()).costOfGoodsSold, 60);
      // Editing the invoice keeps the cost it was sold at.
      await doc(TxnType.saleInvoice, [(120, 18)], itemId: item, id: id);
      expect((await pl()).costOfGoodsSold, 60);
      // Sales saved before the cost was kept hold on to the old price too.
      await db.update(db.txnLines).write(const TxnLinesCompanion(unitCost: Value(null)));
      await items.save(ItemsCompanion(id: Value(item), purchasePrice: const Value(200)));
      expect((await pl()).costOfGoodsSold, 90);
    });

    test('cost includes GST when the business has no GSTIN', () async {
      final item = await ItemRepo(db)
          .save(ItemsCompanion.insert(name: 'Pen', purchasePrice: const Value(100), taxRate: const Value(18)));
      await doc(TxnType.saleInvoice, [(200, 0)], itemId: item);
      expect((await pl(registered: false)).costOfGoodsSold, 118);
    });
  });

  group('recycle bin', () {
    test('a deleted document counts nowhere, keeps its number and comes back as it was', () async {
      final est = await doc(TxnType.estimate, [(100, 18)]);
      final inv = await repo.save(
          (await repo.load(est))!.txn.toCompanion(false).copyWith(
              id: const Value.absent(), type: Value(TxnType.saleInvoice.name), prefix: const Value('INV-'), number: const Value(7)),
          const [],
          convertedFromId: est);
      await repo.delete(inv);
      expect((await repo.all()).map((t) => t.id), [est]);
      expect((await repo.all()).single.status, 'active', reason: 'the estimate is open again');
      expect((await repo.deleted()).single.id, inv);
      expect(await repo.nextNumber(TxnType.saleInvoice), 8);
      expect(await repo.numberTaken(TxnType.saleInvoice, 'INV-', 7), isTrue);
      await repo.restore(inv);
      expect(await repo.deleted(), isEmpty);
      expect((await repo.load(est))!.txn.status, 'converted');
      expect((await repo.history(inv)).map((e) => e.action), ['created', 'deleted', 'restored']);
      await repo.delete(inv);
      await repo.deleteForever(inv);
      expect(await repo.load(inv), isNull);
      expect((await repo.load(est))!.txn.linkedTxnId, isNull);
    });

    test('a cancelled document comes back cancelled, and its lines are left out meanwhile', () async {
      final id = await doc(TxnType.saleInvoice, [(100, 18)]);
      await repo.setStatus(id, 'cancelled');
      await repo.delete(id);
      expect(isDeleted((await repo.load(id))!.txn), isTrue);
      expect(await repo.allLines(), isEmpty);
      await repo.restore(id);
      expect((await repo.load(id))!.txn.status, 'cancelled');
    });

    test('edits are written down in words', () async {
      final id = await doc(TxnType.saleInvoice, [(100, 18)]);
      await doc(TxnType.saleInvoice, [(100, 18)], id: id);
      await doc(TxnType.saleInvoice, [(200, 18), (50, 5)], id: id);
      final h = await repo.history(id);
      expect(h.map((e) => e.action), ['created', 'edited'], reason: 'saving without a change is not an edit');
      expect(h.last.detail, 'Total ₹118.00 to ₹288.50. Added Line 5.0. Line 18.0 rate ₹100.00 to ₹200.00');
    });
  });

  test('numbering starts again only for the prefix the user chose', () async {
    await doc(TxnType.saleInvoice, [(1, 0)], number: 41);
    expect(await repo.nextNumber(TxnType.saleInvoice, prefix: '26-27/'), 42);
    await repo.restartNumbering(TxnType.saleInvoice, '26-27/');
    expect(await repo.nextNumber(TxnType.saleInvoice, prefix: '26-27/'), 1);
    expect(await repo.nextNumber(TxnType.saleInvoice, prefix: 'INV-'), 42);
  });

  test('credit brought forward runs on from the month it was typed for', () async {
    await doc(TxnType.saleInvoice, [(1000, 18)], date: DateTime(2026, 10, 9));
    final s = {openingCreditKey(DateTime(2026, 10)): encodeCredit((igst: 300, cgst: 0, sgst: 0))};
    final txns = await repo.all(), lines = await repo.allLines();
    final nov = openingCredit(s, DateTime(2026, 11), txns, lines, businessState: '27');
    expect(nov.credit, (igst: 120, cgst: 0, sgst: 0));
    expect(nov.typed, isFalse);
    expect(nov.since, DateTime(2026, 10));
    expect(openingCredit(s, DateTime(2026, 9), txns, lines, businessState: '27').credit, noCredit);
    // Only a quarterly filer has one return for three months.
    expect(filingMonths(DateTime(2026, 10), DateTime(2026, 12, 31)), isEmpty);
    expect(filingMonths(DateTime(2026, 10), DateTime(2026, 12, 31), quarterly: true).length, 3);
    expect(filingMonths(DateTime(2026, 10), DateTime(2026, 10, 31), quarterly: true), isEmpty);
    expect(filingMonths(DateTime(2026, 10), DateTime(2026, 10, 31)).length, 1);
    expect(filingMonths(DateTime(2026, 10, 2), DateTime(2026, 10, 31)), isEmpty);
    expect(filedReturns({GstReturn.gstr1.key(DateTime(2026, 11)): '2026-12-10'}, TxnType.saleInvoice, DateTime(2026, 11, 20)),
        ['GSTR-1 for Nov 2026']);
  });

  test('credit runs on from the first month with documents when nothing was typed', () async {
    const gstin = '27AAPFU0939F1ZV';
    await doc(TxnType.purchaseBill, [(5000, 18)], gstin: gstin, date: DateTime(2026, 9, 3));
    await doc(TxnType.saleInvoice, [(1000, 18)], date: DateTime(2026, 9, 9));
    await doc(TxnType.saleInvoice, [(2000, 18)], number: 2, date: DateTime(2026, 10, 9));
    final txns = await repo.all(), lines = await repo.allLines();
    TaxHeads at(int month, [Map<String, String> s = const {}]) =>
        openingCredit(s, DateTime(2026, month), txns, lines, businessState: '27').credit;
    // 450 of credit a head: 90 used in September, 180 in October.
    expect(at(9), noCredit);
    expect(at(10), (igst: 0, cgst: 360, sgst: 360));
    expect(at(11), (igst: 0, cgst: 180, sgst: 180));
    expect(openingCredit(const {}, DateTime(2026, 11), txns, lines, businessState: '27').since, isNull);
    // By quarter: September closes one, October opens the next.
    expect(at(10, {quarterlyKey: '1'}), (igst: 0, cgst: 360, sgst: 360));
    // What the user typed wins.
    expect(at(11, {openingCreditKey(DateTime(2026, 11)): encodeCredit((igst: 5, cgst: 0, sgst: 0))}).igst, 5);
  });

  test('GSTR-3B carries amounts below zero instead of dropping them', () async {
    const gstin = '27AAPFU0939F1ZV';
    await doc(TxnType.saleReturn, [(1000, 18)]);
    await doc(TxnType.purchaseReturn, [(500, 18)], gstin: gstin);
    final txns = await repo.all(), lines = await repo.allLines();
    final nov = buildGstr3b(txns, lines, from: _from, to: _to, businessState: '27');
    // Output is -90 a head and credit -45: the 45 to give back leaves -45.
    expect(sumHeads(nov.payable), 0);
    expect(nov.outputCarryForward, (igst: 0, cgst: 45, sgst: 45));
    expect(nov.itcCarryForward, noCredit);
    await doc(TxnType.saleInvoice, [(1000, 18)], date: DateTime(2026, 12, 4));
    final after = await repo.all(), afterLines = await repo.allLines();
    final o = openingCredit(const {}, DateTime(2026, 12), after, afterLines, businessState: '27');
    final dec = buildGstr3b(after, afterLines,
        from: DateTime(2026, 12), to: DateTime(2026, 12, 31), businessState: '27', opening: o.credit, openingOutput: o.output);
    expect(dec.payable, (igst: 0, cgst: 45, sgst: 45));
  });

  test('credit given back is paid when there is no credit left', () async {
    await doc(TxnType.purchaseReturn, [(500, 18)], gstin: '27AAPFU0939F1ZV');
    final r = buildGstr3b(await repo.all(), await repo.allLines(), from: _from, to: _to, businessState: '27');
    expect(r.payable, (igst: 0, cgst: 45, sgst: 45));
  });

  test('a backup keeps the bin and the history, and older backups still open', () async {
    final id = await doc(TxnType.saleInvoice, [(100, 18)]);
    await repo.delete(id);
    final data = await backupData(db);
    final other = AppDatabase(NativeDatabase.memory());
    addTearDown(other.close);
    await restoreBackup(other, jsonEncode(data));
    expect((await TxnRepo(other).deleted()).single.id, id);
    expect((await TxnRepo(other).history(id)).length, 2);
    data.remove('txnHistory');
    await restoreBackup(other, jsonEncode(data));
    expect(await TxnRepo(other).history(id), isEmpty);
  });

  test('a backup keeps which payment settles which invoice', () async {
    final inv = await doc(TxnType.saleInvoice, [(100, 18)]);
    final note = await doc(TxnType.saleReturn, [(100, 18)]);
    expect((await backupData(db)).containsKey('settlements'), isFalse, reason: 'unchanged books give the same data');
    await db.into(db.settlements).insert(SettlementsCompanion.insert(sourceId: note, docId: Value(inv)));
    final other = AppDatabase(NativeDatabase.memory());
    addTearDown(other.close);
    await restoreBackup(other, jsonEncode(await backupData(db)));
    final kept = (await other.select(other.settlements).get()).single;
    expect((kept.sourceId, kept.docId, kept.amount), (note, inv, 0));
    await eraseBooks(other);
    expect(await other.select(other.settlements).get(), isEmpty);
  });

  test('books from before this version are upgraded in place', () async {
    final dir = await Directory.systemTemp.createTemp('apex_v1');
    final file = File('${dir.path}/books.sqlite');
    // The same tables without what version 2 added.
    final made = AppDatabase(NativeDatabase(file));
    final id = await TxnRepo(made).save(
        TxnsCompanion.insert(type: 'saleInvoice', date: _from), [TxnLinesCompanion.insert(txnId: 0, name: 'Old line')]);
    await made.customStatement('ALTER TABLE txn_lines DROP COLUMN unit_cost');
    await made.customStatement('DROP TABLE txn_history');
    await made.customStatement('DROP TABLE settlements');
    await made.customStatement('PRAGMA user_version = 1');
    await made.close();
    final old = AppDatabase(NativeDatabase(file));
    final line = (await old.select(old.txnLines).get()).single;
    expect((line.name, line.unitCost), ('Old line', null));
    expect(await TxnRepo(old).history(id), isEmpty);
    expect(await old.select(old.settlements).get(), isEmpty);
    await TxnRepo(old).delete(id);
    expect((await TxnRepo(old).history(id)).single.action, 'deleted');
    await old.close();
    await dir.delete(recursive: true);
  });
}
