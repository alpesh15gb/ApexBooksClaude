import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format.dart';
import '../../../core/gst.dart';
import '../../../data/db.dart';
import '../../../data/providers.dart';
import '../../../data/txn_type.dart';
import '../../../ui/ui.dart';
import '../doc_draft.dart';
import '../last_rates.dart';
import '../line_editor_sheet.dart';
import '../pickers.dart';
import '../unit_choice.dart';
import 'doc_frame.dart';

/// Optional columns of the grid, switched on with the + button.
/// Money in a grid cell: two decimals, no currency sign or grouping, so it
/// can be edited in place.
String money2(double v) => round2(v).toStringAsFixed(2);

enum GridColumn {
  hsn('HSN / SAC'),
  unit('Unit'),
  discount('Discount'),
  tax('Tax');

  const GridColumn(this.label);
  final String label;
}

/// Columns shown for each kind of document. Also kept on the device, so a
/// column switched on stays on.
final Map<String, Set<GridColumn>> _columnMemory = {};

String _columnsPref(TxnType type) => 'grid.columns.${type.name}';

/// Lets the form around a [LinesEditor] put the cursor in its first row.
class LinesFocus {
  VoidCallback? _first;
  void first() => _first?.call();
}

Set<GridColumn> defaultColumns(TxnType type) => switch (type) {
      TxnType.expense || TxnType.otherIncome => {GridColumn.tax},
      TxnType.deliveryChallan => {GridColumn.unit, GridColumn.discount, GridColumn.tax},
      _ => {GridColumn.unit, GridColumn.discount, GridColumn.tax},
    };

/// The line items of a document: a spreadsheet-style grid on wide screens,
/// compact cards on phones. Edits change [lines] in place and call
/// [onChanged] so the totals follow.
class LinesEditor extends ConsumerStatefulWidget {
  const LinesEditor({
    super.key,
    required this.type,
    required this.lines,
    required this.interState,
    required this.priceIncludesTax,
    required this.onPriceMode,
    required this.onChanged,
    this.items = const [],
    this.stock = const {},
    this.nameSuggestions = const [],
    this.useItems = true,
    this.onNewItem,
    this.pastRates,
    this.gst = true,
    this.focus,
    this.onFinished,
  });

  final LinesFocus? focus;

  /// Enter was pressed on an empty row: the last item is in.
  final VoidCallback? onFinished;

  final TxnType type;
  final List<LineDraft> lines;
  final bool interState;

  /// Whether prices in the grid include tax (document-wide choice).
  final bool priceIncludesTax;
  final ValueChanged<bool> onPriceMode;
  final VoidCallback onChanged;

  /// Items to suggest in the Item column, best first.
  final List<Item> items;
  final Map<int, double> stock;

  /// Free-text names to suggest when [useItems] is false (expenses).
  final List<String> nameSuggestions;
  final bool useItems;

  /// Opens the full item form with the typed name; returns the new item.
  final Future<Item?> Function(String name)? onNewItem;

  /// Earlier prices of an item for the chosen party; null without one.
  final Future<List<PastRate>> Function(int itemId)? pastRates;

  /// Off for a business that isn't registered for GST: no tax or HSN
  /// columns, and prices are simply prices.
  final bool gst;

  @override
  ConsumerState<LinesEditor> createState() => _LinesEditorState();
}

class _RowCtl {
  _RowCtl(LineDraft l)
      : name = TextEditingController(text: l.name),
        hsn = TextEditingController(text: l.hsn),
        desc = TextEditingController(text: l.description),
        qty = TextEditingController(text: qtyInput(l.qty)),
        price = TextEditingController(text: l.rate == 0 && l.isBlank ? '' : numInput(l.rate)),
        discPct = TextEditingController(text: l.discountPercent == 0 ? '' : numInput(round2(l.discountPercent))),
        discAmt = TextEditingController(),
        amount = TextEditingController();

  final TextEditingController name, hsn, desc, qty, price, discPct, discAmt, amount;
  final nameFocus = FocusNode();
  final qtyFocus = FocusNode();
  final priceFocus = FocusNode();

  /// An arrow key was used, so Enter on an empty name means the suggestion.
  bool arrowed = false;

  void dispose() {
    for (final c in [name, hsn, desc, qty, price, discPct, discAmt, amount]) {
      c.dispose();
    }
    nameFocus.dispose();
    qtyFocus.dispose();
    priceFocus.dispose();
  }
}

/// Suggestion in the Item column.
sealed class _Opt {}

class _ItemOpt extends _Opt {
  _ItemOpt(this.item);
  final Item item;
}

class _NameOpt extends _Opt {
  _NameOpt(this.name);
  final String name;
}

class _NewItemOpt extends _Opt {
  _NewItemOpt(this.name);
  final String name;
}

class _LinesEditorState extends ConsumerState<LinesEditor> {
  final Map<LineDraft, _RowCtl> _ctl = Map.identity();
  late final Set<GridColumn> _cols = {...(_columnMemory[widget.type.name] ?? defaultColumns(widget.type))};

  final _scroll = ScrollController();

  List<LineDraft> get lines => widget.lines;

  @override
  void initState() {
    super.initState();
    widget.focus?._first = _focusFirst;
    if (!_columnMemory.containsKey(widget.type.name)) _loadColumns();
  }

  Future<void> _loadColumns() async {
    final saved = await ref.read(companyManagerProvider)?.devicePref(_columnsPref(widget.type));
    if (saved == null) return;
    final cols = {
      for (final n in saved.split(','))
        for (final c in GridColumn.values)
          if (c.name == n) c,
    };
    _columnMemory[widget.type.name] = cols;
    if (!mounted) return;
    setState(() => _cols
      ..clear()
      ..addAll(cols));
  }

