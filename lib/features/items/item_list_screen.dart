import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/responsive.dart';
import '../nav.dart';
import 'bulk_price_screen.dart';
import 'item_actions.dart';
import 'item_form_screen.dart';
import 'item_import_screen.dart';
import 'item_logic.dart';

enum _StockFilter { all, products, low, out, services, hidden }

enum _Sort {
  name('Name'),
  stockLow('Lowest stock first'),
  value('Highest stock value first');

  const _Sort(this.label);
  final String label;
}

/// Entry screen of the Items section (area 2): stock value at a glance,
/// low and out-of-stock counts, list or grid, category and stock chips,
/// and search by name, code or HSN.
class ItemListScreen extends ConsumerStatefulWidget {
  const ItemListScreen({super.key, this.lowStockOnly = false});
  final bool lowStockOnly;

  @override
  ConsumerState<ItemListScreen> createState() => _ItemListScreenState();
}

class _ItemListScreenState extends ConsumerState<ItemListScreen> {
  String _q = '';
  String? _category;
  late _StockFilter _stock = widget.lowStockOnly ? _StockFilter.low : _StockFilter.all;
  bool _grid = false;
  _Sort _sort = _Sort.name;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _add() => push(context, const ItemFormScreen());
  void _import() => push(context, const ItemImportScreen());
  void _prices() => push(context, BulkPriceScreen(category: _category));

  /// Every category in use. A filter on one that is gone is dropped.
  List<String> _categories(BooksSnapshot s) {
    final out = {for (final i in s.items) if (i.category.isNotEmpty) i.category}.toList()..sort();
    if (!out.contains(_category)) _category = null;
    return out;
  }

  int _hiddenCount(BooksSnapshot s) => s.allItems.length - s.items.length;

  /// The items to list, filtered and sorted.
  List<Item> _visible(BooksSnapshot s) {
    if (_stock == _StockFilter.hidden && _hiddenCount(s) == 0) _stock = _StockFilter.all;
    final from = _stock == _StockFilter.hidden ? s.allItems.where((i) => !i.isActive) : s.items;
    final list = from.where((i) => _passes(i, s.stock[i.id] ?? 0)).toList();
    switch (_sort) {
      case _Sort.name:
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case _Sort.stockLow:
        list.sort((a, b) {
          int rank(Item i) => i.itemType == 'service' ? 1 : 0;
          final r = rank(a).compareTo(rank(b));
          return r != 0 ? r : (s.stock[a.id] ?? 0).compareTo(s.stock[b.id] ?? 0);
        });
      case _Sort.value:
        list.sort((a, b) => stockValue([b], s.stock).compareTo(stockValue([a], s.stock)));
    }
    return list;
  }

