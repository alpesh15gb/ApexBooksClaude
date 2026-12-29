import 'package:collection/collection.dart';

import '../core/format.dart';
import 'books.dart';
import 'db.dart';
import 'gst_reports.dart' show unitCostOf;
import 'txn_type.dart';

/// Quantity in the item's own unit: 2 boxes of 12 are 24 pieces.
extension StockQty on TxnLine {
  double get stockQty => qty * unitFactor;
}

/// One line of an active document that moves stock, as costing needs it.
class CostMove {
  const CostMove({
    required this.lineId,
    required this.itemId,
    required this.txnId,
    required this.type,
    required this.date,
    required this.qty,
    required this.value,
    this.storedCost,
  });

  final int lineId;
  final int itemId;
  final int txnId;
  final TxnType type;
  final DateTime date;

  /// In the item's own unit.
  final double qty;

  /// What the goods were bought (or sent back) for, with GST only when it
  /// can't be claimed. Null when it says nothing about the cost of one unit:
  /// a line in another unit whose size isn't known.
  final double? value;

  /// [TxnLine.unitCost] of a sale.
  final double? storedCost;
}

/// Whether a line in [unit] says how many of the item's own unit it holds.
/// Before units had a size, 2 BOX of an item kept in PCS was saved as 2.
bool knowsUnitSize(double factor, String unit, String itemUnit) =>
    factor != 1 || unit.trim().isEmpty || unit.trim().toLowerCase() == itemUnit.trim().toLowerCase();

/// Builds the move of a line, or null for lines that don't move stock.
CostMove? costMoveOf(Txn t, TxnLine l, Item? item, {required bool registered}) {
  final type = typeOf(t);
  if (item == null || item.itemType != 'product' || !isActive(t) || type.stockSign == 0) return null;
  final claims = registered && t.partyGstin.trim().isNotEmpty;
  return CostMove(
    lineId: l.id,
    itemId: item.id,
    txnId: t.id,
    type: type,
    date: t.date,
    qty: l.stockQty,
    value: knowsUnitSize(l.unitFactor, l.unit, item.unit) ? (claims ? l.taxable : l.total) : null,
    storedCost: l.unitCost,
  );
}

/// What the goods cost, from the bills they came on.
///
/// Every purchase changes the average cost of what is in stock, and a sale
/// takes goods out at the average of that day: 10 bought at 100 and 10 at
/// 150 cost 125 each. Items never bought on a bill cost their purchase price.
class ItemCosts {
  ItemCosts._(this._registered);

  /// Every item at its purchase price, until the bills are loaded.
  ItemCosts.none({bool registered = true}) : this._(registered);

  final bool _registered;
  final _line = <int, double>{};
  final _adjustment = <int, double>{};
  final _now = <int, double>{};

  /// Cost of one unit (the item's own) on a sale or return line, or null
  /// when it isn't known.
  double? ofLine(TxnLine l, Item i) {
    final c = _line[l.id] ?? l.unitCost ?? unitCostOf(i, registered: _registered);
    return c > 0 ? c : null;
  }

  double ofAdjustment(StockAdjustment a, Item i) => _adjustment[a.id] ?? unitCostOf(i, registered: _registered);

  /// Cost of one unit in stock now (or on the day the costs run until).
  double of(Item i) => _now[i.id] ?? unitCostOf(i, registered: _registered);

  /// Costs from every line in the books. [lines] must hold the lines of all
  /// documents, not only of a period: earlier bills decide today's cost.
  factory ItemCosts.fromBooks(List<Txn> txns, List<TxnLine> lines, List<Item> items,
      {required bool registered, List<StockAdjustment> adjustments = const [], DateTime? until}) {
    final byId = {for (final t in txns) t.id: t};
    final itemById = {for (final i in items) i.id: i};
    return ItemCosts.fromMoves([
      for (final l in lines)
        if (byId[l.txnId] case final t?) ?costMoveOf(t, l, itemById[l.itemId], registered: registered),
    ], items, registered: registered, adjustments: adjustments, until: until);
  }

  factory ItemCosts.fromMoves(List<CostMove> moves, List<Item> items,
      {required bool registered, List<StockAdjustment> adjustments = const [], DateTime? until}) {
    final out = ItemCosts._(registered);
    final end = until == null ? null : DateTime(until.year, until.month, until.day + 1);
    bool inTime(DateTime d) => end == null || d.isBefore(end);
    final byItem = groupBy(moves.where((m) => inTime(m.date)), (m) => m.itemId);
    final adjByItem = groupBy(adjustments.where((a) => inTime(a.date)), (a) => a.itemId);
    for (final i in items) {
      final mine = byItem[i.id];
      if (mine == null || !mine.any((m) => m.type == TxnType.purchaseBill && (m.value ?? 0) > 0 && m.qty > 0)) continue;
      out._run(i, mine, adjByItem[i.id] ?? const []);
    }
    return out;
  }

  void _run(Item item, List<CostMove> moves, List<StockAdjustment> adjustments) {
    // Goods come in before they go out on the same day.
    int order(CostMove m) => m.type == TxnType.purchaseBill
        ? 0
        : m.type.stockSign > 0
            ? 1
            : 3;
    final events = <(DateTime, int, int, CostMove?, StockAdjustment?)>[
      for (final m in moves) (dateOnly(m.date), order(m), m.txnId, m, null),
      for (final a in adjustments) (dateOnly(a.date), a.qty > 0 ? 2 : 4, a.id, null, a),
    ]..sort((a, b) {
        var c = a.$1.compareTo(b.$1);
        if (c == 0) c = a.$2.compareTo(b.$2);
        return c != 0 ? c : a.$3.compareTo(b.$3);
      });

    var stock = item.openingStock;
    double? cost;
    if (stock > 0) {
      final kept = item.openingCost ??
          events.map((e) => e.$4).firstWhereOrNull((m) => (m?.storedCost ?? 0) > 0)?.storedCost ??
          unitCostOf(item, registered: _registered);
      if (kept > 0) cost = kept;
    }
    // Sold before anything was bought: they cost what the next bill says.
    final waitingLines = <int>[], waitingAdjustments = <int>[];

    void known(double c) {
      for (final id in waitingLines) {
        _line[id] = c;
      }
      for (final id in waitingAdjustments) {
        _adjustment[id] = c;
      }
      waitingLines.clear();
      waitingAdjustments.clear();
    }

    for (final (_, _, _, m, a) in events) {
      if (a != null) {
        if (cost != null) {
          _adjustment[a.id] = cost;
        } else {
          waitingAdjustments.add(a.id);
        }
        stock += a.qty;
        continue;
      }
      m!;
      switch (m.type) {
        case TxnType.purchaseBill:
          final value = m.value;
          if (value != null && m.qty > 0) {
            final held = cost == null || stock < 0 ? 0.0 : stock;
            cost = (held * (cost ?? 0) + value) / (held + m.qty);
            if (cost > 0) {
              known(cost);
            } else {
              cost = null;
            }
          }
          stock += m.qty;
        case TxnType.purchaseReturn:
          final left = stock - m.qty;
          if (cost != null && m.value != null && left > 1e-9) {
            final worth = stock * cost - m.value!;
            if (worth > 0) cost = worth / left;
          }
          stock = left;
        case TxnType.saleInvoice || TxnType.saleReturn:
          if (cost != null) {
            _line[m.lineId] = cost;
          } else {
            waitingLines.add(m.lineId);
          }
          stock += m.type.stockSign * m.qty;
        default:
          stock += m.type.stockSign * m.qty;
      }
    }
    if (cost != null) _now[item.id] = cost;
  }
}
