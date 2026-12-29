import 'package:drift/drift.dart';

import '../../core/format.dart';
import '../books.dart';
import '../business.dart';
import '../db.dart';
import '../item_costs.dart' show StockQty;
import '../txn_type.dart';

/// What an import from another app (Vyapar, or the old server-based
/// ApexBooks) will write, plus the figures the source app itself had, so the
/// result can be checked after writing.

/// One comparison between the source app's figure and ApexBooks' result.
class ImportCheck {
  ImportCheck(this.label, this.expected, this.actual, {this.detail = '', this.isCount = false});
  final String label;
  final double expected;
  final double actual;
  final String detail;

  /// A count (documents, parties) rather than an amount of money.
  final bool isCount;
  bool get ok => (expected - actual).abs() < 0.015;
}

/// A difference found for one party, item or account.
class ImportMismatch {
  ImportMismatch(this.name, this.expected, this.actual);
  final String name;
  final double expected;
  final double actual;
}

class ImportReport {
  ImportReport(this.checks, this.partyMismatches, this.stockMismatches, [this.accountMismatches = const []]);
  final List<ImportCheck> checks;
  final List<ImportMismatch> partyMismatches;
  final List<ImportMismatch> stockMismatches;
  final List<ImportMismatch> accountMismatches;
  bool get allOk => checks.every((c) => c.ok);
}

/// Everything that will be written, plus what the source says the result
/// should be.
class ImportPlan {
  ImportPlan({required this.source, required this.settingKey});

  /// Name of the app the data comes from, as shown to the user ("Vyapar").
  final String source;

  /// Setting that records when the import happened, e.g. `import.vyapar.at`.
  final String settingKey;

  late BusinessProfile business;
  String? invoicePrefix;
  final accounts = <AccountsCompanion>[];
  final parties = <PartiesCompanion>[];
  final items = <ItemsCompanion>[];
  final txns = <TxnsCompanion>[];
  final lines = <TxnLinesCompanion>[];

  /// Which payment or note settles which invoice, where the source says so.
  final settlements = <SettlementsCompanion>[];

  /// Adds a link between two imported documents, in whichever order the
  /// source lists them. A null id is the party's opening balance. False when
  /// the two can't settle each other.
  bool settle(int? a, int? b, double amount) {
    if (amount <= 0 || (a == null && b == null)) return false;
    if (_typeById.length < txns.length) {
      for (final t in txns) {
        _typeById[t.id.value] = t.type.value;
      }
    }
    int rank(int? id) {
      if (id == null) return 0;
      final type = TxnType.parse(_typeById[id]!);
      return switch (type) {
        TxnType.saleInvoice => 1,
        TxnType.purchaseBill => 2,
        TxnType.paymentIn || TxnType.paymentOut || TxnType.saleReturn || TxnType.purchaseReturn => 3,
        _ => -1,
      };
    }

    final ra = rank(a), rb = rank(b);
    if (ra < 0 || rb < 0 || ra == rb) return false;
    final source = ra > rb ? a! : b!;
    settlements.add(SettlementsCompanion.insert(
        sourceId: source, docId: Value(source == a ? b : a), amount: Value(round2(amount))));
    return true;
  }

  final _typeById = <int, String>{};

  /// Extra settings to write with the business profile.
  final settings = <String, String>{};

  /// Counts of imported documents by ApexBooks label.
  final counts = <String, int>{};

  /// Things left out or changed on the way in, in plain words.
  final notes = <String>[];

  /// The source's own current balance per party (receivable positive), by new id.
  final expectedPartyBalance = <int, double>{};

  /// The source's own stock per product, by new id.
  final expectedStock = <int, double>{};

  /// The source's own balance per cash or bank account, by new id. Empty
  /// when the source doesn't say.
  final expectedAccountBalance = <int, double>{};

  /// Sum of source totals per ApexBooks type, for the totals check.
  final expectedTotals = <TxnType, double>{};

  /// Payments made up on the way in (for example invoice money paid into a
  /// second account). The source counts them elsewhere, so they stay out of
  /// the payment totals.
  final splitPaymentIds = <int>{};

  /// Output GST on sale invoices as the source stored it.
  double expectedSalesTax = 0;

  String get businessName => business.name;
  int get documentCount => txns.length;

  void count(String label, [int by = 1]) => counts[label] = (counts[label] ?? 0) + by;
}