  bool _passes(Item i, double stock) {
    final st = stockState(i, stock);
    switch (_stock) {
      case _StockFilter.all || _StockFilter.hidden:
        break;
      case _StockFilter.products:
        if (st == StockState.service) return false;
      case _StockFilter.low:
        if (st != StockState.low && st != StockState.out) return false;
      case _StockFilter.out:
        if (st != StockState.out) return false;
      case _StockFilter.services:
        if (st != StockState.service) return false;
    }
    if (_category != null && i.category != _category) return false;
    final q = _q.trim().toLowerCase();
    return q.isEmpty ||
        i.name.toLowerCase().contains(q) ||
        i.code.toLowerCase().contains(q) ||
        i.hsn.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final wide = isWide(context);
    final s = snap.value;
    if (isPhone(context)) return _phone(context, s);
    return AppPage(
      title: 'Items',
      subtitle: s == null ? null : s.items.length == 1 ? '1 product or service' : '${s.items.length} products and services',
      actions: [
        IconButton(
          tooltip: _grid ? 'Show as list' : 'Show as grid',
          icon: Icon(_grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded),
          onPressed: () => setState(() => _grid = !_grid),
        ),
        PopupMenuButton<_Sort>(
          tooltip: 'Sort',
          icon: const Icon(Icons.sort_rounded),
          initialValue: _sort,
          onSelected: (v) => setState(() => _sort = v),
          itemBuilder: (_) => [for (final v in _Sort.values) PopupMenuItem(value: v, child: Text(v.label))],
        ),
        PopupMenuButton<VoidCallback>(
          key: const Key('items-more'),
          tooltip: 'More',
          onSelected: (f) => f(),
          itemBuilder: (_) => [
            if (s != null && s.items.isNotEmpty) PopupMenuItem(value: _prices, child: const Text('Change prices')),
            PopupMenuItem(value: _import, child: const Text('Import from CSV')),
          ],
        ),
        if (wide)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: GradientButton(label: 'Add Item', icon: Icons.add_rounded, height: 40, onPressed: _add),
          ),
      ],
      toolbar: SearchPill(
        hint: 'Search name, code or HSN',
        controller: _search,
        onChanged: (v) => setState(() => _q = v),
        trailing: _q.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => setState(() {
                  _search.clear();
                  _q = '';
                }),
              ),
      ),
      floatingActionButton: wide
          ? null
          : FloatingActionButton.extended(
              heroTag: 'add-item',
              onPressed: _add,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Item'),
            ),
      onRefresh: () async => ref.invalidate(snapshotProvider),
      children: s == null ? const [SizedBox(height: 640, child: SkeletonList(count: 6))] : _content(context, s),
    );
  }

  // ------------------------------------------------------------ phone

  Widget _phone(BuildContext context, BooksSnapshot? s) {
    final fab = PhoneFab(key: const Key('items-fab'), label: 'New item', onPressed: _add);
    final menu = IconButton(
      key: const Key('items-more'),
      tooltip: 'More',
      icon: const Icon(Icons.more_vert_rounded),
      onPressed: () => showActionSheet(context, title: 'Items', actions: [
        if (s != null && s.items.isNotEmpty) SheetAction(Icons.price_change_outlined, 'Change prices', _prices),
        SheetAction(Icons.upload_file_rounded, 'Import from CSV', _import),
      ]),
    );
    if (s == null) {
      return PhoneListScaffold(
        title: 'Items',
        fab: fab,
        empty: const SizedBox(height: 520, child: SkeletonList(count: 6)),
      );
    }
    if (s.allItems.isEmpty) {
      return PhoneListScaffold(
        title: 'Items',
        actions: [menu],
        fab: fab,
        empty: SizedBox(
          height: 460,
          child: EmptyIllustration(
            icon: Icons.inventory_2_rounded,
            title: 'Add your first item',
            message: 'Save the products and services you sell with their price, and billing takes a few taps.',
            action: FilledButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Create your first item'),
            ),
          ),
        ),
      );
    }
    final products = s.items.where((i) => i.itemType == 'product').toList();
    final value = stockValue(products, s.stock, registered: ref.watch(businessProvider).value?.isGstRegistered ?? true);
    final low = products.where((i) => stockState(i, s.stock[i.id] ?? 0) == StockState.low).length;
    final out = products.where((i) => stockState(i, s.stock[i.id] ?? 0) == StockState.out).length;
    final services = s.items.length - products.length;
    final categories = _categories(s);
    final list = _visible(s);
    final hidden = _hiddenCount(s);
    return PhoneListScaffold(
      title: 'Items',
      actions: [
        IconButton(
          key: const Key('items-sort'),
          tooltip: 'Sort',
          icon: const Icon(Icons.sort_rounded),
          onPressed: () async {
            final v = await showChoiceSheet<_Sort>(context,
                title: 'Sort by', selected: _sort, options: [for (final v in _Sort.values) ChoiceOption(v, v.label)]);
            if (v != null) setState(() => _sort = v);
          },
        ),
        menu,
      ],
      searchHint: 'Search name, code or HSN',
      onSearch: (q) => setState(() => _q = q),
      fab: fab,
      onRefresh: () async => ref.invalidate(snapshotProvider),
      header: SummaryStrip(
        items: [
          SummaryItem('Stock value', inrShort(value), onTap: () => setState(() => _stock = _StockFilter.all)),
          SummaryItem(
            'Low stock',
            '$low',
            color: low > 0 ? AppColors.warning : null,
            onTap: () => setState(() => _stock = _StockFilter.low),
          ),
          SummaryItem(
            'Out of stock',
            '$out',
            color: out > 0 ? AppColors.negative : null,
            onTap: () => setState(() => _stock = _StockFilter.out),
          ),
        ],
      ),
      filterBar: Row(children: [
        Flexible(
          child: FilterDropdownButton<_StockFilter>(
            key: const Key('items-filter'),
            title: 'Show items',
            value: _stock,
            onChanged: (v) => setState(() => _stock = v),
            options: [
              ChoiceOption(_StockFilter.all, 'All items', count: s.items.length),
              ChoiceOption(_StockFilter.products, 'Products', count: products.length),
              ChoiceOption(_StockFilter.services, 'Services', count: services),
              ChoiceOption(_StockFilter.low, 'Low stock', subtitle: 'Running low or out of stock', count: low + out),
              ChoiceOption(_StockFilter.out, 'Out of stock', count: out),
              if (hidden > 0) ChoiceOption(_StockFilter.hidden, 'Hidden', subtitle: 'Deleted, but on old documents', count: hidden),
            ],
          ),
        ),
        if (categories.isNotEmpty) ...[
          const SizedBox(width: Space.md),
          Flexible(
            child: Align(
              alignment: Alignment.centerRight,
              child: FilterDropdownButton<String>(
                key: const Key('items-category'),
                title: 'Category',
                value: _category ?? '',
                onChanged: (c) => setState(() => _category = c.isEmpty ? null : c),
                options: [
                  const ChoiceOption('', 'All categories'),
                  for (final c in categories)
                    ChoiceOption(c, c, count: s.items.where((i) => i.category == c).length),
                ],
              ),
            ),
          ),
        ],
      ]),
      empty: list.isEmpty
          ? SizedBox(
              height: 460,
              child: EmptyIllustration(
                icon: Icons.search_off_rounded,
                title: 'No items match',
                message: 'Try another search or filter.',
                action: TextButton(
                  onPressed: () => setState(() {
                    _category = null;
                    _stock = _StockFilter.all;
                  }),
                  child: const Text('Show all items'),
                ),
              ),
            )
          : null,
      slivers: [
        SliverList.builder(
          itemCount: list.length,
          itemBuilder: (c, i) => ItemPhoneRow(item: list[i], stock: s.stock[list[i].id] ?? 0),
        ),
      ],
    );
  }

  List<Widget> _content(BuildContext context, BooksSnapshot s) {
    if (s.allItems.isEmpty) {
      return [
        const SizedBox(height: Space.xxl),
        EmptyIllustration(
          icon: Icons.inventory_2_rounded,
          title: 'Add your first item',
          message: 'Save the products and services you sell with their price, and billing takes a few taps.',
          action: GradientButton(label: 'Create an item', icon: Icons.add_rounded, onPressed: _add),
        ),
      ];
    }
    final products = s.items.where((i) => i.itemType == 'product').toList();
    final value = stockValue(products, s.stock, registered: ref.watch(businessProvider).value?.isGstRegistered ?? true);
    final low = products.where((i) => stockState(i, s.stock[i.id] ?? 0) == StockState.low).length;
    final out = products.where((i) => stockState(i, s.stock[i.id] ?? 0) == StockState.out).length;
    final categories = _categories(s);
    final list = _visible(s);
    final hidden = _hiddenCount(s);

    return [
      const SizedBox(height: Space.sm),
      FadeSlideIn(
        child: AutoGrid(minItemWidth: 180, maxColumns: 3, children: [
          StatCard(
            label: 'Stock value',
            value: inr(value),
            animateValue: value,
            formatValue: inr,
            icon: Icons.inventory_rounded,
            color: AppColors.brand,
            caption: 'At purchase price',
            onTap: () => setState(() => _stock = _StockFilter.all),
          ),
          StatCard(
            label: 'Low stock',
            value: '$low',
            icon: Icons.trending_down_rounded,
            color: AppColors.warning,
            caption: low == 0 ? 'Nothing running low' : 'At or below the alert level',
            onTap: () => setState(() => _stock = _StockFilter.low),
          ),
          StatCard(
            label: 'Out of stock',
            value: '$out',
            icon: Icons.remove_shopping_cart_rounded,
            color: AppColors.negative,
            caption: out == 0 ? 'Everything in stock' : 'Reorder these soon',
            onTap: () => setState(() => _stock = _StockFilter.out),
          ),
        ]),
      ),
      const SizedBox(height: Space.lg),
      FilterChipBar<_StockFilter>(
        options: [
          FilterOption(_StockFilter.all, 'All', count: s.items.length),
          FilterOption(_StockFilter.low, 'Low stock', count: low + out, icon: Icons.warning_amber_rounded),
          FilterOption(_StockFilter.out, 'Out of stock', count: out),
          FilterOption(_StockFilter.services, 'Services',
              count: s.items.where((i) => i.itemType == 'service').length),
          if (hidden > 0)
            FilterOption(_StockFilter.hidden, 'Hidden', count: hidden, icon: Icons.visibility_off_outlined),
        ],
        selected: _stock,
        onSelected: (v) => setState(() => _stock = v),
      ),
      if (categories.isNotEmpty) ...[
        const SizedBox(height: Space.sm),
        FilterChipBar<String?>(
          options: [
            const FilterOption(null, 'All categories', icon: Icons.category_outlined),
            for (final c in categories) FilterOption(c, c),
          ],
          selected: _category,
          onSelected: (v) => setState(() => _category = v),
        ),
      ],
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: Space.xl),
          child: EmptyIllustration(
            icon: Icons.search_off_rounded,
            title: 'No items match',
            message: 'Try another search or filter.',
            action: TextButton(
              onPressed: () => setState(() {
                _search.clear();
                _q = '';
                _category = null;
                _stock = _StockFilter.all;
              }),
              child: const Text('Clear filters'),
            ),
          ),
        )
      else if (_grid)
        Padding(
          padding: const EdgeInsets.only(top: Space.lg),
          child: AutoGrid(
            minItemWidth: 170,
            children: [
              for (final (idx, i) in list.indexed)
                FadeSlideIn(
                  index: idx,
                  child: ItemCard(item: i, stock: s.stock[i.id] ?? 0, onTap: () => openItem(context, i.id)),
                ),
            ],
          ),
        )
      else
        ..._groupedList(context, s, list),
    ];
  }

  List<Widget> _groupedList(BuildContext context, BooksSnapshot s, List<Item> list) {
    final groups = _sort == _Sort.name
        ? groupBy(list, (Item i) => letterOf(i.name)).entries.toList()
        : [MapEntry(_sort.label, list)];
    return [
      for (final (gi, g) in groups.indexed) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xs, Space.xl, Space.xs, Space.sm),
          child: Text(g.key, style: context.tt.labelLarge?.copyWith(color: context.cs.onSurfaceVariant)),
        ),
        FadeSlideIn(
          index: gi,
          child: Panel(
            padding: const EdgeInsets.all(Space.xs),
            child: Column(children: [
              for (var k = 0; k < g.value.length; k++) ...[
                if (k > 0) Divider(height: 1, indent: 64, color: context.line),
                ItemRow(item: g.value[k], stock: s.stock[g.value[k].id] ?? 0),
              ],
            ]),
          ),
        ),
      ],
    ];
  }
}