  /// The cursor goes to the first row still to be filled in.
  void _focusFirst() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final blank = lines.where((l) => l.isBlank).firstOrNull;
        if (blank == null) return _addRow();
        _ctl[blank]?.nameFocus.requestFocus();
      });

  void _focusCell(FocusNode node, TextEditingController text) {
    node.requestFocus();
    text.selection = TextSelection(baseOffset: 0, extentOffset: text.text.length);
  }

  @override
  void dispose() {
    _scroll.dispose();
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  _RowCtl _row(LineDraft l) => _ctl.putIfAbsent(l, () {
        final c = _RowCtl(l);
        _fillDerived(l, c);
        return c;
      });

  void _prune() {
    final keep = Set<LineDraft>.identity()..addAll(lines);
    final gone = _ctl.keys.where((k) => !keep.contains(k)).toList();
    for (final k in gone) {
      _ctl.remove(k)!.dispose();
    }
  }

  /// Rewrites the computed cells of a row, except the one being typed in.
  void _fillDerived(LineDraft l, _RowCtl c, {TextEditingController? except}) {
    final calc = l.calc(widget.interState);
    void set(TextEditingController t, String v) {
      if (!identical(t, except) && t.text != v) t.text = v;
    }

    set(c.discAmt, calc.discount == 0 ? '' : money2(calc.discount));
    set(c.amount, l.isBlank && calc.total == 0 ? '' : money2(calc.total));
  }

  void _refreshAll(LineDraft l, _RowCtl c, {TextEditingController? except}) {
    void set(TextEditingController t, String v) {
      if (!identical(t, except) && t.text != v) t.text = v;
    }

    set(c.name, l.name);
    set(c.hsn, l.hsn);
    set(c.desc, l.description);
    set(c.qty, qtyInput(l.qty));
    set(c.price, l.rate == 0 && l.isBlank ? '' : numInput(l.rate));
    set(c.discPct, l.discountPercent == 0 ? '' : numInput(round2(l.discountPercent)));
    _fillDerived(l, c, except: except);
  }

  void _changed() {
    setState(() {});
    widget.onChanged();
  }

  @override
  void didUpdateWidget(LinesEditor old) {
    super.didUpdateWidget(old);
    _prune();
    if (old.interState != widget.interState || old.priceIncludesTax != widget.priceIncludesTax) {
      for (final l in lines) {
        final c = _ctl[l];
        if (c != null) _refreshAll(l, c);
      }
    }
  }

  LineDraft _blankLine({double qty = 0}) => LineDraft(
        name: '',
        qty: qty,
        priceIncludesTax: widget.priceIncludesTax,
        taxRate: widget.useItems ? typedLineTaxRate(gst: widget.gst) : 0,
      );

  void _addRow({bool focus = true}) {
    final l = _blankLine();
    lines.add(l);
    _changed();
    if (focus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ctl[l]?.nameFocus.requestFocus();
      });
    }
  }

  void _removeRow(int i) {
    final removed = lines.removeAt(i);
    if (lines.isEmpty) lines.add(_blankLine());
    _prune();
    _changed();
    if (removed.isBlank) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Removed ${removed.name}'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            if (!mounted) return;
            lines.insert(i.clamp(0, lines.length), removed);
            _changed();
          },
        ),
      ));
  }

  void _applyItem(LineDraft l, Item item) {
    l.applyItem(item,
        salePrice: widget.type.usesSalePrice, includesTax: widget.priceIncludesTax, taxed: widget.gst);
    final c = _row(l);
    _refreshAll(l, c);
    _changed();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusCell(c.qtyFocus, c.qty);
    });
  }

  void _move(int from, int to) {
    moveLine(lines, from, to);
    _changed();
  }

  void _toggleColumn(GridColumn col) {
    setState(() {
      if (!_cols.remove(col)) _cols.add(col);
      _columnMemory[widget.type.name] = {..._cols};
    });
    ref
        .read(companyManagerProvider)
        ?.setDevicePref(_columnsPref(widget.type), _cols.map((c) => c.name).join(','))
        .ignore();
  }

  Iterable<_Opt> _options(String query) {
    final q = query.trim().toLowerCase();
    if (!widget.useItems) {
      final names = widget.nameSuggestions.where((n) => q.isEmpty || n.toLowerCase().contains(q));
      return [for (final n in names.take(12)) _NameOpt(n)];
    }
    final hits = widget.items
        .where((i) =>
            q.isEmpty ||
            i.name.toLowerCase().contains(q) ||
            i.code.toLowerCase() == q ||
            (i.hsn.isNotEmpty && i.hsn.startsWith(q)))
        .take(30)
        .map<_Opt>(_ItemOpt.new)
        .toList();
    final exact = widget.items.any((i) => i.name.toLowerCase() == q);
    if (q.isNotEmpty && !exact && widget.onNewItem != null) hits.add(_NewItemOpt(query.trim()));
    return hits;
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    _prune();
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < docWideBreakpoint) return _cards(context);
      return _grid(context, c.maxWidth - 2); // less its border
    });
  }

  // ------------------------------------------------------------ the grid

  /// How roomy the columns are: 1 is full width, 0 the narrowest that still
  /// reads well. Set from the available width on every layout.
  double _room = 1;

  /// The tax amount of each line is left out when even the narrowest columns
  /// don't fit. It is worked out from the rate, and the totals still show it.
  bool _showTaxAmt = true;

  /// Likewise for the discount amount, on the narrowest windows.
  bool _showDiscAmt = true;

  double _w(double narrow, double full) => narrow + (full - narrow) * _room;
  double get _wNo => _w(40, 48);
  double get _wQty => _w(64, 84);
  double get _wUnit => _w(84, 96);
  double get _wPrice => 128;
  double get _wDiscPct => _w(56, 72);
  double get _wDiscAmt => _showDiscAmt ? _w(80, 104) : 0;
  double get _wTaxPct => _w(96, 104);
  double get _wTaxAmt => _showTaxAmt ? _w(80, 104) : 0;
  double get _wAmount => _w(104, 132);
  double get _wHsn => _w(84, 104);
  double get _wDel => _w(40, 44);
  double get _wItemMin => _w(154, 220);

  bool get _unit => _cols.contains(GridColumn.unit);
  bool get _disc => _cols.contains(GridColumn.discount);
  bool get _tax => widget.gst && _cols.contains(GridColumn.tax);
  bool get _hsn => widget.gst && _cols.contains(GridColumn.hsn);

  double get _fixedWidth =>
      _wNo +
      _wQty +
      _wPrice +
      _wAmount +
      _wDel +
      (_unit ? _wUnit : 0) +
      (_disc ? _wDiscPct + _wDiscAmt : 0) +
      (_tax ? _wTaxPct + _wTaxAmt : 0) +
      (_hsn ? _wHsn : 0);

  /// Fits the columns into [available]: full width if there is room, then
  /// narrower columns, then no tax amount per line. Returns the width the
  /// grid needs; more than [available] means it has to scroll.
  double _fitColumns(double available) {
    double need(double room) {
      _room = room;
      return _fixedWidth + _wItemMin;
    }

    _showTaxAmt = _showDiscAmt = true;
    final full = need(1);
    if (full <= available) return full;
    var narrow = need(0);
    if (narrow > available && _tax) {
      _showTaxAmt = false;
      narrow = need(0);
    }
    if (narrow > available && _disc) {
      _showDiscAmt = false;
      narrow = need(0);
    }
    if (narrow >= available) return narrow;
    final most = need(1);
    return need(((available - narrow) / (most - narrow)).clamp(0, 1).toDouble());
  }

  Widget _grid(BuildContext context, double available) {
    final minWidth = _fitColumns(available);
    final width = available < minWidth ? minWidth : available;
    final table = SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _headerRow(context),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: lines.length,
            onReorderItem: _move,
            proxyDecorator: (child, _, _) => Material(elevation: 6, color: context.panel, child: child),
            itemBuilder: (context, i) => _dataRow(context, i),
          ),
          _totalRow(context),
        ],
      ),
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.panel,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: context.line),
      ),
      child: available < minWidth
          ? Scrollbar(
              controller: _scroll,
              thumbVisibility: true,
              child: SingleChildScrollView(controller: _scroll, scrollDirection: Axis.horizontal, child: table),
            )
          : table,
    );
  }

  BoxDecoration _cellBorder(BuildContext context, {bool last = false}) => BoxDecoration(
        border: Border(right: last ? BorderSide.none : BorderSide(color: context.line)),
      );

  Widget _hCell(BuildContext context, double? width, String label,
      {Widget? sub, TextAlign align = TextAlign.left, bool last = false}) {
    final style = context.tt.labelSmall?.copyWith(
      fontWeight: FontWeight.w700,
      color: context.cs.onSurfaceVariant,
    );
    final child = Container(
      decoration: _cellBorder(context, last: last),
      padding: const EdgeInsets.symmetric(horizontal: Space.sm),
      alignment: align == TextAlign.right ? Alignment.centerRight : Alignment.centerLeft,
      child: sub == null
          ? Text(label, style: style, textAlign: align)
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [Text(label, style: style, textAlign: TextAlign.center), sub],
            ),
    );
    return width == null ? Expanded(child: child) : SizedBox(width: width, child: child);
  }

  Widget _splitHeader(BuildContext context, String label, double w1, double w2, String a, String b) {
    final style = context.tt.labelSmall?.copyWith(
      fontWeight: FontWeight.w700,
      color: context.cs.onSurfaceVariant,
    );
    final subStyle = context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant, fontSize: 10.5);
    return Container(
      width: w1 + w2,
      decoration: _cellBorder(context),
      child: Column(
        children: [
          Expanded(child: Center(child: Text(label, style: style))),
          Container(height: 1, color: context.line),
          Expanded(
            child: Row(children: [
              Container(
                width: w1,
                decoration: _cellBorder(context),
                alignment: Alignment.center,
                child: Text(a, style: subStyle),
              ),
              Expanded(child: Center(child: Text(b, style: subStyle))),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _headerRow(BuildContext context) {
    return Container(
      height: 56,
      decoration: BoxDecoration(
        color: context.cs.surfaceContainer,
        border: Border(bottom: BorderSide(color: context.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _hCell(context, _wNo, '#'),
          _hCell(context, null, widget.useItems ? 'Item' : 'Particulars'),
          if (_hsn) _hCell(context, _wHsn, 'HSN / SAC'),
          _hCell(context, _wQty, 'Qty', align: TextAlign.right),
          if (_unit) _hCell(context, _wUnit, 'Unit'),
          _hCell(
            context,
            _wPrice,
            'Price / unit',
            align: widget.gst ? TextAlign.left : TextAlign.right,
            sub: !widget.gst ? null : SizedBox(
              height: 22,
              child: SmallDropdown<bool>(
                key: const Key('price-mode'),
                value: widget.priceIncludesTax,
                items: const [false, true],
                labelOf: (v) => v ? 'With GST' : 'Without GST',
                onChanged: widget.onPriceMode,
              ),
            ),
          ),
          if (_disc && !_showDiscAmt) _hCell(context, _wDiscPct, 'Disc %'),
          if (_disc && _showDiscAmt) _splitHeader(context, 'Discount', _wDiscPct, _wDiscAmt, '%', 'Amount'),
          if (_tax && _showTaxAmt) _splitHeader(context, 'Tax', _wTaxPct, _wTaxAmt, '%', 'Amount'),
          if (_tax && !_showTaxAmt) _hCell(context, _wTaxPct, 'Tax'),
          _hCell(context, _wAmount, 'Amount', align: TextAlign.right),
          SizedBox(width: _wDel, child: Center(child: _columnButton(context))),
        ],
      ),
    );
  }

  Widget _columnButton(BuildContext context) => PopupMenuButton<GridColumn>(
        tooltip: 'Show or hide columns',
        icon: Icon(Icons.add_circle_outline_rounded, color: context.cs.primary),
        onSelected: _toggleColumn,
        itemBuilder: (_) => [
          for (final col in GridColumn.values)
            if (widget.gst || (col != GridColumn.tax && col != GridColumn.hsn))
            CheckedPopupMenuItem<GridColumn>(value: col, checked: _cols.contains(col), child: Text(col.label)),
        ],
      );

  Widget _numField(
    BuildContext context, {
    required String label,
    required TextEditingController controller,
    required ValueChanged<String> onChanged,
    FocusNode? focusNode,
    String? hint,
    Key? key,
    bool last = false,
    VoidCallback? onSubmit,
  }) =>
      _named(label, TextField(
        key: key,
        controller: controller,
        focusNode: focusNode,
        textAlign: TextAlign.right,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        style: context.tt.bodyMedium?.copyWith(fontFeatures: tabular),
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        onSubmitted: onSubmit == null ? null : (_) => onSubmit(),
        decoration: _cellInput(context, hint: hint),
        onChanged: onChanged,
      ));

  /// Names a cell for screen readers; the column title is only drawn.
  Widget _named(String label, Widget field) => Semantics(label: label, child: field);

  /// The row number, which is also the handle: drag it to move the row, or
  /// click it for a menu.
  Widget _rowHandle(BuildContext context, int i) {
    final muted = context.cs.onSurfaceVariant;
    final cell = Center(
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (lines.length > 1) Icon(Icons.drag_indicator_rounded, size: 14, color: muted.withValues(alpha: 0.6)),
        Text('${i + 1}', style: context.tt.bodySmall?.copyWith(color: muted)),
      ]),
    );
    if (lines.length < 2) return cell;
    return ReorderableDragStartListener(
      index: i,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: PopupMenuButton<int>(
          key: ValueKey('row-menu-$i'),
          tooltip: 'Move row ${i + 1}: drag, or click for options',
          padding: EdgeInsets.zero,
          onSelected: (to) => _move(i, to),
          itemBuilder: (_) => [
            if (i > 0) PopupMenuItem(value: i - 1, child: const Text('Move up')),
            if (i < lines.length - 1) PopupMenuItem(value: i + 1, child: const Text('Move down')),
            if (i > 1) const PopupMenuItem(value: 0, child: Text('Move to top')),
            if (i < lines.length - 2) PopupMenuItem(value: lines.length - 1, child: const Text('Move to bottom')),
          ],
          child: cell,
        ),
      ),
    );
  }

  InputDecoration _cellInput(BuildContext context, {String? hint, TextStyle? hintStyle, EdgeInsets? padding}) =>
      InputDecoration(
        isDense: true,
        filled: false,
        hintText: hint,
        hintStyle: hintStyle ?? context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant.withValues(alpha: 0.6)),
        contentPadding: padding ?? const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 14),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: context.cs.primary, width: 2)),
      );

  Widget _cell(BuildContext context, double? width, Widget child, {bool last = false}) {
    final box = Container(decoration: _cellBorder(context, last: last), alignment: Alignment.centerLeft, child: child);
    return width == null ? Expanded(child: box) : SizedBox(width: width, child: box);
  }

  Widget _dataRow(BuildContext context, int i) {
    final l = lines[i];
    final c = _row(l);
    final calc = l.calc(widget.interState);
    final zebra = i.isOdd ? context.cs.surfaceContainerLow : context.panel;
    final item = l.itemId == null ? null : widget.items.where((i) => i.id == l.itemId).firstOrNull;
    final units = ['', ...unitChoices(item, l.unit)];
    final rates = {...gstRates, l.taxRate}.toList()..sort();

    void edited(TextEditingController except) {
      _fillDerived(l, c, except: except);
      _changed();
    }

    // The row grows when the description under the item name runs long.
    return Container(
      key: ObjectKey(l),
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(color: zebra, border: Border(bottom: BorderSide(color: context.line))),
      child: IntrinsicHeight(child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cell(
            context,
            _wNo,
            _rowHandle(context, i),
          ),
          _cell(context, null, _itemCell(context, l, c, i)),
          if (_hsn)
            _cell(
              context,
              _wHsn,
              _named('HSN or SAC, row ${i + 1}', TextField(
                controller: c.hsn,
                style: context.tt.bodyMedium,
                decoration: _cellInput(context),
                onChanged: (v) {
                  l.hsn = v.trim();
                  widget.onChanged();
                },
              )),
            ),
          _cell(
            context,
            _wQty,
            _numField(
              context,
              label: 'Quantity, row ${i + 1}',
              key: ValueKey('qty-$i'),
              controller: c.qty,
              focusNode: c.qtyFocus,
              onSubmit: () => _focusCell(c.priceFocus, c.price),
              onChanged: (v) {
                l.qty = parseAmount(v);
                edited(c.qty);
              },
            ),
          ),
          if (_unit)
            _cell(
              context,
              _wUnit,
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                child: SmallDropdown<String>(
                  value: l.unit,
                  items: units,
                  labelOf: (u) => u.isEmpty ? 'NONE' : u,
                  onChanged: (u) async {
                    if (!await changeLineUnit(context, l, u) || !mounted) return;
                    if (_ctl[l] case final c?) _refreshAll(l, c);
                    _changed();
                  },
                ),
              ),
            ),
          _cell(
            context,
            _wPrice,
            _withButton(_numField(
              context,
              label: 'Price, row ${i + 1}',
              key: ValueKey('price-$i'),
              controller: c.price,
              focusNode: c.priceFocus,
              onSubmit: () => _nextRow(i),
              onChanged: (v) {
                if (l.qty <= 0 && v.isNotEmpty) {
                  l.qty = 1;
                  c.qty.text = '1';
                }
                l
                  ..rate = parseAmount(v)
                  ..rateFromItem = false;
                edited(c.price);
              },
            ),
              l.itemId == null || widget.pastRates == null ? null :
                Builder(builder: (context) => IconButton(
                  key: ValueKey('past-rates-$i'),
                  tooltip: 'Earlier prices',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 36),
                  icon: Icon(Icons.history_rounded, size: 18, color: context.cs.onSurfaceVariant),
                  onPressed: () => _showPastRates(context, l),
                ))),
          ),
          if (_disc) ...[
            _cell(
              context,
              _wDiscPct,
              _numField(
                context,
                label: 'Discount percent, row ${i + 1}',
                controller: c.discPct,
                onChanged: (v) {
                  l.discountPercent = parseAmount(v).clamp(0, 100).toDouble();
                  edited(c.discPct);
                },
              ),
            ),
            if (_showDiscAmt) _cell(
              context,
              _wDiscAmt,
              _numField(
                context,
                label: 'Discount amount, row ${i + 1}',
                controller: c.discAmt,
                onChanged: (v) {
                  final gross = l.qty * l.rate;
                  final amt = parseAmount(v);
                  l.discountPercent = gross <= 0 ? 0 : (amt / gross * 100).clamp(0, 100).toDouble();
                  final pct = l.discountPercent == 0 ? '' : numInput(round2(l.discountPercent));
                  if (c.discPct.text != pct) c.discPct.text = pct;
                  edited(c.discAmt);
                },
              ),
            ),
          ],
          if (_tax) ...[
            _cell(
              context,
              _wTaxPct,
              Container(
                // A line without GST stands out, as it is easy to miss.
                color: widget.useItems && l.taxRate <= 0 && !l.isBlank
                    ? AppColors.warning.withValues(alpha: 0.18)
                    : null,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                child: SmallDropdown<double>(
                  key: ValueKey('tax-$i'),
                  value: l.taxRate,
                  items: rates,
                  labelOf: (r) => r == 0 ? (widget.useItems ? 'No GST' : 'None') : _wTaxPct < 104 ? rateLabel(r) : 'GST ${rateLabel(r)}',
                  onChanged: (r) {
                    l.taxRate = r;
                    _fillDerived(l, c);
                    _changed();
                  },
                ),
              ),
            ),
            if (_showTaxAmt) _cell(
              context,
              _wTaxAmt,
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    calc.tax == 0 ? '' : money2(calc.tax),
                    style: context.tt.bodyMedium?.copyWith(fontFeatures: tabular),
                  ),
                ),
              ),
            ),
          ],
          _cell(
            context,
            _wAmount,
            _numField(
              context,
              label: 'Amount, row ${i + 1}',
              key: ValueKey('amount-$i'),
              controller: c.amount,
              last: true,
              onSubmit: () => _nextRow(i),
              onChanged: (v) {
                if (l.qty <= 0 && v.isNotEmpty) {
                  l.qty = 1;
                  c.qty.text = '1';
                }
                // Switching with and without GST converts this rate, so the
                // amount typed here stays.
                l
                  ..rate = rateForAmount(l, parseAmount(v))
                  ..rateFromItem = true;
                final p = l.rate == 0 ? '' : numInput(l.rate);
                if (c.price.text != p) c.price.text = p;
                edited(c.amount);
              },
            ),
          ),
          SizedBox(
            width: _wDel,
            child: Center(
              child: IconButton(
                tooltip: 'Remove row ${i + 1}',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 18, color: context.cs.onSurfaceVariant),
                onPressed: () => _removeRow(i),
              ),
            ),
          ),
        ],
      )),
    );
  }

  Widget _withButton(Widget field, Widget? button) =>
      Row(children: [Expanded(child: field), ?button]);

  /// Menu of the item's earlier prices for this party; picking one uses it.
  Future<void> _showPastRates(BuildContext cell, LineDraft l) async {
    final rates = await widget.pastRates!(l.itemId!);
    if (!mounted || !cell.mounted) return;
    if (rates.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('No earlier price for ${l.name} here')));
      return;
    }
    final box = cell.findRenderObject()! as RenderBox;
    final screen = Overlay.of(cell).context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height), ancestor: screen);
    final picked = await showMenu<PastRate>(
      context: cell,
      position: RelativeRect.fromLTRB(at.dx, at.dy, screen.size.width - at.dx - box.size.width, 0),
      items: [
        for (final r in rates)
          PopupMenuItem(
            value: r,
            child: Text('${inr(r.rateFor(l))} on ${dateFmt(r.date)}, ${r.number}'),
          ),
      ],
    );
    if (picked == null || !mounted) return;
    l
      ..rate = picked.rateFor(l)
      ..rateFromItem = true;
    if (_ctl[l] case final c?) _refreshAll(l, c);
    _changed();
  }

  void _nextRow(int i) {
    if (i + 1 >= lines.length) {
      _addRow();
    } else {
      _ctl[lines[i + 1]]?.nameFocus.requestFocus();
    }
  }

  /// The item name, with the line's description under it once the row has
  /// something in it (as on the printed invoice).
  Widget _itemCell(BuildContext context, LineDraft l, _RowCtl c, int i) {
    final withDesc = widget.useItems && (!l.isBlank || l.description.isNotEmpty);
    final small = context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant);
    // One layout for every row, so the item search keeps its focus and
    // suggestions when the description box appears under it.
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _nameField(context, l, c, i, compact: withDesc),
        if (withDesc)
          TextField(
            key: ValueKey('desc-$i'),
            controller: c.desc,
            style: small,
            minLines: 1,
            maxLines: 4,
            textInputAction: TextInputAction.next,
            decoration: _cellInput(
              context,
              hint: 'Add description',
              hintStyle: small?.copyWith(color: context.cs.onSurfaceVariant.withValues(alpha: 0.55)),
              padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.sm, 10),
            ),
            onSubmitted: (_) => c.qtyFocus.requestFocus(),
            onChanged: (v) {
              l.description = v;
              widget.onChanged();
            },
          ),
      ],
    );
  }

  Widget _nameField(BuildContext context, LineDraft l, _RowCtl c, int i, {required bool compact}) {
    return RawAutocomplete<_Opt>(
      textEditingController: c.name,
      focusNode: c.nameFocus,
      displayStringForOption: (o) => switch (o) {
        _ItemOpt(:final item) => item.name,
        _NameOpt(:final name) => name,
        _NewItemOpt(:final name) => name,
      },
      optionsBuilder: (v) => _options(v.text),
      onSelected: (o) async {
        switch (o) {
          case _ItemOpt(:final item):
            _applyItem(l, item);
          case _NameOpt(:final name):
            l.name = name;
            if (l.qty <= 0) l.qty = 1;
            _refreshAll(l, c);
            _changed();
            _focusCell(c.qtyFocus, c.qty);
          case _NewItemOpt(:final name):
            final item = await widget.onNewItem?.call(name);
            if (item != null && mounted) {
              _applyItem(l, item);
            } else {
              l.name = name;
              if (l.qty <= 0) l.qty = 1;
              _refreshAll(l, c);
              _changed();
            }
        }
      },
      fieldViewBuilder: (context, controller, focusNode, onSubmit) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, e) {
          if (e.logicalKey == LogicalKeyboardKey.arrowDown || e.logicalKey == LogicalKeyboardKey.arrowUp) {
            c.arrowed = true;
          }
          return KeyEventResult.ignored;
        },
        child: _named('Item, row ${i + 1}', TextField(
        key: ValueKey('item-$i'),
        controller: controller,
        focusNode: focusNode,
        style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        textInputAction: TextInputAction.next,
        decoration: _cellInput(
          context,
          hint: i == 0 && l.isBlank ? 'Type to search items' : null,
          padding: compact ? const EdgeInsets.fromLTRB(Space.sm, 10, Space.sm, 2) : null,
        ),
        onTap: l.itemId == null ? () => reopenSuggestions(focusNode) : null,
        onSubmitted: (v) {
          // Enter on the empty row after the last item doesn't add another.
          if (v.trim().isEmpty && !c.arrowed && lines.any((x) => !x.isBlank)) {
            widget.onFinished?.call();
          } else {
            onSubmit();
          }
          c.arrowed = false;
        },
        onChanged: (v) {
          if (l.itemId != null && v != l.name) l.itemId = null;
          l.name = v;
          if (v.trim().isNotEmpty && l.qty <= 0) {
            l.qty = 1;
            c.qty.text = '1';
          }
          _fillDerived(l, c);
          widget.onChanged();
        },
      ))),
      optionsViewBuilder: (context, onSelect, options) => _WideOptions(
        child: _OptionsView(
          options: options.toList(),
          onSelect: onSelect,
          stock: widget.stock,
          salePrice: widget.type.usesSalePrice,
          gst: widget.gst,
        ),
      ),
    );
  }

  Widget _totalRow(BuildContext context) {
    var qty = 0.0, disc = 0.0, tax = 0.0, amount = 0.0;
    for (final l in lines) {
      final c = l.calc(widget.interState);
      qty += l.qty;
      disc += c.discount;
      tax += c.tax;
      amount += c.total;
    }
    final bold = context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800, fontFeatures: tabular);
    Widget num(double w, String v) => SizedBox(
          width: w,
          child: Container(
            decoration: _cellBorder(context),
            padding: const EdgeInsets.symmetric(horizontal: Space.sm),
            alignment: Alignment.centerRight,
            child: Text(v, style: bold),
          ),
        );
    return Container(
      height: 56,
      color: context.cs.surfaceContainer,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: _wNo, child: Container(decoration: _cellBorder(context))),
          Expanded(
            child: Container(
              decoration: _cellBorder(context),
              padding: const EdgeInsets.symmetric(horizontal: Space.sm),
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: _wItemMin - Space.sm * 2 - Space.xs - 1),
                    child: OutlinedButton.icon(
                      key: const Key('add-row'),
                      onPressed: _addRow,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('ADD ROW', maxLines: 1, overflow: TextOverflow.ellipsis),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.xs),
                  // Gives way to the button when the column is narrow; the
                  // figures in this row speak for themselves.
                  Expanded(
                    child: Text('TOTAL',
                        style: bold, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            ),
          ),
          if (_hsn) SizedBox(width: _wHsn, child: Container(decoration: _cellBorder(context))),
          num(_wQty, qtyFmt(qty)),
          if (_unit) SizedBox(width: _wUnit, child: Container(decoration: _cellBorder(context))),
          SizedBox(width: _wPrice, child: Container(decoration: _cellBorder(context))),
          if (_disc) ...[
            SizedBox(width: _wDiscPct, child: Container(decoration: _cellBorder(context))),
            if (_showDiscAmt) num(_wDiscAmt, money2(disc)),
          ],
          if (_tax) ...[
            SizedBox(width: _wTaxPct, child: Container(decoration: _cellBorder(context))),
            if (_showTaxAmt) num(_wTaxAmt, money2(tax)),
          ],
          num(_wAmount, money2(amount)),
          SizedBox(width: _wDel),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ phone cards

  Future<void> _pickItems() async {
    final picked = await showItemPicker(context, type: widget.type, gst: widget.gst);
    if (picked == null || picked.isEmpty || !mounted) return;
    if (picked.length == 1 && picked.first.itemId == null) return _addCustom(picked.first);
    lines.removeWhere((l) => l.isBlank);
    for (final p in picked) {
      if (p.itemId != null) {
        final item = widget.items.where((i) => i.id == p.itemId).firstOrNull;
        if (item != null) {
          p.applyItem(item,
              salePrice: widget.type.usesSalePrice, includesTax: widget.priceIncludesTax, taxed: widget.gst);
        }
      }
      final same = p.itemId == null
          ? null
          : lines.where((x) => x.itemId == p.itemId && x.rate == p.rate && x.unit == p.unit).firstOrNull;
      if (same != null) {
        same.qty += p.qty;
      } else {
        lines.add(p);
      }
    }
    _prune();
    _changed();
  }

  Future<void> _addCustom([LineDraft? started]) async {
    final draft = (started ?? _blankLine(qty: 1))..priceIncludesTax = widget.priceIncludesTax;
    final res = await showLineEditor(context, draft,
        interState: widget.interState, gst: widget.gst, isNew: true);
    if (res?.line == null || res!.deleted || !mounted) return;
    lines.removeWhere((l) => l.isBlank);
    lines.add(res.line!);
    _prune();
    _changed();
  }

  Future<void> _editCard(int index) async {
    if (index < 0) return;
    final res = await showLineEditor(context, lines[index], interState: widget.interState, gst: widget.gst);
    if (res == null || !mounted) return;
    if (res.deleted) {
      _removeRow(index);
      return;
    }
    if (res.line != null) {
      lines[index] = res.line!;
      _prune();
      _changed();
    }
  }

  Widget _cardRow(BuildContext context, List<int> shown, int n) {
    final i = shown[n];
    return Padding(
      key: ObjectKey(lines[i]),
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Dismissible(
        key: ObjectKey(lines[i]),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => _removeRow(i),
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: Space.lg),
          decoration: BoxDecoration(
            color: AppColors.negative.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: const Icon(Icons.delete_outline, color: AppColors.negative),
        ),
        child: Row(children: [
          if (shown.length > 1)
            ReorderHandle(index: n, count: shown.length, onMove: (to) => _move(i, shown[to])),
          Expanded(
            child: _LineCard(
              index: n + 1,
              line: lines[i],
              interState: widget.interState,
              onTap: () => _editCard(i),
              onQty: (q) {
                lines[i].qty = q;
                final c = _ctl[lines[i]];
                if (c != null) _refreshAll(lines[i], c);
                _changed();
              },
            ),
          ),
        ]),
      ),
    );
  }

  Widget _cards(BuildContext context) {
    final shown = [
      for (var i = 0; i < lines.length; i++)
        if (!lines[i].isBlank) i,
    ];
    var qty = 0.0, amount = 0.0;
    for (final i in shown) {
      qty += lines[i].qty;
      amount += lines[i].calc(widget.interState).total;
    }
    return DocCard(
      padding: const EdgeInsets.fromLTRB(Space.md, Space.md, Space.md, Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(widget.useItems ? 'Items' : 'Particulars',
                  style: context.tt.labelSmall?.copyWith(
                      color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w700)),
              const Spacer(),
              if (widget.gst) SizedBox(
                width: 130,
                child: SmallDropdown<bool>(
                  key: const Key('price-mode'),
                  value: widget.priceIncludesTax,
                  items: const [false, true],
                  labelOf: (v) => v ? 'With GST' : 'Without GST',
                  onChanged: widget.onPriceMode,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          if (shown.isNotEmpty) ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: shown.length,
            onReorderItem: (from, to) => _move(shown[from], shown[to]),
            itemBuilder: (context, n) => _cardRow(context, shown, n),
          ),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              child: Text(
                widget.useItems ? 'No items yet' : 'Nothing added yet',
                textAlign: TextAlign.center,
                style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('add-items'),
                  onPressed: widget.useItems ? _pickItems : () => _addCustom(),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(widget.useItems ? 'Add items' : 'Add row'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                ),
              ),
              if (widget.useItems) ...[
                const SizedBox(width: Space.sm),
                TextButton(onPressed: () => _addCustom(), child: const Text('One-off line')),
              ],
            ],
          ),
          if (shown.isNotEmpty) ...[
            const Divider(height: Space.xl),
            Row(
              children: [
                Text('${shown.length} ${shown.length == 1 ? 'row' : 'rows'}, Qty ${qtyFmt(qty)}',
                    style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
                const Spacer(),
                Text(inr(round2(amount)),
                    style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800, fontFeatures: tabular)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Handle at the start of a line on phones: drag it to move the line, or tap
/// it to choose where the line goes.
class ReorderHandle extends StatelessWidget {
  const ReorderHandle({super.key, required this.index, required this.count, required this.onMove});
  final int index;
  final int count;
  final ValueChanged<int> onMove;

  @override
  Widget build(BuildContext context) => ReorderableDragStartListener(
        index: index,
        child: Semantics(
          button: true,
          label: 'Move line ${index + 1}',
          child: InkWell(
            key: ValueKey('move-line-$index'),
            onTap: () => showActionSheet(context, title: 'Move this line', actions: [
              if (index > 0) SheetAction(Icons.arrow_upward_rounded, 'Move up', () => onMove(index - 1)),
              if (index < count - 1)
                SheetAction(Icons.arrow_downward_rounded, 'Move down', () => onMove(index + 1)),
              if (index > 1) SheetAction(Icons.vertical_align_top_rounded, 'Move to the top', () => onMove(0)),
              if (index < count - 2)
                SheetAction(Icons.vertical_align_bottom_rounded, 'Move to the bottom', () => onMove(count - 1)),
            ]),
            child: SizedBox(
              width: kTapTarget,
              height: 56,
              child: Icon(Icons.drag_indicator_rounded, size: 20, color: context.cs.onSurfaceVariant),
            ),
          ),
        ),
      );
}

/// Lets the item suggestions be wider than the Item column, so names and
/// stock can be read in full. The list Flutter lays out is as narrow as the
/// field and only takes clicks inside it, so this one floats on its own.
class _WideOptions extends StatefulWidget {
  const _WideOptions({required this.child});
  final Widget child;

  @override
  State<_WideOptions> createState() => _WideOptionsState();
}

class _WideOptionsState extends State<_WideOptions> {
  static const _width = 440.0;
  final _portal = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => OverlayPortal.overlayChildLayoutBuilder(
          controller: _portal,
          overlayChildBuilder: (context, at) => Transform(
            transform: at.childPaintTransform,
            child: Align(
              alignment: Alignment.topLeft,
              child: TextFieldTapRegion(
                child: ExcludeFocus(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: c.maxWidth > _width ? c.maxWidth : _width,
                      maxHeight: c.maxHeight,
                    ),
                    child: widget.child,
                  ),
                ),
              ),
            ),
          ),
          child: const SizedBox(width: 1, height: 1),
        ),
      );
}

class _OptionsView extends StatelessWidget {
  const _OptionsView({required this.options, required this.onSelect, required this.stock, required this.salePrice, required this.gst});
  final bool gst;

  final List<_Opt> options;
  final AutocompleteOnSelected<_Opt> onSelect;
  final Map<int, double> stock;
  final bool salePrice;

  @override
  Widget build(BuildContext context) {
    final highlighted = AutocompleteHighlightedOption.of(context);
    return Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 8,
        color: context.panel,
        borderRadius: BorderRadius.circular(Radii.md),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320, maxWidth: 520, minWidth: 320),
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: Space.xs),
            shrinkWrap: true,
            itemCount: options.length,
            itemBuilder: (context, i) {
              final o = options[i];
              final selected = i == highlighted;
              final bg = selected ? context.cs.primary.withValues(alpha: 0.08) : null;
              return switch (o) {
                _ItemOpt(:final item) => InkWell(
                    onTap: () => onSelect(o),
                    child: Container(
                      color: bg,
                      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                                Text(
                                  [
                                    if (gst) 'GST ${rateLabel(item.taxRate)}',
                                    if (gst && item.hsn.isNotEmpty) 'HSN ${item.hsn}',
                                    if (item.itemType == 'product')
                                      'Stock ${qtyFmt(stock[item.id] ?? 0)} ${item.unit}',
                                  ].join(', '),
                                  style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          Text(inr(salePrice ? item.salePrice : item.purchasePrice),
                              style: context.tt.bodyMedium?.copyWith(fontFeatures: tabular)),
                        ],
                      ),
                    ),
                  ),
                _NameOpt(:final name) => InkWell(
                    onTap: () => onSelect(o),
                    child: Container(
                      color: bg,
                      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.md),
                      child: Text(name, style: context.tt.bodyMedium),
                    ),
                  ),
                _NewItemOpt(:final name) => InkWell(
                    onTap: () => onSelect(o),
                    child: Container(
                      color: bg,
                      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.md),
                      child: Row(children: [
                        Icon(Icons.add_circle_outline_rounded, size: 18, color: context.cs.primary),
                        const SizedBox(width: Space.sm),
                        Expanded(
                          child: Text('Add "$name" as a new item',
                              style: context.tt.bodyMedium
                                  ?.copyWith(color: context.cs.primary, fontWeight: FontWeight.w600)),
                        ),
                      ]),
                    ),
                  ),
              };
            },
          ),
        ),
      ),
    );
  }
}

