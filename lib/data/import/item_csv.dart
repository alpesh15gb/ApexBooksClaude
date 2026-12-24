import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;

import '../../core/gst.dart';
import '../db.dart';
import '../txn_type.dart' show units;

/// Reads items from a CSV file (Excel, Google Sheets or another app): works
/// out which column is which, then checks every row before anything is saved.

/// What a column can hold. [names] are headings it is recognised by.
enum ItemColumn {
  name('Item name', ['item name', 'name', 'item', 'product name', 'product', 'particulars']),
  type('Type', ['type', 'item type', 'product or service', 'product type']),
  code('Item code or barcode', ['item code or barcode', 'item code', 'code', 'barcode', 'sku']),
  hsn('HSN or SAC code', ['hsn or sac code', 'hsn', 'hsn code', 'sac', 'sac code', 'hsn sac', 'hsn sac code']),
  unit('Unit', ['unit', 'units', 'uom', 'base unit', 'measuring unit']),
  category('Category', ['category', 'item category', 'group', 'item group']),
  salePrice('Sale price', ['sale price', 'selling price', 'sales price', 'price', 'rate']),
  saleInclTax('Sale price includes GST', ['sale price includes gst', 'sale price tax type', 'tax inclusive']),
  purchasePrice('Purchase price', ['purchase price', 'cost price', 'cost', 'buying price']),
  purchaseInclTax('Purchase price includes GST', ['purchase price includes gst', 'purchase price tax type']),
  mrp('MRP', ['mrp', 'max retail price']),
  taxRate('GST rate', ['gst rate', 'gst', 'tax rate', 'gst percent', 'gst tax rate', 'tax']),
  openingStock('Opening stock', ['opening stock', 'opening stock quantity', 'opening qty', 'stock', 'current stock', 'quantity', 'qty']),
  lowStock('Low stock alert', ['low stock alert', 'minimum stock', 'minimum stock quantity', 'min stock', 'reorder level']),
  description('Description', ['description', 'item description', 'details']);

  const ItemColumn(this.label, this.names);
  final String label;
  final List<String> names;
}

/// The rows of the template people can fill in: headings and two examples.
List<List<Object?>> get itemCsvTemplate => [
      [for (final c in ItemColumn.values) c.label],
      ['Basmati rice 5 kg', 'Product', '8901234567890', '1006', 'BAG', 'Grocery', 590, 'Yes', 480, 'No', 650, '5%', 20, 5, ''],
      ['Installation charges', 'Service', '', '9987', 'NOS', '', 500, 'No', '', '', '', '18%', '', '', ''],
    ];

