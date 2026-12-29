import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import 'item_logic.dart';

/// Add or edit an item (area 2). Pops with the saved item id.
///
/// Essentials first (name, sale price, unit, GST), HSN help that suggests
/// codes from the name, purchase price and opening stock under "Stock", and
/// MRP, code, category and description under "More details". The bottom
/// bar shows the margin as you type. Ctrl S saves on desktop.
class ItemFormScreen extends ConsumerStatefulWidget {
  const ItemFormScreen({super.key, this.item, this.initialName});
  final Item? item;
  final String? initialName;

  @override
  ConsumerState<ItemFormScreen> createState() => _ItemFormScreenState();
}

class _ItemFormScreenState extends ConsumerState<ItemFormScreen> {
  final _form = GlobalKey<FormState>();
  final _nameFocus = FocusNode();
  late final TextEditingController _name, _code, _hsn, _category, _sale, _purchase, _mrp,
      _opening, _low, _desc;
  late String _type, _unit;
  late double _tax;
  late bool _saleIncl, _purchaseIncl;
  late bool _more;

  /// The day the opening stock was counted.
  late DateTime _openingDate;
  bool _saving = false;

  // Phone layout: the name error (it has no Form to validate) and whether
  // anything changed, for the discard check.
  String? _nameError;
  bool _dirty = false;

  bool get _isEdit => widget.item != null;

  /// A business that isn't registered can't charge GST, so it isn't asked
  /// for rates or HSN codes.
  bool get _gst => ref.watch(businessProvider).value?.isGstRegistered ?? true;

  /// A second unit the item is bought or sold in, and how many of the main
  /// one it holds.
  String _second = '';
  late final TextEditingController _secondSize;

  /// HSN code whose usual rate was taken over.
  String? _rateFrom;

  @override
  void initState() {
    super.initState();
    final i = widget.item;
    _name = TextEditingController(text: i?.name ?? widget.initialName ?? '');
    _code = TextEditingController(text: i?.code ?? '');
    _hsn = TextEditingController(text: i?.hsn ?? '');
    _category = TextEditingController(text: i?.category ?? '');
    String n(double? v) => v == null || v == 0 ? '' : numInput(v);
    _sale = TextEditingController(text: n(i?.salePrice));
    _purchase = TextEditingController(text: n(i?.purchasePrice));
    _mrp = TextEditingController(text: n(i?.mrp));
    _opening = TextEditingController(text: qtyInput(i?.openingStock ?? 0));
    _low = TextEditingController(text: qtyInput(i?.lowStockAlert ?? 0));
    _openingDate = dateOnly(i?.createdAt ?? DateTime.now());
    _desc = TextEditingController(text: i?.description ?? '');
    _type = i?.itemType ?? 'product';
    _unit = i?.unit ?? 'PCS';
    _second = i?.secondUnit ?? '';
    _secondSize = TextEditingController(text: _sizeText(i?.secondUnitSize ?? 0));
    final registered = ref.read(businessProvider).value?.isGstRegistered ?? true;
    _tax = i?.taxRate ?? (registered ? 18 : 0);
    _saleIncl = i?.salePriceInclTax ?? false;
    _purchaseIncl = i?.purchasePriceInclTax ?? false;
    _more = (i?.mrp ?? 0) > 0 || (i?.code ?? '').isNotEmpty || (i?.category ?? '').isNotEmpty ||
        (i?.description ?? '').isNotEmpty;
    for (final c in [_name, _hsn, _sale, _purchase]) {
      c.addListener(_refresh);
    }
    for (final c in [_name, _code, _hsn, _category, _sale, _purchase, _mrp, _opening, _low, _desc, _secondSize]) {
      // Also called when only the cursor moves, which changes nothing.
      var was = c.text;
      c.addListener(() {
        if (c.text == was) return;
        was = c.text;
        _dirty = true;
      });
    }
  }

  /// All the decimals a size needs: one PCS of a BOX of 12 is 0.0833333.
  static String _sizeText(double v) =>
      v == 0 ? '' : v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(7).replaceFirst(RegExp(r'0+$'), '');

