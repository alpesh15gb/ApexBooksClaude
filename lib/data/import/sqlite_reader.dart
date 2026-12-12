import 'dart:convert';
import 'dart:typed_data';

/// A small, read-only reader for SQLite database files, written in plain
/// Dart so it runs the same on phones, desktops and the web (where there is
/// no native SQLite to open an arbitrary file with).
///
/// It walks table b-trees from `sqlite_master` and decodes records. It does
/// not use indexes, does not support WAL files or `WITHOUT ROWID` tables, and
/// never writes. That is all an importer needs.
class SqliteReader {
  SqliteReader._(this._bytes, this._data, this.pageSize, this._usable, this._utf16);

  /// Opens a database image held in memory. Throws [FormatException] when the
  /// bytes are not an SQLite 3 database.
  factory SqliteReader(Uint8List bytes) {
    if (!isSqlite(bytes)) {
      throw const FormatException('This file is not an SQLite database.');
    }
    final data = ByteData.sublistView(bytes);
    var pageSize = data.getUint16(16);
    if (pageSize == 1) pageSize = 65536;
    if (pageSize < 512 || pageSize & (pageSize - 1) != 0) {
      throw const FormatException('The database header is damaged.');
    }
    final reserved = bytes[20];
    final encoding = data.getUint32(56);
    if (encoding == 3) {
      throw const FormatException('UTF-16BE databases are not supported.');
    }
    final r = SqliteReader._(bytes, data, pageSize, pageSize - reserved, encoding == 2);
    r._loadSchema();
    return r;
  }

  static const _magic = 'SQLite format 3\u0000';

  static bool isSqlite(Uint8List bytes) {
    if (bytes.length < 100) return false;
    for (var i = 0; i < _magic.length; i++) {
      if (bytes[i] != _magic.codeUnitAt(i)) return false;
    }
    return true;
  }

  final Uint8List _bytes;
  final ByteData _data;
  final int pageSize;
  final int _usable;
  final bool _utf16;
  final Map<String, SqliteTable> _tables = {};

  /// Tables in the file, by lower-case name.
  Map<String, SqliteTable> get tables => Map.unmodifiable(_tables);

  bool hasTable(String name) => _tables.containsKey(name.toLowerCase());

  SqliteTable? table(String name) => _tables[name.toLowerCase()];

  /// All rows of [name] as column-name maps, or an empty list when the table
  /// does not exist. Missing trailing columns (rows written before an
  /// `ALTER TABLE ADD COLUMN`) take the column's default.
  List<Map<String, Object?>> rows(String name) {
    final t = table(name);
    if (t == null) return const [];
    final out = <Map<String, Object?>>[];
    _walk(t.rootPage, (rowid, values) {
      final m = <String, Object?>{};
      for (var i = 0; i < t.columns.length; i++) {
        final c = t.columns[i];
        Object? v = i < values.length ? values[i] : c.defaultValue;
        if (c.isRowid && v == null) v = rowid;
        m[c.name] = v;
      }
      out.add(m);
    }, <int>{});
    return out;
  }

  void _loadSchema() {
    _walk(1, (rowid, v) {
      if (v.length < 5 || v[0] != 'table') return;
      final name = v[1];
      final root = v[3];
      final sql = v[4];
      if (name is! String || root is! int || sql is! String || root <= 0) return;
      final cols = parseColumns(sql);
      if (cols.isEmpty) return;
      _tables[name.toLowerCase()] = SqliteTable(name, root, cols);
    }, <int>{});
  }

  int _pageOffset(int page) {
    final off = (page - 1) * pageSize;
    if (page < 1 || off + pageSize > _bytes.length) {
      throw const FormatException('The database file is cut short or damaged.');
    }
    return off;
  }

  void _walk(int page, void Function(int rowid, List<Object?> values) onRow, Set<int> seen) {
    if (!seen.add(page)) throw const FormatException('The database file is damaged (loop).');
    final base = _pageOffset(page);
    final h = page == 1 ? base + 100 : base;
    final kind = _bytes[h];
    final cells = _data.getUint16(h + 3);
    if (kind == 0x0d) {
      final ptrs = h + 8;
      for (var i = 0; i < cells; i++) {
        var p = base + _data.getUint16(ptrs + i * 2);
        final (size, n1) = _varint(p);
        p += n1;
        final (rowid, n2) = _varint(p);
        p += n2;
        onRow(rowid, _record(_payload(p, size)));
      }
    } else if (kind == 0x05) {
      final ptrs = h + 12;
      for (var i = 0; i < cells; i++) {
        final p = base + _data.getUint16(ptrs + i * 2);
        _walk(_data.getUint32(p), onRow, seen);
      }
      _walk(_data.getUint32(h + 8), onRow, seen);
    } else {
      throw FormatException('Unexpected page type $kind in a table.');
    }
  }

  /// Reads a cell payload of [size] bytes starting at [p], following
  /// overflow pages when it does not fit on the leaf.
  Uint8List _payload(int p, int size) {
    final u = _usable;
    final x = u - 35;
    if (size <= x) return Uint8List.sublistView(_bytes, p, p + size);
    final m = ((u - 12) * 32 ~/ 255) - 23;
    final k = m + ((size - m) % (u - 4));
    final local = k <= x ? k : m;
    final out = Uint8List(size);
    out.setRange(0, local, _bytes, p);
    var written = local;
    var next = _data.getUint32(p + local);
    final seen = <int>{};
    while (written < size) {
      if (next == 0 || !seen.add(next)) {
        throw const FormatException('The database file is damaged (overflow).');
      }
      final off = _pageOffset(next);
      final take = (size - written) < (u - 4) ? size - written : u - 4;
      out.setRange(written, written + take, _bytes, off + 4);
      written += take;
      next = _data.getUint32(off);
    }
    return out;
  }

