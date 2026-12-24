import 'dart:convert';

import 'package:archive/archive.dart';

import 'backup.dart';
import 'db.dart';

/// The books as they were before something replaced them.
class SafetyCopy {
  const SafetyCopy({required this.id, required this.at, required this.reason, required this.summary});
  final String id;
  final DateTime at;

  /// What replaced the books, e.g. "Before restoring a backup".
  final String reason;
  final BackupSummary summary;

  Map<String, Object?> toJson() => {
        'id': id,
        'at': at.toIso8601String(),
        'reason': reason,
        'parties': summary.parties,
        'items': summary.items,
        'txns': summary.txns,
      };

  static SafetyCopy? tryParse(Object? raw) {
    try {
      final m = raw as Map<String, dynamic>;
      return SafetyCopy(
        id: m['id'] as String,
        at: DateTime.parse(m['at'] as String),
        reason: m['reason'] as String,
        summary: BackupSummary(m['parties'] as int, m['items'] as int, m['txns'] as int),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Copies of one company's books kept on this device only, made before a
/// restore or an import replaces them, so the user can go back.
class SafetyCopies {
  SafetyCopies(this._get, this._set, String companyId) : _key = 'safety.$companyId';

  final Future<String?> Function(String key) _get;
  final Future<void> Function(String key, String? value) _set;
  final String _key;

  /// Only the last few are kept: each one is a full set of books.
  static const _keep = 3;

  Future<List<SafetyCopy>> list() async {
    final raw = await _get(_key);
    if (raw == null) return const [];
    try {
      return [for (final c in jsonDecode(raw) as List) ?SafetyCopy.tryParse(c)];
    } catch (_) {
      return const [];
    }
  }

  /// Keeps a copy of [db], unless there is nothing in it to lose.
  Future<void> keep(AppDatabase db, String reason, {DateTime? now}) async {
    final json = jsonEncode(await backupData(db));
    final summary = inspectBackup(json);
    if (summary.parties + summary.items + summary.txns == 0) return;
    final at = now ?? DateTime.now();
    final copy = SafetyCopy(id: '${at.microsecondsSinceEpoch}', at: at, reason: reason, summary: summary);
    await _set('$_key.${copy.id}', base64Encode(GZipEncoder().encodeBytes(utf8.encode(json))));
    final all = [copy, ...await list()];
    await _set(_key, jsonEncode(all.take(_keep).toList()));
    for (final old in all.skip(_keep)) {
      await _set('$_key.${old.id}', null);
    }
  }

  /// The books in a copy, as a backup.
  Future<String> read(SafetyCopy copy) async {
    final data = await _get('$_key.${copy.id}');
    if (data == null) throw const FormatException('That copy is no longer on this device.');
    return utf8.decode(GZipDecoder().decodeBytes(base64Decode(data)));
  }

  Future<void> clear() async {
    for (final c in await list()) {
      await _set('$_key.${c.id}', null);
    }
    await _set(_key, null);
  }
}
