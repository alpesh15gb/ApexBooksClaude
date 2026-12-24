import 'package:collection/collection.dart';

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../data/db.dart';

/// Pure helpers behind the items screens (no Flutter, no database).

enum StockState { service, inStock, low, out }

StockState stockState(Item i, double stock) {
  if (i.itemType == 'service') return StockState.service;
  if (stock <= 0) return StockState.out;
  if (i.lowStockAlert > 0 && stock <= i.lowStockAlert) return StockState.low;
  return StockState.inStock;
}

/// The item a barcode scanner or typed code means: the only one whose code
/// is exactly [typed]. Null when none or several have it.
Item? itemByCode(Iterable<Item> items, String typed) {
  final code = typed.trim().toLowerCase();
  if (code.isEmpty) return null;
  final hits = items.where((i) => i.code.trim().toLowerCase() == code).take(2).toList();
  return hits.length == 1 ? hits.single : null;
}

/// [price] changed by [by], a percentage or rupees, negative to lower it.
double changedPrice(double price, double by, {required bool percent, bool wholeRupees = false}) {
  if (by == 0) return price;
  final v = percent ? price * (100 + by) / 100 : price + by;
  return wholeRupees ? v.roundToDouble() : round2(v);
}

/// Price without GST, whichever way the item stores it.
double exTax(double price, bool inclTax, double rate) =>
    inclTax && rate > 0 ? round2(price * 100 / (100 + rate)) : price;

/// Margin per unit (sale minus purchase, both without GST) and as a percent
/// of the sale price. Null percent when there is no sale price.
({double amount, double? percent}) margin(Item i) => marginOf(
      salePrice: i.salePrice,
      saleInclTax: i.salePriceInclTax,
      purchasePrice: i.purchasePrice,
      purchaseInclTax: i.purchasePriceInclTax,
      rate: i.taxRate,
    );

({double amount, double? percent}) marginOf({
  required double salePrice,
  required bool saleInclTax,
  required double purchasePrice,
  required bool purchaseInclTax,
  required double rate,
}) {
  final s = exTax(salePrice, saleInclTax, rate);
  final p = exTax(purchasePrice, purchaseInclTax, rate);
  final amount = round2(s - p);
  return (amount: amount, percent: s <= 0 ? null : amount / s * 100);
}

/// Stock value of [items] at purchase price without GST.
double stockValue(Iterable<Item> items, Map<int, double> stock) => round2(items
    .where((i) => i.itemType == 'product')
    .fold(0.0, (a, i) {
      final q = stock[i.id] ?? 0;
      return q <= 0 ? a : a + q * exTax(i.purchasePrice, i.purchasePriceInclTax, i.taxRate);
    }));

/// One change to an item's stock, for the movement chart and history.
class StockMove {
  const StockMove(this.date, this.qty);
  final DateTime date;
  final double qty;
}

/// Running stock level after each day that had movements, oldest first,
/// starting from [opening] on [openingDate]. Ends at the current level.
List<MapEntry<DateTime, double>> stockSeries(
    double opening, DateTime openingDate, List<StockMove> moves) {
  final byDay = <DateTime, double>{};
  for (final m in moves) {
    final d = dateOnly(m.date);
    byDay[d] = (byDay[d] ?? 0) + m.qty;
  }
  final days = byDay.keys.sorted((a, b) => a.compareTo(b));
  var level = opening;
  final start = dateOnly(openingDate);
  final out = <MapEntry<DateTime, double>>[
    if (days.isEmpty || start.isBefore(days.first)) MapEntry(start, opening),
  ];
  for (final d in days) {
    level += byDay[d]!;
    out.add(MapEntry(d, round2(level)));
  }
  return out;
}

/// Samples a stock series at [count] evenly spaced dates from its first
/// date to [end], so a chart's x axis reads as real time.
List<MapEntry<DateTime, double>> sampleSeries(List<MapEntry<DateTime, double>> series,
    {DateTime? end, int count = 12}) {
  if (series.isEmpty) return const [];
  final first = series.first.key;
  final last = dateOnly(end ?? DateTime.now());
  final span = last.difference(first).inDays;
  if (span <= 0 || count < 2) return [MapEntry(first, series.last.value)];
  final out = <MapEntry<DateTime, double>>[];
  var i = 0;
  var level = series.first.value;
  for (var k = 0; k < count; k++) {
    final d = first.add(Duration(days: (span * k / (count - 1)).round()));
    while (i < series.length && !series[i].key.isAfter(d)) {
      level = series[i].value;
      i++;
    }
    out.add(MapEntry(d, level));
  }
  return out;
}

