import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'companies.dart';
import 'providers.dart';
import 'txn_type.dart';

/// An unsaved new document, kept so a refresh or the phone closing the app
/// doesn't lose it.
class FormDraft {
  FormDraft({required this.id, required this.type, required this.at, required this.state});
  final String id;
  final TxnType type;
  final DateTime at;
  final Map<String, dynamic> state;

  int get lineCount => (state['lines'] as List?)?.length ?? 0;
  String get party => state['party'] as String? ?? '';

  Map<String, Object?> toJson() =>
      {'id': id, 'type': type.name, 'at': at.toIso8601String(), 'state': state};

  static FormDraft? tryParse(Object? raw) {
    try {
      final m = raw as Map<String, dynamic>;
      return FormDraft(
        id: m['id'] as String,
        type: TxnType.parse(m['type'] as String),
        at: DateTime.parse(m['at'] as String),
        state: m['state'] as Map<String, dynamic>,
      );
    } catch (_) {
      return null; // Written by another version; not worth an error.
    }
  }
}

/// Keeps the unsaved documents of the open company on this device only.
/// They are not part of the books, so they are never synced or backed up.
class FormDrafts {
  FormDrafts(CompanyManager companies)
      : _get = companies.devicePref,
        _set = companies.setDevicePref,
        _key = 'drafts.${companies.current.id}';

  final Future<String?> Function(String key) _get;
  final Future<void> Function(String key, String? value) _set;
  final String _key;

  /// Only the last few are kept; older ones were left behind long ago.
  static const _keep = 10;

  List<FormDraft>? _all;
  Future<void> _last = Future.value();

  /// Drafts being typed in right now, which are not offered to continue.
  final open = <String>{};

  Future<List<FormDraft>> _load() async {
    if (_all != null) return _all!;
    final raw = await _get(_key);
    var list = <FormDraft>[];
    if (raw != null) {
      try {
        list = [for (final d in jsonDecode(raw) as List) ?FormDraft.tryParse(d)];
      } catch (_) {}
    }
    return _all ??= list;
  }

  /// One change at a time, so two quick ones can't undo each other.
  Future<void> _change(void Function(List<FormDraft>) f) => _last = _last.catchError((_) {}).then((_) async {
        final list = await _load();
        f(list);
        list.sort((a, b) => b.at.compareTo(a.at));
        if (list.length > _keep) list.removeRange(_keep, list.length);
        await _set(_key, list.isEmpty ? null : jsonEncode(list));
      });

  Future<void> write(String id, TxnType type, Map<String, Object?> state) {
    // Through JSON, so what is kept in memory is what a restart would read.
    final copy = jsonDecode(jsonEncode(state)) as Map<String, dynamic>;
    return _change((all) => all
      ..removeWhere((d) => d.id == id)
      ..add(FormDraft(id: id, type: type, at: DateTime.now(), state: copy)));
  }

  Future<void> clear(String id) => _change((all) => all.removeWhere((d) => d.id == id));

  Future<FormDraft?> byId(String id) async => (await _load()).where((d) => d.id == id).firstOrNull;

  /// Unsaved documents nobody is typing in, last touched first.
  Future<List<FormDraft>> waiting() async {
    await _last.catchError((_) {});
    return [for (final d in await _load()) if (!open.contains(d.id)) d];
  }
}

final formDraftsProvider = Provider<FormDrafts?>((ref) {
  final companies = ref.watch(companyManagerProvider);
  // A new database means another company was opened.
  ref.watch(databaseProvider);
  return companies == null ? null : FormDrafts(companies);
});

/// Goes up when a form with a draft opens, closes or saves, so the lists of
/// unsaved documents follow.
final draftVersionProvider = NotifierProvider<DraftVersion, int>(DraftVersion.new);

class DraftVersion extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final waitingDraftsProvider = FutureProvider<List<FormDraft>>((ref) async {
  ref.watch(draftVersionProvider);
  return await ref.watch(formDraftsProvider)?.waiting() ?? const [];
});
