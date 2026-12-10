import 'dart:convert';

import 'db.dart';

const backupFormat = 'apexbooks-backup';
const backupVersion = 1;

/// Serialises every table to a JSON string.
Future<String> exportBackup(AppDatabase db) async {
  final data = {
    'format': backupFormat,
    'version': backupVersion,
    'schemaVersion': db.schemaVersion,
    'exportedAt': DateTime.now().toIso8601String(),
    'parties': [for (final r in await db.select(db.parties).get()) r.toJson()],
    'items': [for (final r in await db.select(db.items).get()) r.toJson()],
    'accounts': [for (final r in await db.select(db.accounts).get()) r.toJson()],
    'txns': [for (final r in await db.select(db.txns).get()) r.toJson()],
    'txnLines': [for (final r in await db.select(db.txnLines).get()) r.toJson()],
    'stockAdjustments': [for (final r in await db.select(db.stockAdjustments).get()) r.toJson()],
    'settings': [for (final r in await db.select(db.appSettings).get()) r.toJson()],
  };
  return const JsonEncoder.withIndent(' ').convert(data);
}

class BackupSummary {
  BackupSummary(this.parties, this.items, this.txns);
  final int parties;
  final int items;
  final int txns;
}

/// Checks a backup file without changing anything.
BackupSummary inspectBackup(String json) {
  final m = _decode(json);
  return BackupSummary(
    (m['parties'] as List).length,
    (m['items'] as List).length,
    (m['txns'] as List).length,
  );
}

Map<String, dynamic> _decode(String json) {
  final Object? decoded;
  try {
    decoded = jsonDecode(json);
  } on FormatException {
    throw const FormatException('This file is not an ApexBooks backup.');
  }
  if (decoded is! Map<String, dynamic> || decoded['format'] != backupFormat) {
    throw const FormatException('This file is not an ApexBooks backup.');
  }
  if ((decoded['version'] as int? ?? 0) > backupVersion) {
    throw const FormatException('This backup was made by a newer version of ApexBooks.');
  }
  for (final k in ['parties', 'items', 'accounts', 'txns', 'txnLines', 'stockAdjustments', 'settings']) {
    if (decoded[k] is! List) throw FormatException('The backup is missing "$k".');
  }
  return decoded;
}

List<Map<String, dynamic>> _rows(Map<String, dynamic> m, String key) =>
    (m[key] as List).cast<Map<String, dynamic>>();

/// Replaces all data with the backup contents, in one transaction.
Future<void> restoreBackup(AppDatabase db, String json) async {
  final m = _decode(json);
  await db.transaction(() async {
    await db.delete(db.txnLines).go();
    await db.delete(db.stockAdjustments).go();
    await db.delete(db.txns).go();
    await db.delete(db.items).go();
    await db.delete(db.parties).go();
    await db.delete(db.accounts).go();
    await db.delete(db.appSettings).go();
    await db.batch((b) {
      b.insertAll(db.parties, [for (final r in _rows(m, 'parties')) Party.fromJson(r)]);
      b.insertAll(db.items, [for (final r in _rows(m, 'items')) Item.fromJson(r)]);
      b.insertAll(db.accounts, [for (final r in _rows(m, 'accounts')) Account.fromJson(r)]);
      b.insertAll(db.txns, [for (final r in _rows(m, 'txns')) Txn.fromJson(r)]);
      b.insertAll(db.txnLines, [for (final r in _rows(m, 'txnLines')) TxnLine.fromJson(r)]);
      b.insertAll(db.stockAdjustments, [for (final r in _rows(m, 'stockAdjustments')) StockAdjustment.fromJson(r)]);
      b.insertAll(db.appSettings, [for (final r in _rows(m, 'settings')) AppSetting.fromJson(r)]);
    });
  });
}
