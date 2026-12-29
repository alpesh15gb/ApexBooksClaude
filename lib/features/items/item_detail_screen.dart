import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/books.dart';
import '../../data/db.dart';
import '../../data/item_costs.dart' show StockQty;
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import 'item_actions.dart';
import 'item_form_screen.dart';
import 'item_list_screen.dart' show ItemAvatar, itemStockChip, stockBadge;
import 'item_logic.dart';

final _itemHistoryProvider = FutureProvider.family<
    ({List<(Txn, TxnLine)> lines, List<StockAdjustment> adjustments}), int>((ref, itemId) async {
  ref.watch(dbVersionProvider);
  final db = ref.watch(databaseProvider);
  final lines = await (db.select(db.txnLines)..where((l) => l.itemId.equals(itemId))).get();
  final txns = await ref.watch(txnRepoProvider).all();
  final byId = {for (final t in txns) t.id: t};
  final pairs = [
    for (final l in lines)
      if (byId[l.txnId] != null) (byId[l.txnId]!, l),
  ]..sort((a, b) => b.$1.date.compareTo(a.$1.date));
  return (lines: pairs, adjustments: await ref.watch(itemRepoProvider).adjustments(itemId));
});

enum _HistFilter { all, stockIn, stockOut }

/// One entry in the item's history (document line, adjustment or opening).
class _Entry {
  _Entry({required this.date, required this.title, required this.subtitle, required this.qty,
      this.txn, this.adjustment, this.icon = Icons.tune_rounded, this.color});
  final DateTime date;
  final String title;
  final String subtitle;

  /// Signed stock effect; null for documents that do not move stock.
  final double? qty;
  final Txn? txn;
  final StockAdjustment? adjustment;
  final IconData icon;
  final Color? color;
}

/// Item detail (area 2): stock card with value, prices and margin, a chart
/// of stock movement, the item's documents and adjustments, and a quick
/// stock adjustment sheet.
class ItemDetailScreen extends ConsumerStatefulWidget {
  const ItemDetailScreen({super.key, required this.itemId});
  final int itemId;

  @override
  ConsumerState<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends ConsumerState<ItemDetailScreen> {
  _HistFilter _filter = _HistFilter.all;

  bool get _gst => ref.watch(businessProvider).value?.isGstRegistered ?? true;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final history = ref.watch(_itemHistoryProvider(widget.itemId)).value;
    final s = snap.value;
    final item = s?.itemById[widget.itemId];
    if (s == null) {
      return Scaffold(appBar: AppBar(), body: const SkeletonList(count: 6));
    }
    if (item == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyIllustration(icon: Icons.inventory_2_outlined, title: 'Item not found'),
      );
    }
    final stock = s.stock[item.id] ?? 0;
    final isService = item.itemType == 'service';
    final entries = _entries(item, history);
    if (isPhone(context)) return _phone(context, item, stock, entries);

