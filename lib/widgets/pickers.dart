import 'package:material_ui/material_ui.dart';

import '../core/indian_states.dart';

/// Generic searchable bottom-sheet picker.
Future<T?> showSearchPicker<T>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required String Function(T) labelOf,
  String Function(T)? subtitleOf,
  T? selected,
  Widget? header,
  bool autofocus = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _SearchPickerSheet<T>(
      title: title,
      options: options,
      labelOf: labelOf,
      subtitleOf: subtitleOf,
      selected: selected,
      header: header,
      autofocus: autofocus,
    ),
  );
}

class _SearchPickerSheet<T> extends StatefulWidget {
  const _SearchPickerSheet({
    required this.title,
    required this.options,
    required this.labelOf,
    this.subtitleOf,
    this.selected,
    this.header,
    this.autofocus = false,
  });

  final bool autofocus;
  final String title;
  final List<T> options;
  final String Function(T) labelOf;
  final String Function(T)? subtitleOf;
  final T? selected;
  final Widget? header;

  @override
  State<_SearchPickerSheet<T>> createState() => _SearchPickerSheetState<T>();
}

class _SearchPickerSheetState<T> extends State<_SearchPickerSheet<T>> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.options
        .where((o) =>
            widget.labelOf(o).toLowerCase().contains(_q) ||
            (widget.subtitleOf?.call(o).toLowerCase().contains(_q) ?? false))
        .toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.8,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
          ),
          if (widget.options.length > 6)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                autofocus: widget.autofocus,
                decoration: const InputDecoration(
                    hintText: 'Search', prefixIcon: Icon(Icons.search)),
                onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
              ),
            ),
          ?widget.header,
          Expanded(
            child: ListView.builder(
              itemCount: filtered.length,
              itemBuilder: (ctx, i) {
                final o = filtered[i];
                return ListTile(
                  title: Text(widget.labelOf(o)),
                  subtitle: widget.subtitleOf == null ? null : Text(widget.subtitleOf!(o)),
                  trailing: o == widget.selected ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(ctx, o),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// A form-style field that opens a picker when tapped.
class PickerField extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    required this.valueText,
    required this.onTap,
    this.errorText,
    this.icon,
  });

  final String label;
  final String? valueText;
  final VoidCallback onTap;
  final String? errorText;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            errorText: errorText,
            prefixIcon: icon == null ? null : Icon(icon),
            suffixIcon: const Icon(Icons.arrow_drop_down),
          ),
          isEmpty: valueText == null || valueText!.isEmpty,
          child: Text(valueText ?? ''),
        ),
      );
}

Future<IndianState?> pickState(BuildContext context, {String? current}) =>
    showSearchPicker<IndianState>(
      context,
      title: 'Select state',
      options: [...indianStates]..sort((a, b) => a.name.compareTo(b.name)),
      autofocus: true,
      labelOf: (s) => s.name,
      subtitleOf: (s) => 'Code ${s.code}',
      selected: stateByCode(current),
    );
