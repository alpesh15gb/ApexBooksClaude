import 'dart:convert';

import 'db.dart';

const backupFormat = 'apexbooks-backup';
const backupVersion = 1;

/// Serialises every table to a JSON string.
Future<String> exportBackup(AppDatabase db) async {
  final data = {...await backupData(db), 'exportedAt': DateTime.now().toIso8601String()};
  return const JsonEncoder.withIndent(' ').convert(data);
}

/// Every table, as a backup holds it, without the time it was made, so the
/// same books always give the same data (sync compares them).
Future<Map<String, dynamic>> backupData(AppDatabase db) async {
  final history = await db.select(db.txnHistory).get();
  final settlements = await db.select(db.settlements).get();
  return {
    'format': backupFormat,
    'version': backupVersion,
    // Not the database's own version: a book that hasn't changed must give
    // the same data before and after an app update, or two synced devices
    // would each think the other had changed it. What version 2 added is
    // left out below while it is empty, for the same reason.
    'schemaVersion': 1,
    'parties': [for (final r in await db.select(db.parties).get()) r.toJson()],
    'items': [for (final r in await db.select(db.items).get()) r.toJson()],
    'accounts': [for (final r in await db.select(db.accounts).get()) r.toJson()],
    'txns': [for (final r in await db.select(db.txns).get()) r.toJson()],
    'txnLines': [
      for (final r in await db.select(db.txnLines).get()) r.toJson()..removeWhere((k, v) => k == 'unitCost' && v == null),
    ],
    if (history.isNotEmpty) 'txnHistory': [for (final r in history) r.toJson()],
    if (settlements.isNotEmpty) 'settlements': [for (final r in settlements) r.toJson()],
    'stockAdjustments': [for (final r in await db.select(db.stockAdjustments).get()) r.toJson()],
    'settings': [for (final r in await db.select(db.appSettings).get()) r.toJson()],
  };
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
    await _clear(db);
    await db.batch((b) {
      b.insertAll(db.parties, [for (final r in _rows(m, 'parties')) Party.fromJson(r)]);
      b.insertAll(db.items, [for (final r in _rows(m, 'items')) Item.fromJson(r)]);
      b.insertAll(db.accounts, [for (final r in _rows(m, 'accounts')) Account.fromJson(r)]);
      b.insertAll(db.txns, [for (final r in _rows(m, 'txns')) Txn.fromJson(r)]);
      b.insertAll(db.txnLines, [for (final r in _rows(m, 'txnLines')) TxnLine.fromJson(r)]);
      // Backups made before edit history was kept don't have it.
      if (m['txnHistory'] is List) {
        b.insertAll(db.txnHistory, [for (final r in _rows(m, 'txnHistory')) TxnEvent.fromJson(r)]);
      }
      if (m['settlements'] is List) {
        b.insertAll(db.settlements, [for (final r in _rows(m, 'settlements')) Settlement.fromJson(r)]);
      }
      b.insertAll(db.stockAdjustments, [for (final r in _rows(m, 'stockAdjustments')) StockAdjustment.fromJson(r)]);
      b.insertAll(db.appSettings, [for (final r in _rows(m, 'settings')) AppSetting.fromJson(r)]);
    });
  });
}

/// Erases every party, item, account, document and setting in [db]
/// (used when a company is deleted).
Future<void> eraseBooks(AppDatabase db) => db.transaction(() => _clear(db));

Future<void> _clear(AppDatabase db) async {
  await db.delete(db.settlements).go();
  await db.delete(db.txnHistory).go();
  await db.delete(db.txnLines).go();
  await db.delete(db.stockAdjustments).go();
  await db.delete(db.txns).go();
  await db.delete(db.items).go();
  await db.delete(db.parties).go();
  await db.delete(db.accounts).go();
  await db.delete(db.appSettings).go();
}

/// Setting key holding when the last backup was made (ISO 8601).
const lastBackupKey = 'backup.lastAt';

DateTime? lastBackupAt(Map<String, String> settings) => DateTime.tryParse(settings[lastBackupKey] ?? '');

/// File name for a backup made at [at], e.g. ApexBooks_backup_20261210_1430.json.
/// With several companies, the [company] name goes in too, so backups of
/// different companies are easy to tell apart:
/// ApexBooks_backup_Shree_Traders_20261210_1430.json.
String backupFileName(DateTime at, {String company = ''}) {
  String two(int v) => v.toString().padLeft(2, '0');
  final slug = company.trim().replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  final tag = slug.isEmpty ? '' : '${slug.length > 40 ? slug.substring(0, 40) : slug}_';
  return 'ApexBooks_backup_$tag${at.year}${two(at.month)}${two(at.day)}_${two(at.hour)}${two(at.minute)}.json';
}

enum BackupHealth { never, fresh, due, overdue }

/// How safe the books are: fresh within 7 days, due within 30, then overdue.
BackupHealth backupHealth(DateTime? last, DateTime now) {
  if (last == null) return BackupHealth.never;
  final days = now.difference(last).inDays;
  if (days < 7) return BackupHealth.fresh;
  if (days < 30) return BackupHealth.due;
  return BackupHealth.overdue;
}

/// "today", "yesterday", "5 days ago", "3 months ago".
String relativeDay(DateTime then, DateTime now) {
  final a = DateTime(then.year, then.month, then.day);
  final b = DateTime(now.year, now.month, now.day);
  final days = b.difference(a).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 30) return '$days days ago';
  final months = days ~/ 30;
  if (months < 12) return months == 1 ? 'a month ago' : '$months months ago';
  final years = days ~/ 365;
  return years <= 1 ? 'a year ago' : '$years years ago';
}
