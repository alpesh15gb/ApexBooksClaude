import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../nav.dart';
import 'item_detail_screen.dart';
import 'item_form_screen.dart';

class ItemListScreen extends ConsumerStatefulWidget {
  const ItemListScreen({super.key, this.lowStockOnly = false});
  final bool lowStockOnly;

  @override
  ConsumerState<ItemListScreen> createState() => _ItemListScreenState();
}

class _ItemListScreenState extends ConsumerState<ItemListScreen> {
  String _q = '';
  String? _category;
  late bool _lowOnly = widget.lowStockOnly;

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(snapshotProvider);
    final isRoot = !Navigator.of(context).canPop();
    return Scaffold(
      appBar: AppBar(title: const Text('Items'), automaticallyImplyLeading: !isRoot),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-item',
        onPressed: () => push(context, const ItemFormScreen()),
        icon: const Icon(Icons.add),
        label: const Text('Add Item'),
      ),
      body: AsyncBody(
        value: snap,
        builder: (s) {
          final categories = {for (final i in s.items) if (i.category.isNotEmpty) i.category}.toList()..sort();
          final q = _q.toLowerCase();
          final list = s.items.where((i) {
            if (_category != null && i.category != _category) return false;
            final stock = s.stock[i.id] ?? 0;
            if (_lowOnly && !(i.itemType == 'product' && i.lowStockAlert > 0 && stock <= i.lowStockAlert)) {
              return false;
            }
            return q.isEmpty ||
                i.name.toLowerCase().contains(q) ||
                i.code.toLowerCase().contains(q) ||
                i.hsn.contains(q);
          }).toList();
          var stockValue = 0.0;
          for (final i in s.items) {
            if (i.itemType == 'product') stockValue += (s.stock[i.id] ?? 0) * i.purchasePrice;
          }
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    Text('${s.items.length} items'),
                    const Spacer(),
                    Text('Stock value ${inr(stockValue)}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: SearchBox(
                    hint: 'Search name, code or HSN', onChanged: (v) => setState(() => _q = v.trim())),
              ),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: FilterChip(
                        label: const Text('Low stock'),
                        selected: _lowOnly,
                        onSelected: (v) => setState(() => _lowOnly = v),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        label: const Text('All categories'),
                        selected: _category == null,
                        onSelected: (_) => setState(() => _category = null),
                      ),
                    ),
                    for (final c in categories)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Text(c),
                          selected: _category == c,
                          onSelected: (_) => setState(() => _category = c),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? EmptyState(
                        icon: Icons.inventory_2_outlined,
                        title: s.items.isEmpty ? 'Add your first item' : 'No items match',
                        message: s.items.isEmpty
                            ? 'Products and services with HSN/SAC, GST rate and price make billing faster.'
                            : null,
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: list.length,
                        separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
                        itemBuilder: (_, idx) {
                          final i = list[idx];
                          final stock = s.stock[i.id] ?? 0;
                          final low = i.itemType == 'product' && i.lowStockAlert > 0 && stock <= i.lowStockAlert;
                          return ListTile(
                            leading: TileIcon(i.itemType == 'service' ? Icons.handyman_outlined : Icons.inventory_2_outlined),
                            title: Text(i.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text([
                              'Sale ${inr(i.salePrice)}',
                              if (i.hsn.isNotEmpty) 'HSN ${i.hsn}',
                              'GST ${i.taxRate == i.taxRate.roundToDouble() ? i.taxRate.toInt() : i.taxRate}%',
                            ].join(' · ')),
                            trailing: i.itemType == 'service'
                                ? const Text('Service')
                                : Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text('${qtyFmt(stock)} ${i.unit}',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              color: stock < 0 || low ? AppColors.negative : null)),
                                      Text(low ? 'Low stock' : 'In stock',
                                          style: TextStyle(fontSize: 11, color: low ? AppColors.negative : null)),
                                    ],
                                  ),
                            onTap: () => push(context, ItemDetailScreen(itemId: i.id)),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