/// First letter header for a list grouped alphabetically.
String letterOf(String name) {
  final t = name.trim();
  if (t.isEmpty) return '#';
  final c = t[0].toUpperCase();
  return RegExp('[A-Z]').hasMatch(c) ? c : '#';
}

String gstLabel(double rate) => rateLabel(rate);

/// Common HSN and SAC codes small Indian businesses use, to help fill the
/// item form. Not exhaustive; users can type any code.
const List<(String, String, double)> hsnHints = [
  ('0401', 'Milk and cream', 0),
  ('0402', 'Milk powder, condensed milk', 5),
  ('0713', 'Pulses (dal), sold loose', 0),
  ('0713', 'Pulses (dal), packed and labelled', 5),
  ('0902', 'Tea', 5),
  ('0901', 'Coffee', 5),
  ('1001', 'Wheat, sold loose', 0),
  ('1006', 'Rice, sold loose', 0),
  ('1006', 'Rice, packed and labelled', 5),
  ('1101', 'Wheat flour (atta, maida), sold loose', 0),
  ('1101', 'Wheat flour (atta, maida), packed and labelled', 5),
  ('1507', 'Soya bean oil', 5),
  ('1701', 'Sugar', 5),
  ('1704', 'Sugar confectionery, sweets', 5),
  ('1905', 'Biscuits, cakes, pastry', 5),
  ('1905', 'Bread', 0),
  ('2106', 'Namkeen, food preparations', 5),
  ('2201', 'Packaged drinking water', 5),
  ('2202', 'Soft drinks, aerated or sweetened', 40),
  ('2202', 'Fruit juice drinks (not carbonated)', 5),
  ('3004', 'Medicines', 5),
  ('3304', 'Cosmetics, skin care', 18),
  ('3304', 'Talcum powder, face powder', 5),
  ('3305', 'Hair oil, shampoo', 5),
  ('3401', 'Bath soap', 5),
  ('3402', 'Detergents', 18),
  ('2523', 'Cement', 18),
  ('3923', 'Plastic boxes, bags, bottles', 18),
  ('4011', 'Tyres', 18),
  ('4802', 'Writing and printing paper', 18),
  ('4820', 'Notebooks, exercise books', 0),
  ('4820', 'Registers, account books, diaries', 18),
  ('4901', 'Printed books', 0),
  ('5208', 'Cotton fabric', 5),
  ('6109', 'T-shirts, vests up to ₹2,500 each', 5),
  ('6203', 'Men\'s suits, trousers up to ₹2,500 each', 5),
  ('6203', 'Men\'s suits, trousers above ₹2,500 each', 18),
  ('6403', 'Footwear up to ₹2,500 a pair', 5),
  ('6403', 'Footwear above ₹2,500 a pair', 18),
  ('6910', 'Sanitary ware', 18),
  ('7113', 'Jewellery', 3),
  ('7308', 'Steel structures', 18),
  ('7323', 'Steel utensils', 5),
  ('8414', 'Fans, pumps, compressors', 18),
  ('8415', 'Air conditioners', 18),
  ('8418', 'Refrigerators', 18),
  ('8471', 'Computers, laptops', 18),
  ('8504', 'Transformers, chargers, UPS', 18),
  ('8517', 'Mobile phones', 18),
  ('8528', 'Televisions, monitors', 18),
  ('8536', 'Switches, plugs, sockets', 18),
  ('8544', 'Wires and cables', 18),
  ('9403', 'Furniture', 18),
  ('9405', 'Lamps, LED lights', 18),
  ('9608', 'Pens', 18),
  ('9609', 'Pencils, crayons, chalk', 0),
  ('9983', 'Professional services (SAC)', 18),
  ('9954', 'Construction services (SAC)', 18),
  ('9963', 'Restaurant, accommodation (SAC)', 5),
  ('9965', 'Goods transport (SAC)', 5),
  ('9971', 'Financial services (SAC)', 18),
  ('9973', 'Rental and leasing (SAC)', 18),
  ('9985', 'Support services (SAC)', 18),
  ('9987', 'Repair and maintenance (SAC)', 18),
  ('9992', 'Education services (SAC)', 18),
  ('9997', 'Other services (SAC)', 18),
];

/// HSN hints matching [query] by code prefix or description words.
List<(String, String, double)> searchHsn(String query, {int limit = 8}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  return hsnHints
      .where((h) => h.$1.startsWith(q) || h.$2.toLowerCase().contains(q))
      .take(limit)
      .toList();
}