  (int, int) _varint(int p) {
    var v = 0;
    for (var i = 0; i < 8; i++) {
      final b = _bytes[p + i];
      v = (v * 128) + (b & 0x7f);
      if (b < 0x80) return (v, i + 1);
    }
    return (v * 256 + _bytes[p + 8], 9);
  }

  List<Object?> _record(Uint8List rec) {
    final d = ByteData.sublistView(rec);
    int pos = 0;
    (int, int) vi(int p) {
      var v = 0;
      for (var i = 0; i < 8; i++) {
        final b = rec[p + i];
        v = (v * 128) + (b & 0x7f);
        if (b < 0x80) return (v, i + 1);
      }
      return (v * 256 + rec[p + 8], 9);
    }

    final (headerSize, n) = vi(0);
    pos = n;
    final types = <int>[];
    while (pos < headerSize) {
      final (t, m) = vi(pos);
      types.add(t);
      pos += m;
    }
    var body = headerSize;
    final out = <Object?>[];
    for (final t in types) {
      switch (t) {
        case 0:
          out.add(null);
        case 1:
          out.add(d.getInt8(body));
          body += 1;
        case 2:
          out.add(d.getInt16(body));
          body += 2;
        case 3:
          final v = (rec[body] << 16) | (rec[body + 1] << 8) | rec[body + 2];
          out.add(v >= 0x800000 ? v - 0x1000000 : v);
          body += 3;
        case 4:
          out.add(d.getInt32(body));
          body += 4;
        case 5:
          out.add(d.getInt16(body) * 4294967296 + d.getUint32(body + 2));
          body += 6;
        case 6:
          // Two 32-bit halves, so this also works where ints are doubles (web).
          out.add(d.getInt32(body) * 4294967296 + d.getUint32(body + 4));
          body += 8;
        case 7:
          out.add(d.getFloat64(body));
          body += 8;
        case 8:
          out.add(0);
        case 9:
          out.add(1);
        default:
          if (t >= 12 && t.isEven) {
            final len = (t - 12) ~/ 2;
            out.add(Uint8List.fromList(rec.sublist(body, body + len)));
            body += len;
          } else if (t >= 13) {
            final len = (t - 13) ~/ 2;
            out.add(_text(rec, body, len));
            body += len;
          } else {
            throw FormatException('Unknown value type $t in a record.');
          }
      }
    }
    return out;
  }

  String _text(Uint8List rec, int start, int len) {
    if (_utf16) {
      final units = <int>[];
      for (var i = start; i + 1 < start + len; i += 2) {
        units.add(rec[i] | (rec[i + 1] << 8));
      }
      return String.fromCharCodes(units);
    }
    return utf8.decode(Uint8List.sublistView(rec, start, start + len), allowMalformed: true);
  }

  /// Column definitions from a `CREATE TABLE` statement.
  static List<SqliteColumn> parseColumns(String sql) {
    final open = sql.indexOf('(');
    if (open < 0) return const [];
    final parts = <String>[];
    var depth = 0;
    var start = open + 1;
    String? quote;
    for (var i = open; i < sql.length; i++) {
      final ch = sql[i];
      if (quote != null) {
        if (ch == quote) quote = null;
        continue;
      }
      if (ch == "'" || ch == '"' || ch == '`') {
        quote = ch;
      } else if (ch == '[') {
        quote = ']';
      } else if (ch == '(') {
        depth++;
      } else if (ch == ')') {
        depth--;
        if (depth == 0) {
          parts.add(sql.substring(start, i));
          break;
        }
      } else if (ch == ',' && depth == 1) {
        parts.add(sql.substring(start, i));
        start = i + 1;
      }
    }
    const constraints = {'constraint', 'primary', 'unique', 'check', 'foreign'};
    final cols = <SqliteColumn>[];
    for (final raw in parts) {
      final def = raw.trim();
      if (def.isEmpty) continue;
      final m = RegExp(r'''^(?:"([^"]+)"|`([^`]+)`|\[([^\]]+)\]|([A-Za-z_][A-Za-z0-9_$]*))''').firstMatch(def);
      if (m == null) continue;
      final name = m.group(1) ?? m.group(2) ?? m.group(3) ?? m.group(4)!;
      final quoted = m.group(4) == null;
      if (!quoted && constraints.contains(name.toLowerCase())) continue;
      final rest = def.substring(m.end).toLowerCase();
      final isRowid = RegExp(r'^\s*integer\s+primary\s+key').hasMatch(rest);
      cols.add(SqliteColumn(name, isRowid: isRowid, defaultValue: _defaultOf(def.substring(m.end))));
    }
    return cols;
  }

  static Object? _defaultOf(String rest) {
    final m = RegExp(
      r'''\bdefault\s+(?:'((?:[^']|'')*)'|(-?\d+\.\d*(?:e[-+]?\d+)?)|(-?\d+)|(\w+))''',
      caseSensitive: false,
    ).firstMatch(rest);
    if (m == null) return null;
    if (m.group(1) != null) return m.group(1)!.replaceAll("''", "'");
    if (m.group(2) != null) return double.tryParse(m.group(2)!);
    if (m.group(3) != null) return int.tryParse(m.group(3)!);
    return null; // NULL, CURRENT_TIMESTAMP and the like.
  }
}

class SqliteTable {
  SqliteTable(this.name, this.rootPage, this.columns);
  final String name;
  final int rootPage;
  final List<SqliteColumn> columns;
}

class SqliteColumn {
  SqliteColumn(this.name, {this.isRowid = false, this.defaultValue});
  final String name;
  final bool isRowid;
  final Object? defaultValue;
}