  /// The size typed, or the exact one saved when the box wasn't changed.
  double get _secondSizeValue {
    final was = widget.item?.secondUnitSize ?? 0;
    return _secondSize.text == _sizeText(was) ? was : parseAmount(_secondSize.text);
  }

  bool get _hasSecond => _type != 'service' && _second.isNotEmpty && _second != _unit && _secondSizeValue > 0;

  void _change(VoidCallback fn) => setState(() {
        fn();
        _dirty = true;
      });

  void _refresh() => setState(() {});

  /// A service has no stock, so switching an item that has some says what
  /// happens to it. The figures are kept for switching back.
  Future<void> _setType(String type) async {
    if (type == _type) return;
    final item = widget.item;
    if (type == 'service' && item != null && item.itemType == 'product') {
      final hasStock = item.openingStock != 0 || await ref.read(itemRepoProvider).hasHistory(item.id);
      if (!mounted) return;
      if (hasStock) {
        final ok = await confirmDialog(
          context,
          title: 'Change to a service?',
          message: 'No stock is kept for a service, so the stock of ${item.name} will not show or count in '
              'your stock value. It comes back if you change it to a product again.',
          confirm: 'Change to service',
          destructive: false,
        );
        if (!ok || !mounted) return;
      }
    }
    _change(() {
      _type = type;
      if (_type == 'service' && _unit == 'PCS') _unit = 'NOS';
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _code, _hsn, _category, _sale, _purchase, _mrp, _opening, _low, _desc, _secondSize]) {
      c.dispose();
    }
    _nameFocus.dispose();
    super.dispose();
  }

  /// Not while adding an item from a bill, which waits for that one item.
  bool get _canAddAnother => !_isEdit && widget.initialName == null;

  Future<void> _save({bool another = false}) async {
    if (_saving || !_form.currentState!.validate()) return;
    await _persist(another: another);
  }

  Future<void> _phoneSave({bool another = false}) async {
    if (_saving) return;
    if (_name.text.trim().isEmpty) {
      setState(() => _nameError = 'Enter a name');
      return;
    }
    await _persist(another: another);
  }

  /// Ready for the next item. Type, unit, GST and category stay, as items
  /// added together are usually alike.
  void _startAnother() {
    final name = _name.text.trim();
    for (final c in [_name, _code, _hsn, _sale, _purchase, _mrp, _opening, _low, _desc, _secondSize]) {
      c.clear();
    }
    setState(() {
      _saving = false;
      _second = '';
      _rateFrom = null;
      _nameError = null;
      _openingDate = dateOnly(DateTime.now());
      _dirty = false;
    });
    _nameFocus.requestFocus();
    showSnack(context, '$name saved. Add the next one.');
  }