/// Status chip for low or out of stock products; null otherwise.
StatusChip? itemStockChip(Item i, double stock) => switch (stockState(i, stock)) {
  StockState.out => const StatusChip('Out of stock', tone: StatusTone.danger),
  StockState.low => const StatusChip('Low stock', tone: StatusTone.warning),
  _ => null,
};

/// One item in the phone list: name and sale price, stock (or "Service")
/// and a low or out of stock chip. Long-press for quick actions.
class ItemPhoneRow extends ConsumerWidget {
  const ItemPhoneRow({super.key, required this.item, required this.stock});
  final Item item;
  final double stock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = item.itemType == 'service';
    return PhoneListRow(
      key: ValueKey('item-row-${item.id}'),
      leading: ItemAvatar(item),
      title: item.name,
      subtitle: service ? 'Service' : '${qtyFmt(stock)} ${item.unit} in stock'.replaceAll('  ', ' '),
      amount: inr(item.salePrice),
      status: item.isActive ? itemStockChip(item, stock) : const StatusChip('Hidden', tone: StatusTone.neutral),
      onTap: () => openItem(context, item.id),
      onLongPress: () => showActionSheet(
        context,
        title: item.name,
        actions: [
          SheetAction(Icons.open_in_new_rounded, 'Open', () => openItem(context, item.id)),
          SheetAction(Icons.edit_outlined, 'Edit', () => push(context, ItemFormScreen(item: item))),
          SheetAction(Icons.receipt_long_rounded, 'New sale', () => openNewTxn(context, TxnType.saleInvoice, itemId: item.id)),
          if (!service)
            SheetAction(Icons.shopping_bag_outlined, 'New purchase', () => openNewTxn(context, TxnType.purchaseBill, itemId: item.id)),
          if (item.isActive)
            SheetAction(Icons.delete_outline_rounded, 'Delete', () => deleteItem(context, ref, item), destructive: true)
          else
            SheetAction(Icons.visibility_outlined, 'Show again', () => showItemAgain(context, ref, item)),
        ],
      ),
    );
  }
}