/// Replaces everything in the books with [plan], in one transaction. App
/// preferences such as the theme are kept; the business profile, numbering
/// and data are replaced.
Future<void> applyImport(AppDatabase db, ImportPlan plan) async {
  await db.transaction(() async {
    await db.delete(db.settlements).go();
    await db.delete(db.txnLines).go();
    await db.delete(db.stockAdjustments).go();
    await db.delete(db.txns).go();
    await db.delete(db.items).go();
    await db.delete(db.parties).go();
    await db.delete(db.accounts).go();
    await (db.delete(db.appSettings)..where((s) => s.key.like('prefix.%'))).go();
    await db.batch((b) {
      b.insertAll(db.accounts, plan.accounts);
      b.insertAll(db.parties, plan.parties);
      b.insertAll(db.items, plan.items);
      b.insertAll(db.txns, plan.txns);
      b.insertAll(db.txnLines, plan.lines);
      b.insertAll(db.settlements, plan.settlements);
      final settings = {
        ...plan.business.toMap(),
        if (plan.business.signatureImage.isNotEmpty) 'invoice.signature': plan.business.signatureImage,
        if ((plan.invoicePrefix ?? '').isNotEmpty) 'prefix.${TxnType.saleInvoice.name}': plan.invoicePrefix!,
        ...plan.settings,
        plan.settingKey: DateTime.now().toIso8601String(),
      };
      for (final e in settings.entries) {
        b.insert(
          db.appSettings,
          AppSettingsCompanion.insert(key: e.key, value: e.value),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
  });
}

/// Recomputes balances, stock and totals from what is now in the books and
/// compares them with the figures stored in the source file.
Future<ImportReport> checkImport(AppDatabase db, ImportPlan plan) async {
  final parties = await db.select(db.parties).get();
  final items = await db.select(db.items).get();
  final accounts = await db.select(db.accounts).get();
  final txns = await db.select(db.txns).get();
  final lines = await db.select(db.txnLines).get();
  final source = plan.source;

  final balances = partyBalances(parties, txns);
  final partyMismatches = <ImportMismatch>[];
  var expectedRecv = 0.0, actualRecv = 0.0, expectedPay = 0.0, actualPay = 0.0;
  for (final p in parties) {
    final exp = plan.expectedPartyBalance[p.id] ?? 0;
    final act = balances[p.id] ?? 0;
    if (exp > 0) {
      expectedRecv += exp;
    } else {
      expectedPay -= exp;
    }
    if (act > 0) {
      actualRecv += act;
    } else {
      actualPay -= act;
    }
    if ((exp - act).abs() >= 0.015) partyMismatches.add(ImportMismatch(p.name, exp, act));
  }

  final movements = <int, double>{};
  final byId = {for (final t in txns) t.id: t};
  for (final l in lines) {
    final t = byId[l.txnId];
    if (t == null || l.itemId == null || !isActive(t)) continue;
    final sign = typeOf(t).stockSign;
    if (sign != 0) movements[l.itemId!] = (movements[l.itemId!] ?? 0) + sign * l.stockQty;
  }
  final stock = stockLevels(items, movements, const {});
  final stockMismatches = <ImportMismatch>[];
  for (final i in items) {
    final exp = plan.expectedStock[i.id];
    if (exp == null) continue;
    final act = round2(stock[i.id] ?? 0);
    if ((exp - act).abs() >= 0.005) stockMismatches.add(ImportMismatch(i.name, exp, act));
  }

  final accountMismatches = <ImportMismatch>[];
  var expectedMoney = 0.0, actualMoney = 0.0;
  if (plan.expectedAccountBalance.isNotEmpty) {
    final money = accountBalances(accounts, txns);
    for (final a in accounts) {
      final exp = plan.expectedAccountBalance[a.id] ?? 0;
      final act = money[a.id] ?? 0;
      expectedMoney += exp;
      actualMoney += act;
      if ((exp - act).abs() >= 0.015) accountMismatches.add(ImportMismatch(a.name, exp, act));
    }
  }

  double totalOf(TxnType type) =>
      round2(txns.where((t) => t.type == type.name && t.status != 'cancelled').fold(0.0, (x, t) => x + t.total));
  final salesTax = round2(
    txns
        .where((t) => t.type == TxnType.saleInvoice.name && t.status != 'cancelled')
        .fold(0.0, (x, t) => x + t.cgst + t.sgst + t.igst),
  );

  final checks = <ImportCheck>[
    ImportCheck('Documents brought in', plan.txns.length.toDouble(), txns.length.toDouble(), isCount: true),
    ImportCheck('Total receivable from customers', round2(expectedRecv), round2(actualRecv)),
    ImportCheck('Total payable to suppliers', round2(expectedPay), round2(actualPay)),
    ImportCheck(
      'Parties whose balance matches $source',
      parties.length.toDouble(),
      (parties.length - partyMismatches.length).toDouble(),
      isCount: true,
    ),
    ImportCheck(
      'Items whose stock matches $source',
      plan.expectedStock.length.toDouble(),
      (plan.expectedStock.length - stockMismatches.length).toDouble(),
      isCount: true,
    ),
    if (plan.expectedAccountBalance.isNotEmpty) ...[
      ImportCheck('Cash and bank, all accounts', round2(expectedMoney), round2(actualMoney)),
      ImportCheck(
        'Accounts whose balance matches $source',
        accounts.length.toDouble(),
        (accounts.length - accountMismatches.length).toDouble(),
        isCount: true,
      ),
    ],
    for (final type in [
      TxnType.saleInvoice,
      TxnType.purchaseBill,
      TxnType.saleReturn,
      TxnType.purchaseReturn,
      TxnType.paymentIn,
      TxnType.paymentOut,
      TxnType.expense,
      TxnType.otherIncome,
    ])
      if (plan.expectedTotals.containsKey(type))
        ImportCheck(
          '${type.label} total',
          plan.expectedTotals[type]!,
          type.isPayment
              ? round2(
                  txns
                      .where((t) => t.type == type.name && !plan.splitPaymentIds.contains(t.id))
                      .fold(0.0, (x, t) => x + t.total),
                )
              : totalOf(type),
        ),
    if (plan.expectedSalesTax != 0) ImportCheck('GST on sale invoices', plan.expectedSalesTax, salesTax),
  ];
  return ImportReport(checks, partyMismatches, stockMismatches, accountMismatches);
}
