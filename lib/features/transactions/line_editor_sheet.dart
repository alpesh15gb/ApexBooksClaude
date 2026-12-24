import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/gst.dart';
import '../../widgets/common.dart';
import 'doc_draft.dart';

/// Result: the edited line, or null to delete when [deleted] is true.
class LineEditResult {
  LineEditResult(this.line, {this.deleted = false});
  final LineDraft? line;
  final bool deleted;
}

Future<LineEditResult?> showLineEditor(BuildContext context, LineDraft line,
        {required bool interState, bool gst = true}) =>
    showModalBottomSheet<LineEditResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _LineEditor(line: line.copy(), interState: interState, gst: gst),
    );

class _LineEditor extends StatefulWidget {
  const _LineEditor({required this.line, required this.interState, required this.gst});

  /// Off for a business that isn't registered for GST.
  final bool gst;
  final LineDraft line;
  final bool interState;

  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> {
  late final _name = TextEditingController(text: widget.line.name);
  late final _qty = TextEditingController(text: qtyInput(widget.line.qty));
  late final _rate = TextEditingController(text: numInput(widget.line.rate));
  late final _disc = TextEditingController(text: numInput(widget.line.discountPercent));
  late final _discAmt = TextEditingController();
  late final _hsn = TextEditingController(text: widget.line.hsn);
  late final _unit = TextEditingController(text: widget.line.unit);
  late final _desc = TextEditingController(text: widget.line.description);

  // The rate and percentage as last shown. They are rounded for the field,
  // so the line keeps its full figure until one is typed over.
  late String _rateShown, _discShown;

  LineDraft get l => widget.line;

  @override
  void initState() {
    super.initState();
    _rateShown = _rate.text;
    _discShown = _disc.text;
    _syncDiscAmt();
  }

  @override
  void dispose() {
    for (final c in [_name, _qty, _rate, _disc, _discAmt, _hsn, _unit, _desc]) {
      c.dispose();
    }
    super.dispose();
  }

  void _syncDiscAmt() {
    final amt = l.calc(widget.interState).discount;
    _discAmt.text = numInput(amt);
  }

  void _read() {
    l.name = _name.text.trim();
    l.qty = parseAmount(_qty.text);
    if (_rate.text != _rateShown) l.rate = parseAmount(_rate.text);
    if (_disc.text != _discShown) l.discountPercent = parseAmount(_disc.text).clamp(0, 100).toDouble();
    _rateShown = _rate.text;
    _discShown = _disc.text;
    l.hsn = _hsn.text.trim();
    l.unit = _unit.text.trim();
    l.description = _desc.text.trim();
  }

  @override
  Widget build(BuildContext context) {
    final c = l.calc(widget.interState);
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.line.name.isEmpty ? 'New line' : 'Edit item', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Item name'),
                onChanged: (_) => _read(),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: AmountField(
                      controller: _qty,
                      label: 'Quantity',
                      prefix: null,
                      onChanged: (_) => setState(() {
                        _read();
                        _syncDiscAmt();
                      }),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: _unit,
                      decoration: const InputDecoration(labelText: 'Unit'),
                      onChanged: (_) => _read(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              AmountField(
                controller: _rate,
                label: 'Rate per unit',
                onChanged: (_) => setState(() {
                  _read();
                  _syncDiscAmt();
                }),
              ),
              if (widget.gst) ...[
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Without GST')),
                  ButtonSegment(value: true, label: Text('With GST')),
                ],
                selected: {l.priceIncludesTax},
                onSelectionChanged: (s) => setState(() {
                  l.priceIncludesTax = s.first;
                  _syncDiscAmt();
                }),
              ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: AmountField(
                      controller: _disc,
                      label: 'Discount %',
                      prefix: null,
                      onChanged: (_) => setState(() {
                        _read();
                        _syncDiscAmt();
                      }),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AmountField(
                      controller: _discAmt,
                      label: 'Discount amount',
                      onChanged: (v) => setState(() {
                        _read();
                        final gross = l.qty * l.rate;
                        final amt = parseAmount(v);
                        l.discountPercent = gross <= 0 ? 0 : (amt / gross * 100).clamp(0, 100).toDouble();
                        _disc.text = l.discountPercent == 0 ? '' : l.discountPercent.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');
                        _discShown = _disc.text;
                      }),
                    ),
                  ),
                ],
              ),
              if (widget.gst) ...[
              const SizedBox(height: 12),
              Text('GST rate', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 2,
                children: [
                  for (final r in gstRates)
                    ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(rateLabel(r)),
                      selected: l.taxRate == r,
                      onSelected: (_) => setState(() => l.taxRate = r),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _hsn,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'HSN / SAC'),
                      onChanged: (_) => _read(),
                    ),
                  ),
                ],
              ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _desc,
                decoration: const InputDecoration(labelText: 'Description (optional)'),
                onChanged: (_) => _read(),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    if (widget.gst) KeyValueRow('Taxable value', inr(c.taxable)),
                    if (!widget.gst)
                      const SizedBox.shrink()
                    else if (widget.interState)
                      KeyValueRow('IGST ${rateLabel(l.taxRate)}', inr(c.igst))
                    else ...[
                      KeyValueRow('CGST ${rateLabel(l.taxRate / 2)}', inr(c.cgst)),
                      KeyValueRow('SGST ${rateLabel(l.taxRate / 2)}', inr(c.sgst)),
                    ],
                    KeyValueRow('Line total', inr(c.total), bold: true),
                  ],
                ),
              ),
            ],
          ),
        ),
        ),
        // Buttons stay in view above the keyboard while the fields scroll.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: Icon(widget.line.name.isEmpty ? Icons.close_rounded : Icons.delete_outline),
                      label: Text(widget.line.name.isEmpty ? 'Cancel' : 'Remove'),
                      onPressed: () => widget.line.name.isEmpty
                          ? Navigator.pop(context)
                          : Navigator.pop(context, LineEditResult(null, deleted: true)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        _read();
                        if (l.name.isEmpty || l.qty <= 0) {
                          showSnack(context, 'Enter a name and a quantity above zero');
                          return;
                        }
                        Navigator.pop(context, LineEditResult(l));
                      },
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
        ),
        ]),
      ),
    );
  }
}