/// Colour that stands for an item: its category if any, else its name.
Color itemColor(Item i) {
  final key = i.category.isNotEmpty ? i.category : i.name;
  return AppColors.series[key.codeUnits.fold(0, (a, b) => a + b) % AppColors.series.length];
}

/// Rounded square with the item's initials in its colour.
class ItemAvatar extends StatelessWidget {
  const ItemAvatar(this.item, {super.key, this.size = 40});
  final Item item;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = itemColor(item);
    final words = item.name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final initials = words.isEmpty
        ? '?'
        : (words.length == 1 ? words.first.substring(0, words.first.length.clamp(0, 2)) : '${words[0][0]}${words[1][0]}')
            .toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withValues(alpha: context.isDark ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      alignment: Alignment.center,
      child: item.itemType == 'service'
          ? Icon(Icons.handyman_rounded, color: c, size: size * 0.5)
          : Text(initials,
              style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: size * 0.36, fontFamily: 'Inter')),
    );
  }
}

/// Stock badge: "In stock", "Low", "Out of stock" or "Service".
Widget stockBadge(Item i, double stock) => switch (stockState(i, stock)) {
      StockState.service => const Badge2('Service', color: AppColors.violet),
      StockState.out => const Badge2('Out of stock', color: AppColors.negative),
      StockState.low => const Badge2('Low', color: AppColors.warning),
      StockState.inStock => const Badge2('In stock', color: AppColors.positive),
    };

