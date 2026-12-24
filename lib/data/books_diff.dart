import 'dart:convert';

import 'backup.dart';
import 'books.dart';
import 'db.dart';

/// One of two copies of the same books, and what it has that the other
/// doesn't.
class BooksSide {
  const BooksSide({
    required this.documents,
    required this.parties,
    required this.items,
    this.ownDocuments = 0,
    this.ownParties = 0,
    this.ownItems = 0,
    this.newest = const [],
  });

  final int documents;
  final int parties;
  final int items;

  /// Documents, parties and items that are only in this copy, or that differ
  /// in the other one.
  final int ownDocuments;
  final int ownParties;
  final int ownItems;

  /// The last touched of [ownDocuments], newest first.
  final List<Txn> newest;

  bool get hasOwn => ownDocuments + ownParties + ownItems > 0;
}

/// Two copies of a company's books next to each other.
class BooksDiff {
  const BooksDiff(this.here, this.there);
  final BooksSide here;
  final BooksSide there;
}

/// How many of the newest documents are listed for each copy.
const _listed = 3;

/// Compares two copies of the books, each as [backupData] gives them.
BooksDiff compareBooks(Map<String, dynamic> here, Map<String, dynamic> there) {
  final a = _Copy(canonicalBooks(here)), b = _Copy(canonicalBooks(there));
  return BooksDiff(a.against(b), b.against(a));
}

class _Copy {
  _Copy(Map<String, dynamic> books) {
    final lines = <Object?, List<Map<String, dynamic>>>{};
    for (final l in _rows(books, 'txnLines')) {
      lines.putIfAbsent(l['txnId'], () => []).add(_without(l, const {'id', 'txnId'}));
    }
    for (final t in _rows(books, 'txns')) {
      documents[t] = jsonEncode([_without(t, const {'id', 'createdAt', 'updatedAt'}), lines[t['id']]]);
    }
    for (final p in _rows(books, 'parties')) {
      parties.add(jsonEncode(_without(p, const {'id', 'createdAt'})));
    }
    for (final i in _rows(books, 'items')) {
      items.add(jsonEncode(_without(i, const {'id', 'createdAt'})));
    }
  }

  /// Each document's row and what it says, which leaves out ids and times.
  final documents = <Map<String, dynamic>, String>{};
  final parties = <String>[];
  final items = <String>[];

  static List<Map<String, dynamic>> _rows(Map<String, dynamic> m, String key) =>
      ((m[key] as List?) ?? const []).cast<Map<String, dynamic>>();

  static Map<String, dynamic> _without(Map<String, dynamic> row, Set<String> keys) =>
      {for (final e in row.entries) if (!keys.contains(e.key)) e.key: e.value};

  BooksSide against(_Copy other) {
    final theirs = other.documents.values.toSet();
    final own = [
      for (final e in documents.entries)
        if (!theirs.contains(e.value)) Txn.fromJson(e.key),
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    int only(List<String> mine, List<String> others) {
      final set = others.toSet();
      return mine.where((v) => !set.contains(v)).length;
    }

    return BooksSide(
      documents: documents.keys.where((t) => !'${t['status']}'.startsWith(deletedPrefix)).length,
      parties: parties.length,
      items: items.length,
      ownDocuments: own.length,
      ownParties: only(parties, other.parties),
      ownItems: only(items, other.items),
      newest: own.take(_listed).toList(),
    );
  }
}