    return AppPage(
      title: item.name,
      subtitle: [
        if (item.category.isNotEmpty) item.category,
        if (item.hsn.isNotEmpty) '${isService ? 'SAC' : 'HSN'} ${item.hsn}',
        if (!item.isActive) 'Hidden',
      ].join(', ').ifEmpty(isService ? 'Service' : 'Product'),
      actions: [
        IconButton(
          tooltip: 'Edit item',
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => push(context, ItemFormScreen(item: item)),
        ),
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (v) async {
            switch (v) {
              case 'sale':
                await openNewTxn(context, TxnType.saleInvoice, itemId: item.id);
              case 'purchase':
                await openNewTxn(context, TxnType.purchaseBill, itemId: item.id);
              case 'show':
                await showItemAgain(context, ref, item);
              case 'delete':
                await _delete(item);
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'sale', child: Text('New sale')),
            if (!isService) const PopupMenuItem(value: 'purchase', child: Text('New purchase')),
            if (item.isActive)
              const PopupMenuItem(value: 'delete', child: Text('Delete item'))
            else
              const PopupMenuItem(value: 'show', child: Text('Show again')),
          ],
        ),
      ],
      floatingActionButton: isService
          ? null
          : FloatingActionButton.extended(
              heroTag: 'adjust',
              onPressed: () => showAdjustStockSheet(context, ref, item, stock),
              icon: const Icon(Icons.tune_rounded),
              label: const Text('Adjust stock'),
            ),
      children: [
        const SizedBox(height: Space.sm),
        LayoutBuilder(builder: (context, c) {
          final left = <Widget>[
            FadeSlideIn(child: _hero(context, item, stock)),
            const SizedBox(height: Space.lg),
            FadeSlideIn(index: 1, child: _prices(context, item)),
            if (!isService) ...[
              const SizedBox(height: Space.lg),
              FadeSlideIn(index: 2, child: _chart(context, item, history)),
            ],
          ];
          final right = <Widget>[
            FadeSlideIn(index: 2, child: _details(context, item)),
            _historyHeader(context, isService),
            FadeSlideIn(index: 3, child: _history(context, entries)),
          ];
          if (c.maxWidth < 820) return Column(children: [...left, const SizedBox(height: Space.lg), ...right]);
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 6, child: Column(children: left)),
            const SizedBox(width: Space.xl),
            Expanded(flex: 5, child: Column(children: right)),
          ]);
        }),
      ],
    );
  }

  // ------------------------------------------------------------ phone

  Future<void> _delete(Item item) async {
    if (await deleteItem(context, ref, item) && mounted) Navigator.pop(context);
  }

  Future<void> _deleteAdjustment(StockAdjustment a) async {
    final ok = await confirmDialog(context,
        title: 'Delete this adjustment?', message: 'Stock goes back to what it was before this change.');
    if (ok) await ref.read(itemRepoProvider).deleteAdjustment(a.id);
  }

  /// [row] with a delete button when it is an adjustment. Documents are
  /// deleted from their own screen.
  Widget _withDelete(_Entry e, Widget row) => e.adjustment == null
      ? row
      : Row(children: [
          Expanded(child: row),
          IconButton(
            key: Key('delete-adjustment-${e.adjustment!.id}'),
            tooltip: 'Delete this adjustment',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: () => _deleteAdjustment(e.adjustment!),
          ),
        ]);

  Widget _phone(BuildContext context, Item item, double stock, List<_Entry> entries) {
    final isService = item.itemType == 'service';
    final value = stockValue([item], {item.id: stock}, ref.watch(itemCostsProvider).value);
    final chip = itemStockChip(item, stock);
    final m = margin(item);
    final muted = context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant, fontSize: 13);
    final sub = [
      isService ? 'Service' : 'Product',
      if (item.category.isNotEmpty) item.category,
      if (item.hsn.isNotEmpty) '${isService ? 'SAC' : 'HSN'} ${item.hsn}',
      if (!item.isActive) 'Hidden',
    ].join(', ');
    final list = entries.where((e) => switch (_filter) {
          _HistFilter.all => true,
          _HistFilter.stockIn => (e.qty ?? 0) > 0,
          _HistFilter.stockOut => (e.qty ?? 0) < 0,
        }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(isService ? 'Service' : 'Item',
            style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, fontSize: 20)),
        actions: [
          IconButton(
            key: const Key('item-more'),
            tooltip: 'More',
            icon: const Icon(Icons.more_vert_rounded),
            onPressed: () => showActionSheet(context, title: item.name, actions: [
              SheetAction(Icons.edit_outlined, 'Edit item', () => push(context, ItemFormScreen(item: item))),
              if (!isService)
                SheetAction(Icons.shopping_bag_outlined, 'New purchase',
                    () => openNewTxn(context, TxnType.purchaseBill, itemId: item.id)),
              if (item.isActive)
                SheetAction(Icons.delete_outline_rounded, 'Delete item', () => _delete(item), destructive: true)
              else
                SheetAction(Icons.visibility_outlined, 'Show again', () => showItemAgain(context, ref, item)),
            ]),
          ),
          const SizedBox(width: Space.xs),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: Space.xxl),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(kPhonePad, Space.sm, kPhonePad, 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ItemAvatar(item, size: 48),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, fontSize: 20)),
                  const SizedBox(height: 2),
                  Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
                  if (chip != null) ...[const SizedBox(height: Space.xs), chip],
                ]),
              ),
            ]),
          ),
          const SizedBox(height: Space.sm),
          SummaryStrip(items: [
            if (!isService) ...[
              SummaryItem('In stock', '${qtyFmt(stock)} ${item.unit}'.trim(),
                  color: stock <= 0 ? AppColors.negative : null),
              SummaryItem('Stock value', inrShort(value)),
            ],
            SummaryItem('Sale price', inrShort(item.salePrice)),
            if (isService) SummaryItem('Cost', item.purchasePrice <= 0 ? '—' : inrShort(item.purchasePrice)),
          ]),
          ActionStrip(actions: [
            if (!isService)
              SheetAction(Icons.tune_rounded, 'Adjust stock', () => showAdjustStockSheet(context, ref, item, stock)),
            SheetAction(Icons.edit_outlined, 'Edit', () => push(context, ItemFormScreen(item: item))),
            SheetAction(Icons.receipt_long_rounded, 'New sale', () => openNewTxn(context, TxnType.saleInvoice, itemId: item.id),
                color: AppColors.positive),
          ]),
          const SizedBox(height: Space.sm),
          FormSection(title: 'Details', dividers: false, children: [
            const SizedBox(height: Space.xs),
            AmountLine('Sale price',
                item.taxRate <= 0 ? inr(item.salePrice) : '${inr(item.salePrice)} ${item.salePriceInclTax ? 'incl.' : '+'} GST'),
            AmountLine('Purchase price', item.purchasePrice <= 0 ? 'Not set' : inr(item.purchasePrice)),
            if (item.purchasePrice > 0)
              AmountLine('Margin',
                  '${inr(m.amount)}${m.percent == null ? '' : ' (${m.percent!.toStringAsFixed(1)}%)'}',
                  color: m.amount < 0 ? AppColors.negative : null),
            if (_gst || item.taxRate > 0) AmountLine('GST rate', gstLabel(item.taxRate)),
            if (_gst || item.hsn.isNotEmpty)
              AmountLine(isService ? 'SAC code' : 'HSN code', item.hsn.ifEmpty('Not set')),
            if (item.unit.isNotEmpty) AmountLine('Unit', item.unit),
            if (item.mrp > 0) AmountLine('MRP', inr(item.mrp)),
            if (item.code.isNotEmpty) AmountLine('Item code', item.code),
            if (!isService) AmountLine('Opening stock', '${qtyFmt(item.openingStock)} ${item.unit}'.trim()),
            if (!isService && item.lowStockAlert > 0)
              AmountLine('Low stock alert', '${qtyFmt(item.lowStockAlert)} ${item.unit}'.trim()),
            if (item.description.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(kPhonePad, Space.xs, kPhonePad, Space.sm),
                child: Text(item.description, style: context.tt.bodyMedium),
              ),
            const SizedBox(height: Space.xs),
          ]),
          FormSection(
            title: isService ? 'Transactions' : 'Stock history',
            trailing: isService
                ? null
                : FilterDropdownButton<_HistFilter>(
                    key: const Key('history-filter'),
                    title: 'Show',
                    value: _filter,
                    onChanged: (v) => setState(() => _filter = v),
                    options: const [
                      ChoiceOption(_HistFilter.all, 'All'),
                      ChoiceOption(_HistFilter.stockIn, 'Stock in'),
                      ChoiceOption(_HistFilter.stockOut, 'Stock out'),
                    ],
                  ),
            children: [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Space.xl),
                  child: Text(entries.isEmpty ? 'No sales or purchases of this item yet.' : 'Nothing in this filter.',
                      textAlign: TextAlign.center, style: context.tt.bodyMedium),
                )
              else
                for (var i = 0; i < list.length && i < 60; i++) _phoneEntry(context, list[i]),
            ],
          ),
        ],
      ),
    );
  }

  Widget _phoneEntry(BuildContext context, _Entry e) {
    final q = e.qty;
    return _withDelete(e, PhoneListRow(
      divider: false,
      leading: IconBadge(e.icon, color: e.color, size: 36),
      title: e.title,
      subtitle: e.txn != null ? '${dateFmt(e.date)}, ${e.subtitle}' : e.subtitle,
      amount: q == null ? '—' : '${q > 0 ? '+' : '−'}${qtyFmt(q.abs())}',
      amountColor: q == null ? context.cs.onSurfaceVariant : (q > 0 ? AppColors.positive : AppColors.negative),
      onTap: e.txn != null ? () => openTxn(context, e.txn!) : null,
    ));
  }

  Widget _hero(BuildContext context, Item item, double stock) {
    final st = stockState(item, stock);
    final isService = st == StockState.service;
    final value = stockValue([item], {item.id: stock}, ref.watch(itemCostsProvider).value);
    return HeroCard(
      gradient: switch (st) {
        StockState.out => AppGradients.tint(AppColors.negative),
        StockState.low => AppGradients.tint(AppColors.warning),
        _ => AppGradients.brand,
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: ItemAvatar(item, size: 40),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(isService ? 'Service' : 'Stock in hand',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontWeight: FontWeight.w600)),
          ),
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Radii.pill)),
            child: stockBadge(item, stock),
          ),
        ]),
        const SizedBox(height: Space.lg),
        if (isService)
          MoneyText(inr(item.salePrice), size: 36, color: Colors.white)
        else
          Text.rich(TextSpan(children: [
            TextSpan(
              text: qtyFmt(stock),
              style: const TextStyle(
                  fontSize: 40, fontWeight: FontWeight.w800, color: Colors.white, fontFeatures: tabular, height: 1.1),
            ),
            TextSpan(
              text: '  ${item.unit}',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.8)),
            ),
          ])),
        const SizedBox(height: Space.sm),
        Text(
          isService
              ? (item.taxRate <= 0 ? 'Sale price' : 'Sale price ${item.salePriceInclTax ? 'with' : 'before'} GST')
              : [
                  'Worth ${inr(value)} at cost',
                  if (item.lowStockAlert > 0) 'alert at ${qtyFmt(item.lowStockAlert)}',
                ].join(', '),
          style: TextStyle(color: Colors.white.withValues(alpha: 0.85)),
        ),
        if (!isService && item.lowStockAlert > 0) ...[
          const SizedBox(height: Space.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.pill),
            child: ExcludeSemantics(child: LinearProgressIndicator(
              value: (stock / (item.lowStockAlert * 3)).clamp(0.0, 1.0),
              minHeight: 6,
              color: Colors.white,
              backgroundColor: Colors.white.withValues(alpha: 0.25),
            )),
          ),
        ],
      ]),
    );
  }

  Widget _prices(BuildContext context, Item item) {
    final m = margin(item);
    return AutoGrid(minItemWidth: 150, maxColumns: 3, children: [
      StatCard(
        label: 'Sale price',
        value: inr(item.salePrice),
        icon: Icons.sell_rounded,
        color: AppColors.positive,
        caption: item.taxRate <= 0 ? null : item.salePriceInclTax ? 'With GST ${gstLabel(item.taxRate)}' : '+ GST ${gstLabel(item.taxRate)}',
      ),
      StatCard(
        label: 'Cost',
        value: inr(item.purchasePrice),
        icon: Icons.shopping_bag_rounded,
        color: AppColors.sky,
        caption: item.purchasePrice <= 0 ? 'Not set' : (item.taxRate <= 0 ? null : item.purchasePriceInclTax ? 'With GST' : 'Before GST'),
      ),
      StatCard(
        label: 'Margin',
        value: item.purchasePrice <= 0 ? '—' : inr(m.amount),
        icon: Icons.trending_up_rounded,
        color: m.amount < 0 ? AppColors.negative : AppColors.violet,
        caption: item.purchasePrice <= 0 || m.percent == null
            ? 'Needs a cost price'
            : '${m.percent!.toStringAsFixed(1)}% of sale',
      ),
    ]);
  }

  Widget _chart(BuildContext context, Item item, ({List<(Txn, TxnLine)> lines, List<StockAdjustment> adjustments})? h) {
    final moves = <StockMove>[
      if (h != null) ...[
        for (final (t, l) in h.lines)
          if (isActive(t) && typeOf(t).stockSign != 0) StockMove(t.date, typeOf(t).stockSign * l.stockQty),
        for (final a in h.adjustments) StockMove(a.date, a.qty),
      ],
    ];
    final series = sampleSeries(stockSeries(item.openingStock, item.createdAt, moves));
    final fmt = DateFormat('d MMM');
    final points = [for (final e in series) ChartPoint(fmt.format(e.key), e.value)];
    if (points.length == 1) points.add(ChartPoint('Now', points.first.value));
    return Panel(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Stock movement', style: context.tt.titleSmall)),
          Text('${moves.length} change${moves.length == 1 ? '' : 's'}', style: context.tt.bodySmall),
        ]),
        const SizedBox(height: Space.md),
        AreaChart(
          points: points,
          height: 170,
          color: AppColors.brand,
          format: (v) => '${qtyFmt(v)} ${item.unit}',
        ),
      ]),
    );
  }

  Widget _details(BuildContext context, Item item) => Panel(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
        child: Column(children: [
          if (_gst || item.taxRate > 0) InfoRow('GST rate', gstLabel(item.taxRate)),
          if (_gst || item.hsn.isNotEmpty) InfoRow(item.itemType == 'service' ? 'SAC code' : 'HSN code', item.hsn.ifEmpty('Not set')),
          InfoRow('Unit', item.unit),
          if (item.secondUnitSize > 0)
            InfoRow('Second unit', '1 ${item.secondUnit} is ${qtyFmt(item.secondUnitSize)} ${item.unit}'),
          if (item.mrp > 0) InfoRow('MRP', inr(item.mrp)),
          if (item.code.isNotEmpty) InfoRow('Item code', item.code),
          if (item.category.isNotEmpty) InfoRow('Category', item.category),
          if (item.itemType == 'product')
            InfoRow('Opening stock', '${qtyFmt(item.openingStock)} ${item.unit}'),
          if (item.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: Align(alignment: Alignment.centerLeft, child: Text(item.description, style: context.tt.bodyMedium)),
            ),
        ]),
      );

  Widget _historyHeader(BuildContext context, bool isService) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.xs, Space.xl, Space.xs, Space.md),
        child: Row(children: [
          Expanded(child: Text('Transactions', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
          if (!isService)
            SizedBox(
              width: 220,
              child: FilterChipBar<_HistFilter>(
                options: const [
                  FilterOption(_HistFilter.all, 'All'),
                  FilterOption(_HistFilter.stockIn, 'In'),
                  FilterOption(_HistFilter.stockOut, 'Out'),
                ],
                selected: _filter,
                onSelected: (v) => setState(() => _filter = v),
              ),
            ),
        ]),
      );

  List<_Entry> _entries(Item item, ({List<(Txn, TxnLine)> lines, List<StockAdjustment> adjustments})? h) {
    if (h == null) return const [];
    final out = <_Entry>[];
    for (final (t, l) in h.lines) {
      final type = typeOf(t);
      final sign = isActive(t) ? type.stockSign : 0;
      out.add(_Entry(
        date: t.date,
        txn: t,
        title: t.partyName.isEmpty ? (type.side == TxnSide.sale ? 'Cash sale' : type.label) : t.partyName,
        subtitle: [
          type.shortLabel,
          docNumber(t),
          '${qtyFmt(l.qty)}${l.unitFactor == 1 ? '' : ' ${l.unit}'} × ${inr(l.rate)}',
          if (t.status != 'active') t.status,
        ].where((x) => x.isNotEmpty).join(', '),
        qty: sign == 0 ? null : sign * l.stockQty,
        icon: iconFor(type),
        color: colorFor(type),
      ));
    }
    for (final a in h.adjustments) {
      out.add(_Entry(
        date: a.date,
        adjustment: a,
        title: a.note.isEmpty ? 'Stock adjustment' : a.note,
        subtitle: 'Adjustment, ${dateFmt(a.date)}',
        qty: a.qty,
        icon: Icons.tune_rounded,
        color: AppColors.violet,
      ));
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    if (item.itemType == 'product' && item.openingStock != 0) {
      out.add(_Entry(
        date: item.createdAt,
        title: 'Opening stock',
        subtitle: dateFmt(item.createdAt),
        qty: item.openingStock,
        icon: Icons.flag_rounded,
        color: AppColors.accent,
      ));
    }
    return out;
  }

  Widget _history(BuildContext context, List<_Entry> all) {
    final list = all.where((e) => switch (_filter) {
          _HistFilter.all => true,
          _HistFilter.stockIn => (e.qty ?? 0) > 0,
          _HistFilter.stockOut => (e.qty ?? 0) < 0,
        }).toList();
    if (list.isEmpty) {
      return Panel(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(children: [
          Icon(Icons.history_rounded, color: context.cs.onSurfaceVariant),
          const SizedBox(height: Space.sm),
          Text(all.isEmpty ? 'No sales or purchases of this item yet.' : 'Nothing in this filter.',
              style: context.tt.bodyMedium, textAlign: TextAlign.center),
        ]),
      );
    }
    return Panel(
      padding: const EdgeInsets.all(Space.xs),
      child: Column(children: [
        for (var i = 0; i < list.length && i < 60; i++) ...[
          if (i > 0) Divider(height: 1, indent: 60, color: context.line),
          _entryRow(context, list[i]),
        ],
      ]),
    );
  }

  Widget _entryRow(BuildContext context, _Entry e) {
    final q = e.qty;
    final qtyText = q == null ? '—' : '${q > 0 ? '+' : '−'}${qtyFmt(q.abs())}';
    return _withDelete(e, ListRow(
      dense: true,
      onTap: e.txn != null ? () => openTxn(context, e.txn!) : null,
      leading: IconBadge(e.icon, color: e.color, size: 34),
      title: e.title,
      subtitle: e.txn != null ? '${dateFmt(e.date)}, ${e.subtitle}' : e.subtitle,
      trailing: Text(qtyText,
          style: context.tt.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: tabular,
            color: q == null ? context.cs.onSurfaceVariant : (q > 0 ? AppColors.positive : AppColors.negative),
          )),
    ));
  }
}