class ItemRow extends StatelessWidget {
  const ItemRow({super.key, required this.item, required this.stock});
  final Item item;
  final double stock;

  @override
  Widget build(BuildContext context) {
    final st = stockState(item, stock);
    final service = st == StockState.service;
    return ListRow(
      onTap: () => openItem(context, item.id),
      leading: ItemAvatar(item),
      title: item.name,
      subtitle: [
        inr(item.salePrice),
        if (item.hsn.isNotEmpty) '${service ? 'SAC' : 'HSN'} ${item.hsn}',
        if (item.taxRate > 0) 'GST ${gstLabel(item.taxRate)}',
        if (item.code.isNotEmpty) item.code,
      ].join(' · '),
      trailing: service
          ? null
          : Text(
              '${qtyFmt(stock)} ${item.unit}',
              style: context.tt.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: tabular,
                color: st == StockState.out
                    ? AppColors.negative
                    : st == StockState.low
                        ? AppColors.warning
                        : null,
              ),
            ),
      trailingSub: item.isActive ? stockBadge(item, stock) : const Badge2('Hidden', color: AppColors.inkSoft),
    );
  }
}

class ItemCard extends StatelessWidget {
  const ItemCard({super.key, required this.item, required this.stock, required this.onTap});
  final Item item;
  final double stock;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final st = stockState(item, stock);
    final low = item.lowStockAlert > 0 ? (stock / (item.lowStockAlert * 3)).clamp(0.0, 1.0) : null;
    return Pressable(
      onTap: onTap,
      child: Panel(
        onTap: onTap,
        padding: const EdgeInsets.all(Space.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ItemAvatar(item, size: 44),
            const Spacer(),
            stockBadge(item, stock),
          ]),
          const SizedBox(height: Space.md),
          // Two lines are always reserved so cards in a row line up.
          SizedBox(
            height: _twoLines(context),
            child: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
          ),
          const SizedBox(height: 2),
          Text(item.category.isEmpty && item.taxRate > 0 ? 'GST ${gstLabel(item.taxRate)}' : item.category,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
          const SizedBox(height: Space.md),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: MoneyText(inr(item.salePrice), size: 17)),
            if (st != StockState.service)
              Text('${qtyFmt(stock)} ${item.unit}',
                  style: context.tt.labelMedium?.copyWith(fontFeatures: tabular)),
          ]),
          if (st != StockState.service && low != null) ...[
            const SizedBox(height: Space.sm),
            ProgressBar(
              value: low,
              height: 5,
              color: st == StockState.out
                  ? AppColors.negative
                  : st == StockState.low
                      ? AppColors.warning
                      : AppColors.positive,
            ),
          ] else
            const SizedBox(height: Space.sm + 5),
        ]),
      ),
    );
  }
}

double _twoLines(BuildContext context) {
  final style = context.tt.titleSmall;
  final size = MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 14);
  return size * (style?.height ?? 1.43) * 2 + 2;
}