/// One line on phones: name, qty x price, discount and tax, amount, and a
/// quantity stepper. Tapping opens the full line editor.
class _LineCard extends StatelessWidget {
  const _LineCard({
    required this.index,
    required this.line,
    required this.interState,
    required this.onTap,
    required this.onQty,
  });

  final int index;
  final LineDraft line;
  final bool interState;
  final VoidCallback onTap;
  final ValueChanged<double> onQty;

  @override
  Widget build(BuildContext context) {
    final c = line.calc(interState);
    final muted = context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant);
    return Material(
      color: context.cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(Radii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.xs, Space.sm),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$index. ${line.name}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    if (line.description.trim().isNotEmpty)
                      Text(line.description.trim(), maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
                    const SizedBox(height: 2),
                    Text(
                      [
                        '${qtyFmt(line.qty)}${line.unit.isEmpty ? '' : ' ${line.unit}'} × ${inr(line.rate)}',
                        if (line.discountPercent > 0) '−${numInput(round2(line.discountPercent))}%',
                        if (line.taxRate > 0) 'GST ${rateLabel(line.taxRate)}',
                      ].join(', '),
                      style: muted,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(inr(c.total),
                      style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800, fontFeatures: tabular)),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Less',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.remove_circle_outline, size: 20),
                        onPressed: line.qty > 1 ? () => onQty(line.qty - 1) : null,
                      ),
                      IconButton(
                        tooltip: 'More',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.add_circle_outline, size: 20),
                        onPressed: () => onQty(line.qty + 1),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
