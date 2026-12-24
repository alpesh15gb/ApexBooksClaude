import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/import/item_csv.dart';
import '../../data/providers.dart';
import '../../pdf/pdf_actions.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';

/// Adds many items at once from a CSV file: choose it, check which column is
/// which and what will happen to each row, then import.
class ItemImportScreen extends ConsumerStatefulWidget {
  const ItemImportScreen({super.key, this.initialBytes});

  /// A file already chosen, read at once.
  final Uint8List? initialBytes;

  @override
  ConsumerState<ItemImportScreen> createState() => _ItemImportScreenState();
}

class _ItemImportScreenState extends ConsumerState<ItemImportScreen> {
  List<({int line, List<String> cells})>? _rows;
  Map<ItemColumn, int> _columns = {};
  String? _error;
  bool _update = false;
  bool _showColumns = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final bytes = widget.initialBytes;
    if (bytes != null) _read(bytes);
  }

  Future<void> _choose() async {
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: 'Choose a CSV file',
        type: FileType.custom,
        allowedExtensions: ['csv', 'txt'],
      );
      if (files.isEmpty) return;
      final bytes = await files.first.readAsBytes();
      if (mounted) setState(() => _read(bytes));
    } catch (e) {
      debugPrint('Item import read failed: $e');
      if (mounted) setState(() => _error = "Couldn't read that file. Choose a .csv file and try again.");
    }
  }

  void _read(Uint8List bytes) {
    try {
      final rows = parseCsv(decodeCsv(bytes));
      if (rows.length < 2) {
        throw const FormatException('That file has no items. It needs a row of headings and a row for each item.');
      }
      _rows = rows;
      _columns = matchColumns(rows.first.cells);
      _showColumns = !_columns.containsKey(ItemColumn.name);
      _error = null;
    } on FormatException catch (e) {
      _rows = null;
      _error = e.message;
    }
  }

  Future<void> _import(List<ItemCsvRow> rows) async {
    if (_saving) return;
    setState(() => _saving = true);
    final added = rows.where((r) => r.isNew).length, updated = rows.length - added;
    try {
      await ref.read(itemRepoProvider).saveAll([for (final r in rows) r.item]);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, 'Could not import. No item was changed: $e');
      return;
    }
    if (!mounted) return;
    showSnack(context, [if (added > 0) '${_items(added)} added', if (updated > 0) '${_items(updated)} updated'].join(', '));
    Navigator.pop(context);
  }

  static String _items(int n) => n == 1 ? '1 item' : '$n items';

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final all = ref.watch(snapshotProvider).value?.allItems;
    if (rows == null || all == null) {
      return AppPage(title: 'Import items', subtitle: 'From Excel or another app', maxWidth: 820, children: _pick(context));
    }
    final checked = _columns.containsKey(ItemColumn.name)
        ? readItemRows(rows.skip(1).toList(), _columns, all)
        : const <ItemCsvRow>[];
    final bad = checked.where((r) => r.errors.isNotEmpty).toList();
    final good = checked.where((r) => r.errors.isEmpty).toList();
    final fresh = good.where((r) => r.isNew).toList();
    final known = good.where((r) => !r.isNew).toList();
    final save = _update ? good : fresh;
    // Without a rate an item is billed with no GST, which a registered shop
    // should know before importing.
    final noRate = (ref.watch(businessProvider).value?.isGstRegistered ?? false) ? fresh.where((r) => !r.item.taxRate.present).length : 0;
    // Rows to look at first.
    final shown = [...bad, ...fresh, ...known];
    return AppPage(
      title: 'Import items',
      subtitle: '${_items(rows.length - 1)} in the file',
      maxWidth: 820,
      bottomBar: StickyActionBar(
        child: GradientButton(
          key: const Key('import-items'),
          label: save.isEmpty ? 'Nothing to import' : 'Import ${_items(save.length)}',
          icon: Icons.download_done_rounded,
          expand: true,
          onPressed: save.isEmpty || _saving ? null : () => _import(save),
        ),
      ),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          sliver: SliverMainAxisGroup(slivers: [
          SliverList.list(children: [
            _columnsPanel(context, rows),
            const SizedBox(height: Space.lg),
            if (!_columns.containsKey(ItemColumn.name))
              Text('Choose the column that holds the item name to go on.', style: context.tt.bodyMedium)
            else ...[
              Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
                Badge2('${fresh.length} new', color: AppColors.positive),
                if (known.isNotEmpty) Badge2('${known.length} already in your items', color: AppColors.sky),
                if (bad.isNotEmpty) Badge2('${bad.length} with a mistake', color: AppColors.negative),
              ]),
              if (known.isNotEmpty) ...[
                const SizedBox(height: Space.lg),
                Text('Items you already have', style: context.tt.titleSmall),
                const SizedBox(height: Space.sm),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('Skip')),
                    ButtonSegment(value: true, label: Text('Update')),
                  ],
                  selected: {_update},
                  onSelectionChanged: (s) => setState(() => _update = s.first),
                ),
                const SizedBox(height: Space.xs),
                Text(
                    _update
                        ? 'Prices and details change to the file\'s. Empty cells, stock and past profit stay as they are.'
                        : 'They stay as they are.',
                    style: context.tt.bodySmall),
              ],
              if (noRate > 0) ...[
                const SizedBox(height: Space.lg),
                Text('${_items(noRate)} without a GST rate will be added at 0%. Add a "GST rate" column if you charge GST on them.',
                    style: context.tt.bodyMedium),
              ],
              if (bad.isNotEmpty) ...[
                const SizedBox(height: Space.lg),
                Text('Rows with a mistake are left out. Correct them in the file and import it again to add them.',
                    style: context.tt.bodyMedium),
              ],
              const SizedBox(height: Space.lg),
            ],
          ]),
          SliverList.builder(itemCount: shown.length, itemBuilder: (c, i) => _row(c, shown[i])),
          ]),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, ItemCsvRow r) {
    final wrong = r.errors.isNotEmpty;
    final i = r.item;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(
          wrong ? Icons.error_rounded : (r.isNew ? Icons.add_circle_outline_rounded : Icons.sync_rounded),
          size: 20,
          color: wrong ? AppColors.negative : (r.isNew ? AppColors.positive : AppColors.sky),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.name.isEmpty ? 'Row ${r.line}' : r.name,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
            Text(
              wrong
                  ? 'Row ${r.line}: ${r.errors.join('. ')}'
                  : [
                      if (i.salePrice.present) 'Sale ${inr(i.salePrice.value)}',
                      if (i.purchasePrice.present) 'Purchase ${inr(i.purchasePrice.value)}',
                      if (i.taxRate.present) 'GST ${qtyFmt(i.taxRate.value)}%',
                      if (i.openingStock.present) 'Stock ${qtyFmt(i.openingStock.value)}',
                      if (!r.isNew) _update ? 'Will be updated' : 'Skipped',
                    ].join(' · '),
              style: context.tt.bodySmall?.copyWith(color: wrong ? AppColors.negative : null),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _columnsPanel(BuildContext context, List<({int line, List<String> cells})> rows) {
    final headings = rows.first.cells;
    final sample = rows[1].cells;
    String heading(int i) => headings[i].isEmpty ? 'Column ${i + 1}' : headings[i];
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(children: [
        Material(type: MaterialType.transparency, child: ListTile(
          key: const Key('import-columns'),
          title: const Text('Columns'),
          subtitle: Text('${_columns.length} of ${ItemColumn.values.length} found in your file'),
          trailing: Icon(_showColumns ? Icons.expand_less_rounded : Icons.expand_more_rounded),
          onTap: () => setState(() => _showColumns = !_showColumns),
        )),
        if (_showColumns)
          for (final c in ItemColumn.values)
            FieldTile(
              key: Key('column-${c.name}'),
              label: c == ItemColumn.name ? '${c.label} *' : c.label,
              value: _columns[c] == null ? null : heading(_columns[c]!),
              placeholder: 'Not in the file',
              onTap: () async {
                final v = await showChoiceSheet<int>(context, title: c.label, selected: _columns[c] ?? -1, options: [
                  const ChoiceOption(-1, 'Not in the file'),
                  for (var i = 0; i < headings.length; i++)
                    ChoiceOption(i, heading(i),
                        subtitle: i < sample.length && sample[i].isNotEmpty ? 'For example, ${sample[i]}' : null),
                ]);
                if (v == null) return;
                setState(() {
                  _columns.removeWhere((k, at) => k == c || at == v);
                  if (v >= 0) _columns[c] = v;
                });
              },
            ),
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.all(Space.xs),
            child: TextButton(onPressed: _saving ? null : _choose, child: const Text('Choose another file')),
          ),
        ),
      ]),
    );
  }

  List<Widget> _pick(BuildContext context) => [
        const SizedBox(height: Space.sm),
        Panel(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Choose a CSV file', style: context.tt.titleLarge),
            const SizedBox(height: Space.xs),
            Text(
                'One row for each item, with headings in the first row. You see every item and any mistake '
                'before anything is saved.',
                style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
            if (_error != null) ...[
              const SizedBox(height: Space.md),
              Text(_error!, style: context.tt.bodyMedium?.copyWith(color: AppColors.negative)),
            ],
            const SizedBox(height: Space.xl),
            GradientButton(
                label: 'Choose file', icon: Icons.folder_open_rounded, expand: true, onPressed: _choose),
          ]),
        ),
        const SizedBox(height: Space.lg),
        Panel(
          elevated: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Starting from scratch?', style: context.tt.titleMedium),
            const SizedBox(height: Space.xs),
            Text(
                'Fill in the template in Excel or Google Sheets and save it as CSV. It has two example rows to '
                'write over.',
                style: context.tt.bodyMedium),
            const SizedBox(height: Space.sm),
            TextButton.icon(
              key: const Key('item-template'),
              // The mark at the start tells Excel the text is UTF-8.
              onPressed: () async {
                try {
                  await shareTextFile('apexbooks_items.csv', '\uFEFF${toCsv(itemCsvTemplate)}');
                } catch (_) {
                  if (context.mounted) showSnack(context, 'Could not save the template');
                }
              },
              icon: const Icon(Icons.download_rounded),
              label: Text('$shareVerb template'),
            ),
          ]),
        ),
      ];
}