/// Text of a CSV file. Older Excel saves in the Windows alphabet, not UTF-8.
String decodeCsv(Uint8List bytes) {
  if (bytes.length > 1 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
    throw const FormatException('This is an Excel file. In Excel, choose Save as, pick CSV, and choose that file here.');
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

/// Splits CSV text into rows of trimmed cells, leaving out empty rows. Each
/// row comes with the line it starts on. Commas, semicolons and tabs work.
List<({int line, List<String> cells})> parseCsv(String text) {
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  final first = text.split('\n').first;
  final comma = [',', ';', '\t'].reduce((a, b) => b.allMatches(first).length > a.allMatches(first).length ? b : a);
  final out = <({int line, List<String> cells})>[];
  var cells = <String>[];
  final cell = StringBuffer();
  var quoted = false, line = 1, start = 1;
  void endCell() {
    cells.add(cell.toString().trim());
    cell.clear();
  }

  void endRow() {
    endCell();
    if (cells.any((c) => c.isNotEmpty)) out.add((line: start, cells: cells));
    cells = [];
  }

  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (c == '\n') line++;
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"' && cell.toString().trim().isEmpty) {
      cell.clear();
      quoted = true;
    } else if (c == comma) {
      endCell();
    } else if (c == '\n') {
      endRow();
      start = line;
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  endRow();
  return out;
}

String _key(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

/// Which column holds what, by its heading.
Map<ItemColumn, int> matchColumns(List<String> headings) {
  final keys = [for (final h in headings) _key(h)];
  final out = <ItemColumn, int>{};
  for (final c in ItemColumn.values) {
    for (final n in c.names) {
      final i = keys.indexOf(n);
      if (i < 0 || out.containsValue(i)) continue;
      out[c] = i;
      break;
    }
  }
  return out;
}

/// One row of the file, checked. Without [errors] it can be saved.
class ItemCsvRow {
  const ItemCsvRow(this.line, this.name, this.item, this.errors, this.existing);
  final int line;
  final String name;
  final ItemsCompanion item;
  final List<String> errors;

  /// The item in the books this row is about, if there is one.
  final Item? existing;

  bool get isNew => existing == null;
}

/// Checks [rows] (without the headings) against each other and against the
/// items already there, which match by code or else by name. For those,
/// blank cells and the opening stock leave the item as it is.
List<ItemCsvRow> readItemRows(
    List<({int line, List<String> cells})> rows, Map<ItemColumn, int> columns, List<Item> existing) {
  final byCode = <String, Item>{}, byName = <String, Item>{};
  // Shown items go last, so they win over hidden ones.
  for (final i in [...existing.where((i) => !i.isActive), ...existing.where((i) => i.isActive)]) {
    if (i.code.trim().isNotEmpty) byCode[i.code.trim().toLowerCase()] = i;
    byName[i.name.trim().toLowerCase()] = i;
  }
  final seen = <String, int>{};
  final out = <ItemCsvRow>[];
  for (final r in rows) {
    final errors = <String>[];
    String text(ItemColumn c) {
      final i = columns[c];
      return i == null || i >= r.cells.length ? '' : r.cells[i];
    }

    Value<String> string(ItemColumn c) => text(c).isEmpty ? const Value.absent() : Value(text(c));

    Value<double> number(ItemColumn c) {
      final raw = text(c);
      if (raw.isEmpty) return const Value.absent();
      final v = double.tryParse(raw.replaceAll(RegExp(r'^(₹|rs\.?|inr)\s*', caseSensitive: false), '').replaceAll(',', ''));
      if (v == null || !v.isFinite) {
        errors.add('${c.label} "$raw" is not a number');
      } else if (v < 0) {
        errors.add('${c.label} is below 0');
      } else {
        return Value(v);
      }
      return const Value.absent();
    }

    Value<bool> yes(ItemColumn c) {
      final k = _key(text(c));
      if (k.isEmpty) return const Value.absent();
      if (const {'yes', 'y', 'true', '1', 'inclusive', 'with gst', 'with tax', 'included'}.contains(k)) return const Value(true);
      if (const {'no', 'n', 'false', '0', 'exclusive', 'without gst', 'without tax', 'excluded'}.contains(k)) {
        return const Value(false);
      }
      errors.add('${c.label} must be Yes or No');
      return const Value.absent();
    }

    final name = text(ItemColumn.name);
    final nameKey = name.toLowerCase(), code = text(ItemColumn.code).toLowerCase();
    if (name.isEmpty) errors.add('No item name');
    // Excel writes long barcodes as 8.90123E+12, which loses digits.
    if (RegExp(r'^\d(\.\d+)?e\+\d+$').hasMatch(code)) {
      errors.add('The code was cut short by Excel. Format that column as text or number and save again');
    }

    final keys = [if (name.isNotEmpty) 'n$nameKey', if (code.isNotEmpty) 'c$code'];
    final earlier = keys.map((k) => seen[k]).nonNulls.firstOrNull;
    if (earlier != null) errors.add('Same item as row $earlier');
    for (final k in keys) {
      seen.putIfAbsent(k, () => r.line);
    }

    final typeKey = _key(text(ItemColumn.type));
    final Value<String> type;
    if (typeKey.isEmpty) {
      type = const Value.absent();
    } else if (typeKey.startsWith('service')) {
      type = const Value('service');
    } else if (typeKey.startsWith('product') || typeKey.startsWith('good')) {
      type = const Value('product');
    } else {
      type = const Value.absent();
      errors.add('Type must be Product or Service');
    }

    var rate = const Value<double>.absent();
    final rawRate = text(ItemColumn.taxRate);
    if (rawRate.isNotEmpty) {
      final v = double.tryParse(rawRate.replaceAll(RegExp(r'gst|igst|[@%\s]', caseSensitive: false), ''));
      if (v == null || !gstRates.contains(v)) {
        errors.add('GST rate "$rawRate" is not one of ${gstRates.map(rateLabel).join(', ')}');
      } else {
        rate = Value(v);
      }
    }

    final old = (code.isEmpty ? null : byCode[code]) ?? byName[nameKey];
    final service = (type.present ? type.value : old?.itemType) == 'service';
    final unit = _unit(text(ItemColumn.unit));
    final opening = number(ItemColumn.openingStock);
    out.add(ItemCsvRow(
      r.line,
      name,
      ItemsCompanion(
        id: old == null ? const Value.absent() : Value(old.id),
        name: string(ItemColumn.name),
        itemType: type,
        code: string(ItemColumn.code),
        hsn: string(ItemColumn.hsn),
        unit: unit.isNotEmpty ? Value(unit) : (old == null && service ? const Value('NOS') : const Value.absent()),
        category: string(ItemColumn.category),
        salePrice: number(ItemColumn.salePrice),
        salePriceInclTax: yes(ItemColumn.saleInclTax),
        purchasePrice: number(ItemColumn.purchasePrice),
        purchasePriceInclTax: yes(ItemColumn.purchaseInclTax),
        mrp: number(ItemColumn.mrp),
        taxRate: rate,
        // Stock of an item already in the books has moved on since.
        openingStock: old == null && !service ? opening : const Value.absent(),
        lowStockAlert: number(ItemColumn.lowStock),
        description: string(ItemColumn.description),
        isActive: old != null && !old.isActive ? const Value(true) : const Value.absent(),
      ),
      errors,
      old,
    ));
  }
  return out;
}

/// The app's short name for a unit as people write it; others stay as they
/// are, in capitals.
String _unit(String raw) {
  final u = raw.toUpperCase().replaceAll('.', '').trim();
  if (units.contains(u)) return u;
  const others = {
    'PC': 'PCS', 'PIECE': 'PCS', 'PIECES': 'PCS', 'NO': 'NOS', 'NUMBER': 'NOS', 'NUMBERS': 'NOS',
    'KG': 'KGS', 'KILOGRAM': 'KGS', 'KILOGRAMS': 'KGS', 'G': 'GMS', 'GM': 'GMS', 'GRAM': 'GMS', 'GRAMS': 'GMS',
    'L': 'LTR', 'LITRE': 'LTR', 'LITRES': 'LTR', 'LITER': 'LTR', 'ML': 'MLT', 'M': 'MTR', 'METER': 'MTR',
    'METRE': 'MTR', 'METERS': 'MTR', 'METRES': 'MTR', 'BOXES': 'BOX', 'PACK': 'PAC', 'PACKS': 'PAC',
    'PACKET': 'PAC', 'PACKETS': 'PAC', 'DOZEN': 'DOZ', 'DOZENS': 'DOZ', 'BAGS': 'BAG', 'BOTTLE': 'BTL',
    'BOTTLES': 'BTL', 'CARTON': 'CTN', 'CARTONS': 'CTN', 'PAIR': 'PRS', 'PAIRS': 'PRS', 'ROLL': 'ROL',
    'ROLLS': 'ROL', 'HOUR': 'HRS', 'HOURS': 'HRS',
  };
  return others[u] ?? u;
}