  Future<void> _persist({bool another = false}) async {
    if (_type != 'service' && _second.isNotEmpty && _second != _unit && _secondSizeValue <= 0) {
      showSnack(context, 'Enter how many $_unit are in 1 $_second, or choose No other unit');
      return;
    }
    setState(() => _saving = true);
    // An existing item keeps its stock figures when it becomes a service.
    final noStock = _type == 'service' && !_isEdit;
    final dateChanged = _openingDate != dateOnly(widget.item?.createdAt ?? DateTime.now());
    final c = ItemsCompanion(
      id: widget.item == null ? const Value.absent() : Value(widget.item!.id),
      name: Value(_name.text.trim()),
      itemType: Value(_type),
      code: Value(_code.text.trim()),
      hsn: Value(_hsn.text.trim()),
      unit: Value(_unit),
      secondUnit: Value(_hasSecond ? _second : ''),
      secondUnitSize: Value(_hasSecond ? _secondSizeValue : 0),
      category: Value(_category.text.trim()),
      salePrice: Value(parseAmount(_sale.text)),
      salePriceInclTax: Value(_saleIncl),
      purchasePrice: Value(parseAmount(_purchase.text)),
      purchasePriceInclTax: Value(_purchaseIncl),
      mrp: Value(parseAmount(_mrp.text)),
      taxRate: Value(_tax),
      openingStock: Value(noStock ? 0 : parseAmount(_opening.text)),
      lowStockAlert: Value(noStock ? 0 : parseAmount(_low.text)),
      createdAt: dateChanged ? Value(_openingDate) : const Value.absent(),
      description: Value(_desc.text.trim()),
    );
    final int id;
    try {
      id = await ref.read(itemRepoProvider).save(c);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, 'Could not save. Nothing was changed: $e');
      return;
    }
    if (!mounted) return;
    HapticFeedback.lightImpact();
    if (another) return _startAnother();
    Navigator.pop(context, id);
    showSnack(context, _isEdit ? 'Item updated' : '${_name.text.trim()} added');
  }

  /// HSN suggestions: by the code typed so far, else by words in the name.
  List<(String, String, double)> _hsnSuggestions() {
    final code = _hsn.text.trim();
    if (code.isNotEmpty) {
      final byCode = searchHsn(code, limit: 4);
      return byCode.length == 1 && byCode.first.$1 == code ? const [] : byCode;
    }
    final words = _name.text.toLowerCase().split(RegExp(r'[^a-z]+')).where((w) => w.length >= 3);
    final out = <(String, String, double)>[];
    for (final w in words) {
      for (final h in searchHsn(w.length > 4 ? w.substring(0, w.length - 1) : w, limit: 3)) {
        if (!out.contains(h)) out.add(h);
      }
    }
    return out.take(4).toList();
  }

  String _hsnHint(double rate) =>
      _tax == rate ? 'Usual GST ${rateLabel(rate)}, same as now' : 'Usual GST ${rateLabel(rate)}, now ${rateLabel(_tax)}';

  void _useHsn((String, String, double) h) => _change(() {
        _hsn.text = h.$1;
        _tax = h.$3;
        _rateFrom = h.$1;
      });

  Widget _inclToggle(bool value, ValueChanged<bool> onChanged) => SegmentedButton<bool>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: const [
          ButtonSegment(value: false, label: Text('Without GST')),
          ButtonSegment(value: true, label: Text('With GST')),
        ],
        selected: {value},
        onSelectionChanged: (s) => onChanged(s.first),
      );

  @override
  Widget build(BuildContext context) {
    final isService = _type == 'service';
    final categories = ref.watch(snapshotProvider).value?.items
            .map((i) => i.category)
            .where((c) => c.isNotEmpty)
            .toSet()
            .toList() ??
        <String>[];
    categories.sort();
    final m = marginOf(
      salePrice: parseAmount(_sale.text),
      saleInclTax: _saleIncl,
      purchasePrice: parseAmount(_purchase.text),
      purchaseInclTax: _purchaseIncl,
      rate: _tax,
    );
    final hasPurchase = parseAmount(_purchase.text) > 0;
    final suggestions = _hsnSuggestions();
    if (isPhone(context)) return _phone(context, categories, m, hasPurchase, suggestions);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
      },
      child: Focus(
        // A new item starts in its name.
        autofocus: _isEdit || (widget.initialName ?? '').isNotEmpty,
        child: UnsavedGuard(
          isDirty: () => _dirty && !_saving,
          child: Scaffold(
          appBar: AppBar(title: Text(_isEdit ? 'Edit item' : 'New item')),
          bottomNavigationBar: StickyActionBar(
            child: Row(children: [
              Expanded(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Margin per ${_unit.toLowerCase()}', style: context.tt.labelMedium),
                  Row(children: [
                    Flexible(
                      child: MoneyText(hasPurchase ? inr(m.amount) : '—',
                          size: 19,
                          color: !hasPurchase
                              ? context.cs.onSurfaceVariant
                              : m.amount < 0
                                  ? AppColors.negative
                                  : AppColors.positive),
                    ),
                    if (hasPurchase && m.percent != null) ...[
                      const SizedBox(width: 6),
                      Badge2('${m.percent!.toStringAsFixed(1)}%',
                          color: m.amount < 0 ? AppColors.negative : AppColors.positive),
                    ],
                  ]),
                ]),
              ),
              if (_canAddAnother) ...[
                OutlinedButton(
                  key: const Key('item-save-new'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: _saving ? null : () => _save(another: true),
                  child: const Text('Save & add another'),
                ),
                const SizedBox(width: Space.md),
              ],
              GradientButton(
                label: _isEdit ? 'Save changes' : 'Save item',
                icon: Icons.check_rounded,
                height: 48,
                onPressed: _saving ? null : _save,
              ),
            ]),
          ),
          body: Form(
            key: _form,
            child: FormColumns(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.xxxl),
              top: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'product', label: Text('Product'), icon: Icon(Icons.inventory_2_outlined)),
                    ButtonSegment(value: 'service', label: Text('Service'), icon: Icon(Icons.handyman_outlined)),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) => _setType(s.first),
                ),
              left: [
                _panel(context, 'Essentials', Icons.edit_note_rounded, [
                  TextFormField(
                    controller: _name,
                    focusNode: _nameFocus,
                    autofocus: !_isEdit && (widget.initialName ?? '').isEmpty,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                        labelText: 'Item name *', hintText: isService ? 'e.g. Installation charges' : 'e.g. Basmati rice 5 kg'),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
                  ),
                  const SizedBox(height: Space.md),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      flex: 3,
                      child: AmountField(controller: _sale, label: 'Sale price'),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      flex: 2,
                      child: PickerField(
                        label: 'Unit',
                        valueText: _unit,
                        onTap: () async {
                          final u = await showSearchPicker<String>(context,
                              title: 'Select unit', options: units, labelOf: (u) => u, selected: _unit);
                          if (u != null) _change(() => _unit = u);
                        },
                      ),
                    ),
                  ]),
                  if (!isService) ...[
                    const SizedBox(height: Space.md),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: PickerField(
                          key: const Key('item-second-unit'),
                          label: 'Also sold or bought in',
                          valueText: _second.isEmpty ? 'No other unit' : _second,
                          onTap: () async {
                            final u = await showSearchPicker<String>(context,
                                title: 'Second unit',
                                options: ['', for (final u in units) if (u != _unit) u],
                                labelOf: (u) => u.isEmpty ? 'No other unit' : u,
                                selected: _second);
                            if (u != null) _change(() => _second = u);
                          },
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: _second.isEmpty
                            ? const SizedBox.shrink()
                            : AmountField(
                                key: const Key('item-second-size'),
                                controller: _secondSize,
                                label: '$_unit in 1 $_second',
                                prefix: null,
                              ),
                      ),
                    ]),
                  ],
                  if (_gst) ...[
                  const SizedBox(height: Space.sm),
                  _inclToggle(_saleIncl, (v) => _change(() => _saleIncl = v)),
                  const SizedBox(height: Space.lg),
                  Text('GST rate', style: context.tt.labelLarge),
                  const SizedBox(height: Space.sm),
                  Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
                    for (final r in gstRates)
                      ChoiceChip(
                        label: Text(rateLabel(r)),
                        selected: _tax == r,
                        onSelected: (_) => _change(() => _tax = r),
                      ),
                  ]),
                  ],
                ]),
                if (_gst)
                _panel(context, isService ? 'SAC code' : 'HSN code', Icons.qr_code_2_rounded, [
                  TextFormField(
                    controller: _hsn,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: isService ? 'SAC code' : 'HSN code',
                      helperText: 'Needed on GST invoices and GSTR-1. Type a code or pick a suggestion.',
                      helperMaxLines: 2,
                    ),
                  ),
                  if (suggestions.isNotEmpty) ...[
                    const SizedBox(height: Space.md),
                    Text('Suggestions', style: context.tt.labelMedium?.copyWith(color: context.cs.onSurfaceVariant)),
                    const SizedBox(height: Space.xs),
                    for (final h in suggestions)
                      ListRow(
                        dense: true,
                        leading: IconBadge(Icons.auto_awesome_rounded, color: AppColors.violet, size: 30),
                        title: '${h.$1}, ${h.$2}',
                        subtitle: _hsnHint(h.$3),
                        trailing: Text('Use ${rateLabel(h.$3)}',
                            style: context.tt.labelLarge?.copyWith(color: context.cs.primary)),
                        onTap: () => _useHsn(h),
                      ),
                    Text('Check the rate with your accountant; rates depend on the exact product.',
                        style: context.tt.bodySmall),
                  ],
                ]),
              ],
              right: [
                _panel(context, isService ? 'Cost' : 'Stock', isService ? Icons.payments_rounded : Icons.inventory_rounded, [
                  AmountField(controller: _purchase, label: 'Purchase price'),
                  if (_gst) const SizedBox(height: Space.sm),
                  if (_gst) _inclToggle(_purchaseIncl, (v) => _change(() => _purchaseIncl = v)),
                  if (!isService) ...[
                    const SizedBox(height: Space.md),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: AmountField(
                          controller: _opening,
                          label: 'Opening stock ($_unit)',
                          prefix: null,
                          helper: _isEdit ? 'Use Adjust stock for later changes' : null,
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: DateField(
                          key: const Key('item-opening-date'),
                          label: 'As of',
                          value: _openingDate,
                          onChanged: (d) => _change(() => _openingDate = dateOnly(d ?? _openingDate)),
                        ),
                      ),
                    ]),
                    const SizedBox(height: Space.md),
                    AmountField(controller: _low, label: 'Alert when stock is at', prefix: null),
                  ],
                ]),
                Panel(
                  padding: EdgeInsets.zero,
                  child: Column(children: [
                    InkWell(
                      onTap: () => setState(() => _more = !_more),
                      child: Padding(
                        padding: const EdgeInsets.all(Space.lg),
                        child: Row(children: [
                          IconBadge(Icons.tune_rounded, color: context.cs.onSurfaceVariant, size: 32),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('More details', style: context.tt.titleSmall),
                              Text('MRP, item code, category, description', style: context.tt.bodySmall),
                            ]),
                          ),
                          AnimatedRotation(
                            turns: _more ? 0.5 : 0,
                            duration: Motion.fast,
                            child: const Icon(Icons.expand_more_rounded),
                          ),
                        ]),
                      ),
                    ),
                    AnimatedSize(
                      duration: Motion.medium,
                      curve: Motion.curve,
                      alignment: Alignment.topCenter,
                      child: !_more
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
                              child: Column(children: [
                                Row(children: [
                                  Expanded(child: AmountField(controller: _mrp, label: 'MRP')),
                                  const SizedBox(width: Space.md),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _code,
                                      decoration: const InputDecoration(labelText: 'Item code or barcode'),
                                    ),
                                  ),
                                ]),
                                const SizedBox(height: Space.md),
                                TextFormField(
                                  controller: _category,
                                  textCapitalization: TextCapitalization.words,
                                  decoration: const InputDecoration(labelText: 'Category'),
                                ),
                                if (categories.isNotEmpty) ...[
                                  const SizedBox(height: Space.sm),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
                                      for (final c in categories.take(10))
                                        ChoiceChip(
                                          label: Text(c),
                                          selected: _category.text == c,
                                          onSelected: (_) => _change(() => _category.text = c),
                                        ),
                                    ]),
                                  ),
                                ],
                                const SizedBox(height: Space.md),
                                TextFormField(
                                  controller: _desc,
                                  minLines: 1,
                                  maxLines: 3,
                                  decoration: const InputDecoration(
                                    labelText: 'Description',
                                    helperText: 'Shows under the item on invoices and bills. You can change it on each line.',
                                    helperMaxLines: 2,
                                  ),
                                ),
                              ]),
                            ),
                    ),
                  ]),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ phone

  Widget _inclButton(bool value, ValueChanged<bool> onChanged, Key key) => TextButton(
        key: key,
        onPressed: () async {
          final v = await showChoiceSheet<bool>(context,
              title: 'This price is',
              selected: value,
              options: const [
                ChoiceOption(false, 'Without GST', subtitle: 'GST is added on top'),
                ChoiceOption(true, 'With GST', subtitle: 'The price already includes GST'),
              ]);
          if (v != null) _change(() => onChanged(v));
        },
        child: Text(value ? 'With GST' : 'Without GST'),
      );

  Widget _phone(BuildContext context, List<String> categories, ({double amount, double? percent}) m,
      bool hasPurchase, List<(String, String, double)> suggestions) {
    final isService = _type == 'service';
    const money = TextInputType.numberWithOptions(decimal: true);
    return PhoneFormScaffold(
      title: _isEdit ? 'Edit item' : 'New item',
      confirmClose: () => _dirty,
      bottomBar: PhoneActionBar(
        amount: hasPurchase ? inr(m.amount) : '—',
        caption: hasPurchase && m.percent != null
            ? 'Margin ${m.percent!.toStringAsFixed(1)}% per ${_unit.toLowerCase()}'
            : 'Margin per ${_unit.toLowerCase()}',
        captionColor: hasPurchase && m.amount < 0 ? AppColors.negative : null,
        busy: _saving,
        primary: BarButton('Save', _saving ? null : _phoneSave, key: const Key('item-save')),
        more: _canAddAnother
            ? [SheetAction(Icons.add_rounded, 'Save and add another', () => _phoneSave(another: true))]
            : null,
      ),
      children: [
        FormSection(title: 'Item', children: [
          PhoneTextField(
            label: 'Item name *',
            controller: _name,
            focusNode: _nameFocus,
            fieldKey: const Key('item-name'),
            hint: isService ? 'For example, Installation charges' : 'For example, Basmati rice 5 kg',
            autofocus: !_isEdit && (widget.initialName ?? '').isEmpty,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            error: _nameError,
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          FieldTile(
            key: const Key('item-type'),
            label: 'Type',
            value: isService ? 'Service' : 'Product',
            caption: isService ? 'No stock is kept' : 'Stock goes up with purchases and down with sales',
            onTap: () async {
              final v = await showChoiceSheet<String>(context,
                  title: 'Type',
                  selected: _type,
                  options: const [
                    ChoiceOption('product', 'Product', subtitle: 'Goods you keep in stock', icon: Icons.inventory_2_outlined),
                    ChoiceOption('service', 'Service', subtitle: 'Work you charge for', icon: Icons.handyman_outlined),
                  ]);
              if (v != null) await _setType(v);
            },
          ),
        ]),
        FormSection(title: _gst ? 'Price and tax' : 'Price', children: [
          PhoneTextField(
            label: 'Sale price',
            controller: _sale,
            fieldKey: const Key('item-sale-price'),
            prefixText: '₹ ',
            hint: '0',
            keyboardType: money,
            inputFormatters: amountFormatters,
            suffix: !_gst ? null : _inclButton(_saleIncl, (v) => _saleIncl = v, const Key('sale-incl')),
          ),
          PhoneTextField(
            label: 'Purchase price',
            controller: _purchase,
            fieldKey: const Key('item-purchase-price'),
            prefixText: '₹ ',
            hint: '0',
            keyboardType: money,
            inputFormatters: amountFormatters,
            suffix: !_gst ? null : _inclButton(_purchaseIncl, (v) => _purchaseIncl = v, const Key('purchase-incl')),
          ),
          if (_gst) FieldTile(
            key: const Key('item-gst'),
            label: 'GST rate',
            value: rateLabel(_tax),
            caption: _rateFrom != null && _rateFrom == _hsn.text.trim() ? 'Usual rate for $_rateFrom. Check with your accountant.' : null,
            onTap: () async {
              final v = await showChoiceSheet<double>(context,
                  title: 'GST rate', selected: _tax, options: [for (final r in gstRates) ChoiceOption(r, rateLabel(r))]);
              if (v != null) _change(() => _tax = v);
            },
          ),
          FieldTile(
            key: const Key('item-unit'),
            label: 'Unit',
            value: _unit,
            onTap: () async {
              final u = await showChoiceSheet<String>(context,
                  title: 'Unit', selected: _unit, options: [for (final u in units) ChoiceOption(u, u)]);
              if (u != null) _change(() => _unit = u);
            },
          ),
          if (!isService) FieldTile(
            key: const Key('item-second-unit'),
            label: 'Also sold or bought in',
            value: _second.isEmpty ? 'No other unit' : _second,
            onTap: () async {
              final u = await showChoiceSheet<String>(context, title: 'Second unit', selected: _second, options: [
                const ChoiceOption('', 'No other unit'),
                for (final u in units) if (u != _unit) ChoiceOption(u, u),
              ]);
              if (u != null) _change(() => _second = u);
            },
          ),
          if (!isService && _second.isNotEmpty) PhoneTextField(
            label: '$_unit in 1 $_second',
            controller: _secondSize,
            fieldKey: const Key('item-second-size'),
            hint: 'For example, 12',
            keyboardType: money,
            inputFormatters: amountFormatters,
          ),
          if (_gst) PhoneTextField(
            label: isService ? 'SAC code' : 'HSN code',
            controller: _hsn,
            fieldKey: const Key('item-hsn'),
            hint: 'Needed on GST invoices',
            keyboardType: TextInputType.number,
          ),
          if (_gst) for (final h in suggestions)
            ListTile(
              minTileHeight: kTapTarget + 8,
              contentPadding: const EdgeInsets.symmetric(horizontal: kPhonePad),
              leading: Icon(Icons.auto_awesome_rounded, color: AppColors.violet, size: 20),
              title: Text('${h.$1}, ${h.$2}', maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(_hsnHint(h.$3)),
              trailing: Text('Use ${rateLabel(h.$3)}',
                  style: context.tt.labelLarge?.copyWith(color: context.cs.primary)),
              onTap: () => _useHsn(h),
            ),
        ]),
        if (!isService)
          FormSection(title: 'Stock', children: [
            PhoneTextField(
              label: 'Opening stock',
              controller: _opening,
              fieldKey: const Key('item-opening'),
              hint: _isEdit ? 'Use Adjust stock for later changes' : '0',
              keyboardType: money,
              inputFormatters: amountFormatters,
              suffix: Padding(
                padding: const EdgeInsets.only(right: kPhonePad),
                child: Text(_unit, style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
              ),
            ),
            FieldTile(
              key: const Key('item-opening-date'),
              label: 'Opening stock as of',
              value: dateFmt(_openingDate),
              onTap: () async {
                final d = await showDatePicker(
                    context: context, initialDate: _openingDate, firstDate: DateTime(2015), lastDate: DateTime(2100));
                if (d != null) _change(() => _openingDate = dateOnly(d));
              },
            ),
            PhoneTextField(
              label: 'Low stock alert',
              controller: _low,
              fieldKey: const Key('item-low'),
              hint: 'Warn me when stock falls to this',
              keyboardType: money,
              inputFormatters: amountFormatters,
            ),
          ]),
        FormSection(title: 'More details', children: [
          PhoneTextField(
            label: 'MRP',
            controller: _mrp,
            prefixText: '₹ ',
            hint: 'Optional',
            keyboardType: money,
            inputFormatters: amountFormatters,
          ),
          PhoneTextField(label: 'Item code or barcode', controller: _code, hint: 'Optional'),
          PhoneTextField(
            label: 'Category',
            controller: _category,
            fieldKey: const Key('item-category'),
            hint: 'Optional',
            textCapitalization: TextCapitalization.words,
          ),
          if (categories.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.md),
              child: Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
                for (final c in categories.take(10))
                  ChoiceChip(
                    label: Text(c),
                    visualDensity: VisualDensity.compact,
                    selected: _category.text == c,
                    onSelected: (_) => _change(() => _category.text = c),
                  ),
              ]),
            ),
          PhoneTextField(
            label: 'Description',
            controller: _desc,
            hint: 'Shows under the item on invoices and bills',
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
          ),
        ]),
      ],
    );
  }

  Widget _panel(BuildContext context, String title, IconData icon, List<Widget> children) => Panel(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, size: 18, color: context.cs.onSurfaceVariant),
            const SizedBox(width: Space.sm),
            Text(title, style: context.tt.titleSmall),
          ]),
          const SizedBox(height: Space.md),
          ...children,
        ]),
      );
}
