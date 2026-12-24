import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import 'item_actions.dart';
import 'item_logic.dart';

/// Changes the sale or purchase price of many items by a percentage or an
/// amount. Every new price shows before it is saved, and Undo puts the old
/// ones back.
class BulkPriceScreen extends ConsumerStatefulWidget {
  const BulkPriceScreen({super.key, this.category});

  /// Shown first, when the item list was showing one category.
  final String? category;

  @override
  ConsumerState<BulkPriceScreen> createState() => _BulkPriceScreenState();
}

class _BulkPriceScreenState extends ConsumerState<BulkPriceScreen> {
  final _by = TextEditingController();
  final _picked = <int>{};
  late String? _category = widget.category;
  String _q = '';
  bool _purchase = false;
  bool _raise = true;
  bool _percent = true;
  bool _whole = false;
  bool _saving = false;

  @override
  void dispose() {
    _by.dispose();
    super.dispose();
  }

  double _old(Item i) => _purchase ? i.purchasePrice : i.salePrice;

  double _new(Item i) =>
      changedPrice(_old(i), parseAmount(_by.text) * (_raise ? 1 : -1), percent: _percent, wholeRupees: _whole);

  ItemsCompanion _with(Item i, double price) => _purchase
      ? ItemsCompanion(id: Value(i.id), purchasePrice: Value(price))
      : ItemsCompanion(id: Value(i.id), salePrice: Value(price));

  Future<void> _save(List<Item> items) async {
    if (_saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(itemRepoProvider);
    final before = [for (final i in items) _with(i, _old(i))];
    try {
      await repo.saveAll([for (final i in items) _with(i, _new(i))]);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, 'Could not save. No price was changed: $e');
      return;
    }
    if (mounted) Navigator.pop(context);
    showUndo(messenger, items.length == 1 ? '1 price changed' : '${items.length} prices changed',
        () => repo.saveAll(before));
  }

  Widget _choice(String a, String b, bool first, ValueChanged<bool> onChanged) => SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [ButtonSegment(value: true, label: Text(a)), ButtonSegment(value: false, label: Text(b))],
        selected: {first},
        onSelectionChanged: (s) => setState(() => onChanged(s.first)),
      );

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(snapshotProvider).value?.items ?? const <Item>[];
    final categories = {for (final i in all) if (i.category.isNotEmpty) i.category}.toList()..sort();
    final category = categories.contains(_category) ? _category : null;
    final q = _q.trim().toLowerCase();
    // An item without a price has nothing to change.
    final priced = all.where((i) => _old(i) > 0).toList();
    final list = priced
        .where((i) =>
            (category == null || i.category == category) &&
            (q.isEmpty || i.name.toLowerCase().contains(q) || i.code.toLowerCase().contains(q)))
        .toList();
    final picked = priced.where((i) => _picked.contains(i.id)).toList();
    final change = picked.where((i) => _new(i) != _old(i)).toList();
    final below = picked.where((i) => _new(i) <= 0).length;
    final allPicked = list.isNotEmpty && list.every((i) => _picked.contains(i.id));
    final what = _purchase ? 'purchase' : 'sale';

    return AppPage(
      title: 'Change prices',
      subtitle: 'Many items at once',
      maxWidth: 820,
      bottomBar: StickyActionBar(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (below > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: Text('${below == 1 ? '1 price' : '$below prices'} would fall to ₹0 or less. Use a smaller amount.',
                  style: context.tt.bodySmall?.copyWith(color: AppColors.negative)),
            ),
          GradientButton(
            key: const Key('bulk-save'),
            label: picked.isEmpty
                ? 'Tick the items to change'
                : change.isEmpty
                    ? 'Enter how much to change'
                    : 'Change ${change.length == 1 ? '1 $what price' : '${change.length} $what prices'}',
            expand: true,
            onPressed: change.isEmpty || below > 0 || _saving ? null : () => _save(change),
          ),
        ]),
      ),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          sliver: SliverMainAxisGroup(slivers: [
          SliverList.list(children: [
            const SizedBox(height: Space.sm),
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _choice('Sale price', 'Purchase price', !_purchase, (v) => _purchase = !v),
                const SizedBox(height: Space.sm),
                _choice('Increase', 'Decrease', _raise, (v) => _raise = v),
                const SizedBox(height: Space.md),
                Row(children: [
                  Expanded(
                    child: TextField(
                      key: const Key('bulk-by'),
                      controller: _by,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: amountFormatters,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'By how much'),
                    ),
                  ),
                  const SizedBox(width: Space.md),
                  _choice('%', '₹', _percent, (v) => _percent = v),
                ]),
                Material(type: MaterialType.transparency, child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Round to whole rupees'),
                  value: _whole,
                  onChanged: (v) => setState(() => _whole = v),
                )),
                if (_purchase)
                  Text('Profit on past sales stays as it was.', style: context.tt.bodySmall),
              ]),
            ),
            const SizedBox(height: Space.md),
            SearchPill(hint: 'Search name or code', onChanged: (v) => setState(() => _q = v)),
            if (categories.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: FilterDropdownButton<String>(
                    key: const Key('bulk-category'),
                    title: 'Category',
                    value: category ?? '',
                    onChanged: (c) => setState(() => _category = c.isEmpty ? null : c),
                    options: [
                      const ChoiceOption('', 'All categories'),
                      for (final c in categories) ChoiceOption(c, c),
                    ],
                  ),
                ),
              ),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.all(Space.xl),
                child: Text('No items with a $what price here.', textAlign: TextAlign.center),
              )
            else
              CheckboxListTile(
                key: const Key('bulk-all'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                value: allPicked,
                title: Text('All ${list.length} shown'),
                subtitle: picked.isEmpty ? null : Text('${picked.length} ticked'),
                onChanged: (_) => setState(() {
                  final ids = list.map((i) => i.id);
                  allPicked ? _picked.removeAll(ids) : _picked.addAll(ids);
                }),
              ),
          ]),
          SliverList.builder(
            itemCount: list.length,
            itemBuilder: (context, n) {
              final i = list[n];
              final on = _picked.contains(i.id);
              final now = _new(i);
              return CheckboxListTile(
                key: Key('bulk-${i.id}'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                value: on,
                title: Text(i.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  on && now != _old(i) ? '${inr(_old(i))} to ${inr(now)}' : inr(_old(i)),
                  style: !on || now == _old(i)
                      ? null
                      : TextStyle(
                          fontWeight: FontWeight.w700, color: now <= 0 ? AppColors.negative : context.cs.primary),
                ),
                onChanged: (_) => setState(() => on ? _picked.remove(i.id) : _picked.add(i.id)),
              );
            },
          ),
          ]),
        ),
      ],
    );
  }
}
