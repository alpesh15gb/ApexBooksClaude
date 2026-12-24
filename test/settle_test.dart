// What settles what: dues per invoice and bill, links chosen by the user,
// statements and removing parties and accounts.
import 'dart:math';

import 'package:apexbooks/core/format.dart';
import 'package:apexbooks/data/books.dart';
import 'package:apexbooks/data/db.dart';
import 'package:apexbooks/data/providers.dart';
import 'package:apexbooks/data/repos.dart';
import 'package:apexbooks/data/txn_type.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late TxnRepo repo;
  late int cash;
  var day = 0;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = TxnRepo(db);
    cash = await db.cashAccountId();
    day = 0;
  });
  tearDown(() => db.close());

  Future<int> party({String type = 'customer', double opening = 0}) => PartyRepo(db)
      .save(PartiesCompanion.insert(name: 'Kaveri', partyType: Value(type), openingBalance: Value(opening)));

  Future<int> doc(int partyId, TxnType type, double total,
          {double paid = 0, double discount = 0, List<SettleLink>? settles, int? id, DateTime? date}) =>
      repo.save(
        TxnsCompanion(
          id: id == null ? const Value.absent() : Value(id),
          type: Value(type.name),
          date: Value(date ?? DateTime(2026, 11, 1).add(Duration(days: day++))),
          partyId: Value(partyId),
          total: Value(total),
          paid: Value(type.isPayment ? total : paid),
          discount: Value(discount),
          accountId: Value(type == TxnType.expense ? null : cash),
        ),
        const [],
        settles: settles,
      );

  Future<BooksSnapshot> books() async {
    final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(c.dispose);
    return c.read(snapshotProvider.future);
  }

  /// Open dues less unused credit is the party balance, always.
  void check(BooksSnapshot s, int partyId) {
    var v = (s.settled.opening[partyId] ?? 0) - (s.settled.unused[partyId] ?? 0);
    for (final t in s.txns.where((t) => t.partyId == partyId && isActive(t))) {
      final due = s.dueOf(t);
      expect(due, greaterThanOrEqualTo(0));
      v += t.type == TxnType.saleInvoice.name ? due : -due;
    }
    expect(v, closeTo(s.partyBalance[partyId]!, 0.011));
  }

  group('without links', () {
    test('an opening advance pays the first invoices', () async {
      final p = await party(opening: -600);
      final a = await doc(p, TxnType.saleInvoice, 500);
      final b = await doc(p, TxnType.saleInvoice, 500);
      final s = await books();
      expect((s.dues[a], s.dues[b]), (0, 400));
      expect(s.settledBy(a).single.sourceId, isNull);
      check(s, p);
    });

    test('a refund uses up the credit it gives back', () async {
      final p = await party();
      final a = await doc(p, TxnType.saleInvoice, 1000);
      await doc(p, TxnType.paymentIn, 1500);
      await doc(p, TxnType.paymentOut, 500);
      final b = await doc(p, TxnType.saleInvoice, 300);
      final s = await books();
      expect((s.dues[a], s.dues[b]), (0, 300));
      check(s, p);
    });

    test('the same for a supplier', () async {
      final p = await party(type: 'supplier', opening: 600);
      final a = await doc(p, TxnType.purchaseBill, 500);
      final b = await doc(p, TxnType.purchaseBill, 500);
      await doc(p, TxnType.paymentOut, 700);
      await doc(p, TxnType.paymentIn, 300);
      final s = await books();
      expect((s.dues[a], s.dues[b]), (0, 0));
      expect(s.settled.unused[p], 0);
      check(s, p);
    });

    test('an opening balance left over settles the other side of a customer who also supplies', () async {
      final p = await party(type: 'both', opening: 800);
      final bill = await doc(p, TxnType.purchaseBill, 500);
      final s = await books();
      expect(s.dues[bill], 0);
      expect(s.settled.opening[p], 300);
      check(s, p);
    });

    test('an expense that was not paid is owed until a payment settles it', () async {
      final p = await party(type: 'supplier');
      final e = await doc(p, TxnType.expense, 900);
      var s = await books();
      expect((s.dues[e], s.partyBalance[p], s.accountBalance[cash]), (900, -900, 0));
      expect(partyLedger(s.partyById[p]!, s.txns).last.balance, -900);
      await doc(p, TxnType.paymentOut, 900);
      s = await books();
      expect((s.dues[e], s.partyBalance[p]), (0, 0));
      check(s, p);
    });
  });

  group('with links', () {
    test('a payment settles the chosen invoice, then the oldest', () async {
      final p = await party();
      final a = await doc(p, TxnType.saleInvoice, 1000);
      final b = await doc(p, TxnType.saleInvoice, 500);
      final pay = await doc(p, TxnType.paymentIn, 700, settles: [(docId: b, amount: 500)]);
      final s = await books();
      expect((s.dues[a], s.dues[b]), (800, 0));
      expect([for (final l in s.settles(pay)) (l.docId, l.amount, l.chosen)], [(b, 500, true), (a, 200, false)]);
      check(s, p);
    });

    test('an invoice reduced below what was chosen frees the rest', () async {
      final p = await party();
      final a = await doc(p, TxnType.saleInvoice, 1000);
      final b = await doc(p, TxnType.saleInvoice, 500);
      await doc(p, TxnType.paymentIn, 500, settles: [(docId: b, amount: 500)]);
      await doc(p, TxnType.saleInvoice, 200, id: b);
      final s = await books();
      expect((s.dues[a], s.dues[b]), (700, 0));
      check(s, p);
    });

    test('cancel, bin, restore and delete of either document', () async {
      final p = await party();
      final a = await doc(p, TxnType.saleInvoice, 1000);
      final b = await doc(p, TxnType.saleInvoice, 500);
      final pay = await doc(p, TxnType.paymentIn, 500, settles: [(docId: b, amount: 500)]);
      await repo.setStatus(b, 'cancelled');
      expect((await books()).dues[a], 500);
      await repo.setStatus(b, 'active');
      expect((await books()).dues[b], 0);
      await repo.delete(pay);
      expect((await books()).dues[b], 500);
      await repo.restore(pay);
      expect((await books()).dues[b], 0);
      // Saving again without links keeps them; an empty list removes them.
      await doc(p, TxnType.paymentIn, 500, id: pay);
      expect((await books()).dues[b], 0);
      await doc(p, TxnType.paymentIn, 500, id: pay, settles: []);
      expect((await books()).dues[b], 500);
      await doc(p, TxnType.paymentIn, 500, id: pay, settles: [(docId: b, amount: 500)]);
      await repo.delete(b);
      await repo.deleteForever(b);
      expect(await repo.settlements(), isEmpty);
      check(await books(), p);
    });

    test('a link to a document of another party is ignored', () async {
      final p = await party(), q = await party();
      final a = await doc(p, TxnType.saleInvoice, 100);
      final other = await doc(q, TxnType.saleInvoice, 100);
      await doc(p, TxnType.paymentIn, 100, settles: [(docId: other, amount: 100)]);
      final s = await books();
      expect((s.dues[a], s.dues[other]), (0, 100));
    });

    test('a return stays with its invoice, even one already paid', () async {
      final p = await party();
      final a = await doc(p, TxnType.saleInvoice, 1000);
      final b = await doc(p, TxnType.saleInvoice, 500);
      final note = await doc(p, TxnType.saleReturn, 200, settles: [(docId: b, amount: 200)]);
      final empty = await doc(p, TxnType.saleReturn, 50, settles: [(docId: b, amount: 0)]);
      final s = await books();
      expect((s.dues[a], s.dues[b]), (950, 300));
      expect([for (final t in await repo.returnsOf(b)) t.id], [note, empty]);
      await repo.setStatus(note, 'cancelled');
      expect([for (final t in await repo.returnsOf(b)) t.id], [empty]);
      expect(await repo.returnsOf(a), isEmpty);
    });

    test('money kept as an advance waits until it is used', () async {
      for (final (kind, docType, payType) in [
        ('customer', TxnType.saleInvoice, TxnType.paymentIn),
        ('supplier', TxnType.purchaseBill, TxnType.paymentOut),
        ('both', TxnType.saleInvoice, TxnType.paymentIn),
      ]) {
        final p = await party(type: kind);
        final a = await doc(p, docType, 1000);
        final pay = await doc(p, payType, 600, settles: [(docId: a, amount: 200), (docId: null, amount: 0)]);
        final b = await doc(p, docType, 300);
        var s = await books();
        expect((s.dues[a], s.dues[b], s.settled.free[pay]), (800, 300, 400), reason: kind);
        check(s, p);
        final parts = s.advancesFor(s.txnById[b]!);
        expect(parts, [(sourceId: pay, amount: 400)]);
        await repo.useAdvance(b, [(sourceId: pay, amount: 300)]);
        s = await books();
        expect((s.dues[a], s.dues[b], s.settled.free[pay]), (800, 0, 100), reason: kind);
        // Given back as a refund, nothing is left to use.
        await doc(p, payType == TxnType.paymentIn ? TxnType.paymentOut : TxnType.paymentIn, 100);
        s = await books();
        if (kind != 'both') expect(s.advancesFor(s.txnById[a]!), isEmpty);
        check(s, p);
      }
    });

    test('a payment can be put on the opening balance', () async {
      final p = await party(opening: 400);
      final a = await doc(p, TxnType.saleInvoice, 300);
      await doc(p, TxnType.paymentIn, 300, settles: [(docId: a, amount: 300)]);
      var s = await books();
      expect((s.dues[a], s.settled.opening[p]), (0, 400));
      await doc(p, TxnType.paymentIn, 100, settles: [(docId: null, amount: 100)]);
      s = await books();
      expect(s.settled.opening[p], 300);
      check(s, p);
    });

    test('bills are set off against invoices and can be put back', () async {
      final p = await party(type: 'both');
      final a = await doc(p, TxnType.saleInvoice, 1000);
      final x = await doc(p, TxnType.purchaseBill, 300);
      final y = await doc(p, TxnType.purchaseBill, 900);
      final pairs = planSetOff([(x, 300), (y, 900)], [(a, 1000)]);
      expect(pairs, [(billId: x, invoiceId: a, amount: 300), (billId: y, invoiceId: a, amount: 700)]);
      await repo.setOff(pairs);
      var s = await books();
      expect((s.dues[a], s.dues[x], s.dues[y]), (0, 0, 200));
      expect(s.partyBalance[p], -200);
      check(s, p);
      await repo.undoSetOff([x, y]);
      s = await books();
      expect((s.dues[a], s.dues[x], s.dues[y]), (1000, 300, 900));
    });
  });

  test('a discount counts towards the dues but not as money', () async {
    final p = await party();
    final a = await doc(p, TxnType.saleInvoice, 10050);
    await doc(p, TxnType.paymentIn, 10050, discount: 50);
    final s = await books();
    expect((s.dues[a], s.partyBalance[p], s.accountBalance[cash]), (0, 0, 10000));
  });

  test('open dues less unused credit is the balance, whatever happens', () async {
    final r = Random(7);
    const kinds = [
      TxnType.saleInvoice, TxnType.saleInvoice, TxnType.purchaseBill, TxnType.paymentIn, TxnType.paymentOut, //
      TxnType.saleReturn, TxnType.purchaseReturn, TxnType.expense,
    ];
    for (var round = 0; round < 45; round++) {
      final p = await party(type: ['customer', 'supplier', 'both'][round % 3], opening: r.nextInt(5) * 250.0 - 500);
      final ids = <int>[];
      for (var i = 0; i < 9; i++) {
        final type = kinds[r.nextInt(kinds.length)];
        final total = round2(r.nextInt(90000) / 100 + 1);
        // Now and then more was paid than the total.
        final paid = type.hasItems && r.nextBool() ? round2(total * r.nextInt(13) / 10) : 0.0;
        final links = [
          for (final id in ids)
            if (r.nextInt(4) == 0) (docId: r.nextInt(8) == 0 ? null : id, amount: round2(r.nextInt(60000) / 100)),
          if (r.nextInt(3) == 0) (docId: null, amount: 0.0),
        ];
        ids.add(await doc(p, type, total, paid: paid, settles: links));
      }
      check(await books(), p);
    }
  });

  group('statements count the whole last day', () {
    final from = DateTime(2026, 11, 1), to = DateTime(2026, 11, 30);
    test('party and account', () async {
      final p = await party();
      await doc(p, TxnType.paymentIn, 100, date: DateTime(2026, 11, 30, 15));
      await doc(p, TxnType.paymentIn, 7, date: DateTime(2026, 12, 1));
      await doc(p, TxnType.paymentIn, 40, date: DateTime(2026, 10, 31, 23));
      final s = await books();
      final account = accountStatement(s.accountById[cash]!, s.txns, from: from, to: to);
      expect([for (final e in account) e.balance], [40, 140]);
      final ledger = partyLedger(s.partyById[p]!, s.txns, from: from, to: to);
      expect([for (final e in ledger) e.balance], [-40, -140]);
    });
  });

  group('removing', () {
    test('a party with a balance is refused, a settled one is hidden and comes back', () async {
      final p = await party();
      await doc(p, TxnType.saleInvoice, 100);
      await expectLater(PartyRepo(db).delete(p), throwsA(isA<HasBalance>().having((e) => e.balance, 'balance', 100)));
      await doc(p, TxnType.paymentIn, 100);
      expect(await PartyRepo(db).delete(p), isFalse);
      expect((await books()).parties, isEmpty);
      await PartyRepo(db).unhide(p);
      expect((await books()).parties.single.id, p);
      final opening = await party(opening: 5);
      await expectLater(PartyRepo(db).delete(opening), throwsA(isA<HasBalance>()));
    });

    test('an account with money is refused; a removed one keeps its name on old payments', () async {
      final bank = await AccountRepo(db).save(AccountsCompanion.insert(name: 'HDFC', openingBalance: const Value(100)));
      await expectLater(AccountRepo(db).deactivate(bank), throwsA(isA<HasBalance>()));
      await repo.save(
          TxnsCompanion.insert(
              type: 'transfer', date: DateTime(2026, 11, 1), total: const Value(100), accountId: Value(bank), toAccountId: Value(cash)),
          const []);
      await AccountRepo(db).deactivate(bank);
      final s = await books();
      expect(s.accounts.any((a) => a.id == bank), isFalse);
      expect(s.accountById[bank]!.name, 'HDFC (removed)');
      await AccountRepo(db).unhide(bank);
      expect((await books()).accountById[bank]!.name, 'HDFC');
    });
  });
}
