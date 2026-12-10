import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

/// Add or edit an item. Pops with the saved item id.
class ItemFormScreen extends ConsumerStatefulWidget {
  const ItemFormScreen({super.key, this.item, this.initialName});
  final Item? item;
  final String? initialName;

  @override
  ConsumerState<ItemFormScreen> createState() => _ItemFormScreenState();
}

class _ItemFormScreenState extends ConsumerState<ItemFormScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name, _code, _hsn, _category, _sale, _purchase, _mrp,
      _opening, _low, _desc;
  late String _type, _unit;
  late double _tax;
  late bool _saleIncl, _purchaseIncl;

  @override
  void initState() {
    super.initState();
    final i = widget.item;
    _name = TextEditingController(text: i?.name ?? widget.initialName ?? '');
    _code = TextEditingController(text: i?.code ?? '');
    _hsn = TextEditingController(text: i?.hsn ?? '');
    _category = TextEditingController(text: i?.category ?? '');
    _sale = TextEditingController(text: numInput(i?.salePrice ?? 0));
    _purchase = TextEditingController(text: numInput(i?.purchasePrice ?? 0));
    _mrp = TextEditingController(text: numInput(i?.mrp ?? 0));
    _opening = TextEditingController(text: numInput(i?.openingStock ?? 0));
    _low = TextEditingController(text: numInput(i?.lowStockAlert ?? 0));
    _desc = TextEditingController(text: i?.description ?? '');
    _type = i?.itemType ?? 'product';
    _unit = i?.unit ?? 'PCS';
    _tax = i?.taxRate ?? 18;
    _saleIncl = i?.salePriceInclTax ?? false;
    _purchaseIncl = i?.purchasePriceInclTax ?? false;
  }

  @override
  void dispose() {
    for (final c in [_name, _code, _hsn, _category, _sale, _purchase, _mrp, _opening, _low, _desc]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final isService = _type == 'service';
    final c = ItemsCompanion(
      id: widget.item == null ? const Value.absent() : Value(widget.item!.id),
      name: Value(_name.text.trim()),
      itemType: Value(_type),
      code: Value(_code.text.trim()),
      hsn: Value(_hsn.text.trim()),
      unit: Value(_unit),
      category: Value(_category.text.trim()),
      salePrice: Value(parseAmount(_sale.text)),
      salePriceInclTax: Value(_saleIncl),
      purchasePrice: Value(parseAmount(_purchase.text)),
      purchasePriceInclTax: Value(_purchaseIncl),
      mrp: Value(parseAmount(_mrp.text)),
      taxRate: Value(_tax),
      openingStock: Value(isService ? 0 : parseAmount(_opening.text)),
      lowStockAlert: Value(isService ? 0 : parseAmount(_low.text)),
      description: Value(_desc.text.trim()),
    );
    final id = await ref.read(itemRepoProvider).save(c);
    if (mounted) Navigator.pop(context, id);
  }

  Widget _inclToggle(bool value, ValueChanged<bool> onChanged) => SegmentedButton<bool>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: const [
          ButtonSegment(value: false, label: Text('Without tax')),
          ButtonSegment(value: true, label: Text('With tax')),
        ],
        selected: {value},
        onSelectionChanged: (s) => onChanged(s.first),
      );

  @override
  Widget build(BuildContext context) {
    final isService = _type == 'service';
    return Scaffold(
      appBar: AppBar(title: Text(widget.item == null ? 'Add item' : 'Edit item')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(onPressed: _save, child: const Text('Save item')),
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'product', label: Text('Product'), icon: Icon(Icons.inventory_2_outlined)),
                ButtonSegment(value: 'service', label: Text('Service'), icon: Icon(Icons.handyman_outlined)),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() {
                _type = s.first;
                if (_type == 'service' && _unit == 'PCS') _unit = 'NOS';
              }),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              autofocus: widget.item == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Item name *'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _hsn,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: isService ? 'SAC code' : 'HSN code'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: PickerField(
                    label: 'Unit',
                    valueText: _unit,
                    onTap: () async {
                      final u = await showSearchPicker<String>(context,
                          title: 'Select unit', options: units, labelOf: (u) => u, selected: _unit);
                      if (u != null) setState(() => _unit = u);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _code,
                    decoration: const InputDecoration(labelText: 'Item code / barcode'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _category,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Category'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text('GST rate', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final r in gstRates)
                  ChoiceChip(
                    label: Text(rateLabel(r)),
                    selected: _tax == r,
                    onSelected: (_) => setState(() => _tax = r),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Sale price', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            AmountField(controller: _sale, label: 'Sale price'),
            const SizedBox(height: 8),
            _inclToggle(_saleIncl, (v) => setState(() => _saleIncl = v)),
            const SizedBox(height: 16),
            Text('Purchase price', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            AmountField(controller: _purchase, label: 'Purchase price'),
            const SizedBox(height: 8),
            _inclToggle(_purchaseIncl, (v) => setState(() => _purchaseIncl = v)),
            const SizedBox(height: 12),
            AmountField(controller: _mrp, label: 'MRP (optional)'),
            if (!isService) ...[
              const SizedBox(height: 16),
              Text('Stock', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: AmountField(
                      controller: _opening,
                      label: 'Opening stock',
                      prefix: null,
                      helper: widget.item == null ? null : 'Use Adjust stock for later changes',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AmountField(controller: _low, label: 'Low stock alert at', prefix: null),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _desc,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Description (optional)'),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