/// Bottom sheet to add or remove stock with a reason, or to set it to a
/// counted quantity; shows the new level as you type.
Future<void> showAdjustStockSheet(BuildContext context, WidgetRef ref, Item item, double stock) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useRootNavigator: true,
      builder: (_) => _AdjustSheet(item: item, stock: stock),
    );

enum _Adjust { add, remove, count }

class _AdjustSheet extends ConsumerStatefulWidget {
  const _AdjustSheet({required this.item, required this.stock});
  final Item item;
  final double stock;

  @override
  ConsumerState<_AdjustSheet> createState() => _AdjustSheetState();
}

class _AdjustSheetState extends ConsumerState<_AdjustSheet> {
  final _qty = TextEditingController();
  final _note = TextEditingController();
  _Adjust _mode = _Adjust.add;
  bool _saving = false;
  DateTime _date = dateOnly(DateTime.now());

  static const _reasonsIn = ['Stock count', 'Returned by customer', 'Found', 'Production'];
  static const _reasonsOut = ['Stock count', 'Damaged', 'Expired', 'Lost', 'Free sample', 'Own use'];

  @override
  void initState() {
    super.initState();
    _qty.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  double get _stock => ref.read(snapshotProvider).value?.stock[widget.item.id] ?? widget.stock;

  /// The change to stock: what was typed, or what a count differs by.
  double get _change {
    final q = parseAmount(_qty.text);
    final d = switch (_mode) {
      _Adjust.add => q,
      _Adjust.remove => -q,
      _Adjust.count => _qty.text.trim().isEmpty ? 0.0 : q - _stock,
    };
    return (d * 1000).roundToDouble() / 1000;
  }

  Future<void> _save() async {
    final change = _change;
    if (_saving || change == 0) return;
    setState(() => _saving = true);
    final count = _mode == _Adjust.count;
    final note = _note.text.trim();
    try {
      await ref.read(itemRepoProvider).adjustStock(widget.item.id, change,
          count ? dateOnly(DateTime.now()) : _date, count && note.isEmpty ? 'Stock count' : note);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, 'Could not save. Stock was not changed: $e');
      return;
    }
    if (!mounted) return;
    HapticFeedback.lightImpact();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final q = parseAmount(_qty.text);
    ref.watch(snapshotProvider);
    final stock = _stock, change = _change;
    final after = stock + change;
    final unit = widget.item.unit;
    final count = _mode == _Adjust.count;
    final label = switch (_mode) {
      _Adjust.count when _qty.text.trim().isEmpty => 'Enter the counted quantity',
      _Adjust.count when change == 0 => 'Same as now, nothing to change',
      _Adjust.count => 'Set to ${qtyFmt(q)} $unit',
      _ when q <= 0 => 'Enter a quantity',
      _Adjust.add => 'Add ${qtyFmt(q)} $unit',
      _Adjust.remove => 'Remove ${qtyFmt(q)} $unit',
    };
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, MediaQuery.viewInsetsOf(context).bottom + Space.lg),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Adjust stock', style: context.tt.titleLarge),
        Text('${widget.item.name}, now ${qtyFmt(stock)} $unit', style: context.tt.bodySmall),
        const SizedBox(height: Space.lg),
        SegmentedButton<_Adjust>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: _Adjust.add, label: Text('Add')),
            ButtonSegment(value: _Adjust.remove, label: Text('Remove')),
            ButtonSegment(value: _Adjust.count, label: Text('Set count')),
          ],
          selected: {_mode},
          onSelectionChanged: (s) => setState(() {
            _mode = s.first;
            _note.clear();
          }),
        ),
        const SizedBox(height: Space.lg),
        Row(children: [
          Expanded(
            child: TextField(
              key: const Key('adjust-qty'),
              controller: _qty,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, fontFeatures: tabular),
              decoration: InputDecoration(labelText: count ? 'Set to counted quantity' : 'Quantity', suffixText: unit),
              onSubmitted: (_) => _save(),
            ),
          ),
          if (!count) const SizedBox(width: Space.md),
          if (!count) for (final n in const [1, 5, 10])
            Padding(
              padding: const EdgeInsets.only(left: Space.xs),
              child: ActionPill(
                label: '+$n',
                onPressed: () {
                  _qty.text = qtyInput(q + n);
                  _qty.selection = TextSelection.collapsed(offset: _qty.text.length);
                },
              ),
            ),
        ]),
        const SizedBox(height: Space.md),
        if (!count) Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
          for (final r in _mode == _Adjust.add ? _reasonsIn : _reasonsOut)
            ChoiceChip(
              label: Text(r),
              selected: _note.text == r,
              onSelected: (_) => setState(() => _note.text = _note.text == r ? '' : r),
            ),
        ]),
        const SizedBox(height: Space.md),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _note,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Reason (optional)'),
            ),
          ),
          if (!count) const SizedBox(width: Space.md),
          if (!count) Expanded(child: DateField(label: 'Date', value: _date, onChanged: (d) => setState(() => _date = d ?? _date))),
        ]),
        const SizedBox(height: Space.lg),
        Panel(
          elevated: false,
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
          child: Row(children: [
            Expanded(
              child: Text(
                  count && change != 0
                      ? 'New stock (${change > 0 ? '+' : '−'}${qtyFmt(change.abs())})'
                      : 'New stock',
                  style: context.tt.bodyMedium),
            ),
            Text('${qtyFmt(after)} $unit',
                style: context.tt.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: tabular,
                    color: after < 0 ? AppColors.negative : null)),
          ]),
        ),
        const SizedBox(height: Space.lg),
        GradientButton(
          label: label,
          icon: Icons.check_rounded,
          expand: true,
          onPressed: change == 0 || _saving ? null : _save,
        ),
      ]),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
