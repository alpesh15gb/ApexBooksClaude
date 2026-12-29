import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/db.dart';
import '../../data/providers.dart';
import '../../data/txn_type.dart';
import '../../ui/ui.dart' show amountFormatters;
import 'doc_draft.dart';

/// How many of [item]'s own unit are in one [unit], or null when that isn't
/// known yet.
double? unitSize(Item item, String unit) {
  final u = unit.trim().toUpperCase();
  if (u.isEmpty || u == item.unit.trim().toUpperCase()) return 1;
  if (u == item.secondUnit.trim().toUpperCase() && item.secondUnitSize > 0) return item.secondUnitSize;
  return null;
}

/// Units to offer on a line: the item's own two first.
List<String> unitChoices(Item? item, String current) => {
      if (item != null && item.unit.isNotEmpty) item.unit,
      if (item != null && item.secondUnitSize > 0) item.secondUnit,
      if (current.isNotEmpty) current,
      ...units,
    }.toList();

/// Changes the unit of [l]. For an item kept in another unit it asks how many
/// are in one, so stock and cost come out right, and converts the item's
/// price. Returns false when the question was closed: nothing changed.
Future<bool> changeLineUnit(BuildContext context, LineDraft l, String unit) async {
  if (unit == l.unit) return true;
  final id = l.itemId;
  if (id == null) {
    l.setUnit(unit, 1);
    return true;
  }
  final scope = ProviderScope.containerOf(context, listen: false);
  final item = scope.read(snapshotProvider).value?.itemById[id] ?? await scope.read(itemRepoProvider).byId(id);
  if (item == null || item.itemType == 'service') {
    l.setUnit(unit, 1);
    return true;
  }
  final known = unitSize(item, unit);
  if (known != null) {
    l.setUnit(unit, known);
    return true;
  }
  if (!context.mounted) return false;
  final answer = await askUnitSize(context, item, unit);
  if (answer == null) return false;
  if (answer.remember) {
    await scope.read(itemRepoProvider).save(ItemsCompanion(
          id: Value(item.id),
          secondUnit: Value(unit),
          secondUnitSize: Value(answer.size),
        ));
  }
  l.setUnit(unit, answer.size);
  return true;
}

/// Asks how [unit] compares with the item's own unit.
Future<({double size, bool remember})?> askUnitSize(BuildContext context, Item item, String unit) =>
    showDialog<({double size, bool remember})>(
      context: context,
      builder: (_) => _UnitSizeDialog(item: item, unit: unit),
    );

/// Units usually counted out of a bigger one.
const _small = {'PCS', 'NOS', 'GMS', 'MLT', 'CMS', 'UNT', 'HRS'};

class _UnitSizeDialog extends StatefulWidget {
  const _UnitSizeDialog({required this.item, required this.unit});
  final Item item;
  final String unit;

  @override
  State<_UnitSizeDialog> createState() => _UnitSizeDialogState();
}

class _UnitSizeDialogState extends State<_UnitSizeDialog> {
  final _count = TextEditingController();
  late bool _remember = widget.item.secondUnit.isEmpty || widget.item.secondUnitSize <= 0;

  /// Asked as "1 KGS = ? GMS" when the item is kept in the bigger unit.
  late bool _itemIsBigger = _small.contains(widget.unit) && !_small.contains(widget.item.unit);

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  void _ok() {
    final n = parseAmount(_count.text);
    if (n <= 0) return;
    Navigator.pop(context, (size: _itemIsBigger ? 1 / n : n, remember: _remember));
  }

  @override
  Widget build(BuildContext context) {
    final own = widget.item.unit;
    final (one, many) = _itemIsBigger ? (own, widget.unit) : (widget.unit, own);
    final ok = parseAmount(_count.text) > 0;
    return AlertDialog(
      title: Text('How many $many in 1 $one?'),
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${widget.item.name} is kept in $own, so its stock needs this.'),
          const SizedBox(height: 16),
          TextField(
            key: const Key('unit-size'),
            controller: _count,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountFormatters,
            decoration: InputDecoration(labelText: '1 $one is', suffixText: many),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _ok(),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _itemIsBigger = !_itemIsBigger),
              child: Text('Enter how many $one are in 1 $many instead'),
            ),
          ),
          CheckboxListTile(
            key: const Key('unit-remember'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _remember,
            onChanged: (v) => setState(() => _remember = v ?? false),
            title: const Text('Remember for this item'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('unit-ok'), onPressed: ok ? _ok : null, child: const Text('Use this')),
      ],
    );
  }
}
