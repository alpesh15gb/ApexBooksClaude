import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/command_palette.dart' show shortcutLabel;
import '../../../core/format.dart';
import '../../../data/txn_type.dart';
import '../../../ui/ui.dart';

// Shared frame for every create and edit screen: a slim header with the
// document name (and a Credit / Cash switch where it applies), the party on
// the top left, number and dates on the top right, the body (usually the
// line-item grid), add-ons and totals below it, and Share / Save pinned at
// the bottom right. One layout for all documents, so the hands learn it once.

/// Width from which the form uses its desktop layout (two columns on top,
/// spreadsheet grid for lines).
const double docWideBreakpoint = 760;

/// Page frame of a document form.
class DocFrame extends StatelessWidget {
  const DocFrame({
    super.key,
    required this.title,
    required this.type,
    required this.children,
    required this.bottomBar,
    this.toggle,
    this.tabs,
    this.onSave,
    this.onSaveNew,
    this.onSavePrint,
    this.trailing = const [],
    this.confirmClose,
  });

  /// Whether the form holds unsaved work; closing then asks first.
  final bool Function()? confirmClose;

  /// Short document name, e.g. "Sale" or "Payment-In".
  final String title;
  final TxnType type;
  final Widget? toggle;

  /// Optional strip of open documents shown above the header.
  final Widget? tabs;
  final List<Widget> children;
  final Widget bottomBar;
  /// Ctrl S, Ctrl Enter and Ctrl P.
  final VoidCallback? onSave, onSaveNew, onSavePrint;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final save = onSave;
    Widget body = Scaffold(
      backgroundColor: context.cs.surfaceContainerLow,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?tabs,
            DocHeader(title: title, type: type, toggle: toggle, trailing: trailing),
            Expanded(
              child: LayoutBuilder(builder: (context, c) {
                final wide = c.maxWidth >= docWideBreakpoint;
                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                      wide ? Space.xl : Space.md, wide ? Space.lg : Space.md, wide ? Space.xl : Space.md, Space.xxl),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1480),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: children,
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
      bottomNavigationBar: bottomBar,
    );
    if (save != null) {
      body = CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyS, control: true): save,
          const SingleActivator(LogicalKeyboardKey.keyS, meta: true): save,
          if (onSavePrint case final print?) ...{
            const SingleActivator(LogicalKeyboardKey.keyP, control: true): print,
            const SingleActivator(LogicalKeyboardKey.keyP, meta: true): print,
          },
          if (onSaveNew case final next?) ...{
            const SingleActivator(LogicalKeyboardKey.enter, control: true): next,
            const SingleActivator(LogicalKeyboardKey.enter, meta: true): next,
          },
        },
        child: Focus(autofocus: true, child: body),
      );
    }
    final guard = confirmClose;
    return guard == null ? body : UnsavedGuard(isDirty: guard, child: body);
  }
}

/// "Sale | Credit (o) Cash" header line with a back button.
class DocHeader extends StatelessWidget {
  const DocHeader({super.key, required this.title, required this.type, this.toggle, this.trailing = const []});

  final String title;
  final TxnType type;
  final Widget? toggle;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    final wide = MediaQuery.sizeOf(context).width >= docWideBreakpoint;
    return Material(
      color: context.panel,
      child: Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.line))),
        padding: EdgeInsets.fromLTRB(canPop ? Space.xs : Space.lg, Space.sm, Space.md, Space.sm),
        child: Row(
          children: [
            if (canPop) const BackButton(),
            Container(
              width: 4,
              height: 22,
              margin: const EdgeInsets.only(right: Space.sm),
              decoration: BoxDecoration(color: colorFor(type), borderRadius: BorderRadius.circular(2)),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            if (toggle != null) ...[
              Container(
                width: 1,
                height: 22,
                margin: const EdgeInsets.symmetric(horizontal: Space.md),
                color: context.line,
              ),
              toggle!,
            ],
            const Spacer(),
            ...trailing,
            if (wide)
              Tooltip(
                message: '${shortcutLabel('S')} saves',
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
                  decoration: BoxDecoration(
                    border: Border.all(color: context.line),
                    borderRadius: BorderRadius.circular(Radii.sm),
                  ),
                  child: Text(shortcutLabel('S'),
                      style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w700)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "Credit (o) Cash" switch. [cash] true selects Cash.
class CreditCashToggle extends StatelessWidget {
  const CreditCashToggle({super.key, required this.cash, required this.onChanged});

  final bool cash;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    TextStyle? style(bool on) => context.tt.labelLarge?.copyWith(
          fontWeight: on ? FontWeight.w800 : FontWeight.w500,
          color: on ? context.cs.primary : context.cs.onSurfaceVariant,
        );
    return Semantics(
      label: cash ? 'Cash, tap for credit' : 'Credit, tap for cash',
      toggled: cash,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.pill),
        onTap: () => onChanged(!cash),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Credit', style: style(!cash)),
              const SizedBox(width: Space.xs),
              SizedBox(
                height: 28,
                child: FittedBox(
                  child: Switch(
                    key: const Key('credit-cash'),
                    value: cash,
                    onChanged: onChanged,
                    thumbIcon: WidgetStatePropertyAll(Icon(cash ? Icons.payments_rounded : Icons.schedule_rounded)),
                  ),
                ),
              ),
              const SizedBox(width: Space.xs),
              Text('Cash', style: style(cash)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Party on the left, number and dates on the right; stacked on phones.
class DocTopSection extends StatelessWidget {
  const DocTopSection({super.key, required this.left, required this.right});

  final Widget left;
  final List<Widget> right;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= docWideBreakpoint;
        final meta = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < right.length; i++) ...[
              if (i > 0) const SizedBox(height: 2),
              right[i],
            ],
          ],
        );
        if (!wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DocCard(child: left),
              const SizedBox(height: Space.md),
              DocCard(child: meta),
            ],
          );
        }
        return DocCard(
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Padding(padding: const EdgeInsets.only(top: Space.sm), child: Align(alignment: Alignment.topLeft, child: left))),
              const SizedBox(width: Space.xl),
              SizedBox(width: c.maxWidth >= 1100 ? 420 : 360, child: meta),
            ],
          ),
        );
      });
}

/// White (or dark surface) block the form is built from.
class DocCard extends StatelessWidget {
  const DocCard({super.key, required this.child, this.padding = const EdgeInsets.all(Space.lg)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: context.panel,
          borderRadius: BorderRadius.circular(Radii.lg),
          border: Border.all(color: context.line),
        ),
        child: child,
      );
}

/// One "Label   value" row of the meta block on the top right.
class MetaRow extends StatelessWidget {
  const MetaRow({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Row(
          children: [
            SizedBox(
              width: 112,
              child: Text(
                label,
                textAlign: TextAlign.right,
                style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(child: child),
          ],
        ),
      );
}

InputDecoration metaDecoration(BuildContext context, {Widget? suffix, String? hint, String? error}) => InputDecoration(
      isDense: true,
      filled: false,
      hintText: hint,
      errorText: error,
      suffixIcon: suffix,
      suffixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      contentPadding: const EdgeInsets.symmetric(vertical: Space.sm),
      border: UnderlineInputBorder(borderSide: BorderSide(color: context.line)),
      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: context.line)),
      focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: context.cs.primary, width: 2)),
    );

/// Underlined value that opens a picker when tapped (date, state, account).
class MetaPicker extends StatelessWidget {
  const MetaPicker({
    super.key,
    required this.text,
    required this.onTap,
    this.icon = Icons.arrow_drop_down_rounded,
    this.placeholder = 'Select',
    this.onClear,
  });

  final String? text;
  final VoidCallback onTap;
  final IconData icon;
  final String placeholder;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final empty = text == null || text!.isEmpty;
    return InkWell(
      onTap: onTap,
      child: InputDecorator(
        decoration: metaDecoration(
          context,
          suffix: onClear != null && !empty
              ? IconButton(
                  tooltip: 'Clear',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: onClear,
                )
              : Icon(icon, size: 20, color: context.cs.primary),
        ),
        child: Text(
          empty ? placeholder : text!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.tt.bodyLarge?.copyWith(
            color: empty ? context.cs.onSurfaceVariant : null,
            fontWeight: empty ? null : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Date row with a calendar icon.
class MetaDate extends StatelessWidget {
  const MetaDate({super.key, required this.value, required this.onChanged, this.placeholder = 'Add', this.onClear});
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final String placeholder;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => MetaPicker(
        text: value == null ? null : dateFmt(value!),
        placeholder: placeholder,
        icon: Icons.calendar_month_rounded,
        onClear: onClear,
        onTap: () async {
          final d = await showDatePicker(
            context: context,
            initialDate: value ?? DateTime.now(),
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
          );
          if (d != null) onChanged(d);
        },
      );
}

/// Document number typed as one value ("INV-12"); split into prefix and
/// number for saving.
class DocNumberField extends StatefulWidget {
  const DocNumberField(
      {super.key, required this.prefix, required this.number, required this.onChanged, this.onValid});
  final String prefix;
  final int number;
  final void Function(String prefix, int number) onChanged;

  /// Told on every change whether what is typed can be used, so the form
  /// can refuse to save instead of using the last good number.
  final ValueChanged<bool>? onValid;

  @override
  State<DocNumberField> createState() => _DocNumberFieldState();
}

/// Splits "INV-0012" into ("INV-00", 12), so the zeros stay on the document;
/// null when there is no number above zero at the end.
(String, int)? splitDocNumber(String s) {
  final m = RegExp(r'^(.*?)([1-9]\d*)$').firstMatch(s.trim());
  if (m == null) return null;
  final n = int.tryParse(m.group(2)!);
  if (n == null) return null;
  return (m.group(1)!, n);
}

class _DocNumberFieldState extends State<DocNumberField> {
  late final _c = TextEditingController(text: '${widget.prefix}${widget.number}');
  String? _error;

  @override
  void didUpdateWidget(DocNumberField old) {
    super.didUpdateWidget(old);
    final now = '${widget.prefix}${widget.number}';
    final parsed = splitDocNumber(_c.text);
    if (parsed == null || '${parsed.$1}${parsed.$2}' != now) {
      if (_error == null) _c.text = now;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        key: const Key('doc-number'),
        controller: _c,
        style: context.tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
        decoration: metaDecoration(context, error: _error),
        onChanged: (v) {
          final p = splitDocNumber(v);
          setState(() => _error = p == null ? 'End it with a number' : null);
          widget.onValid?.call(p != null);
          if (p != null) widget.onChanged(p.$1, p.$2);
        },
      );
}

/// Plain underlined text input for the meta block.
class MetaText extends StatelessWidget {
  const MetaText({super.key, required this.controller, this.hint, this.onChanged, this.fieldKey});
  final TextEditingController controller;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) => TextField(
        key: fieldKey,
        controller: controller,
        onChanged: onChanged,
        style: context.tt.bodyLarge,
        decoration: metaDecoration(context, hint: hint),
      );
}

/// Outlined box with a floating label, used for the party and similar
/// headline fields on the top left.
InputDecoration boxDecoration(BuildContext context, String label, {Widget? suffix, Widget? prefix, String? hint}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: context.panel,
      suffixIcon: suffix,
      prefixIcon: prefix,
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.sm)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.sm),
        borderSide: BorderSide(color: context.cs.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.sm),
        borderSide: BorderSide(color: context.cs.primary, width: 2),
      ),
    );

/// "ADD DESCRIPTION" style button that turns into its field once used.
class AddOnSection extends StatelessWidget {
  const AddOnSection({
    super.key,
    required this.label,
    required this.icon,
    required this.open,
    required this.onOpen,
    required this.child,
  });

  final String label;
  final IconData icon;
  final bool open;
  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSize(
        duration: Motion.fast,
        alignment: Alignment.topLeft,
        child: open
            ? child
            : Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: onOpen,
                  icon: Icon(icon, size: 18),
                  label: Text(label),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.cs.onSurfaceVariant,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                    side: BorderSide(color: context.line),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
                  ),
                ),
              ),
      );
}

/// Add-ons on the left (terms, description, files), totals on the right;
/// stacked on phones.
class DocBottomSection extends StatelessWidget {
  const DocBottomSection({super.key, required this.addOns, required this.totals});

  final List<Widget> addOns;
  final Widget totals;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= docWideBreakpoint;
        final left = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < addOns.length; i++) ...[
              if (i > 0) const SizedBox(height: Space.md),
              addOns[i],
            ],
          ],
        );
        if (!wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [DocCard(child: totals), const SizedBox(height: Space.md), left],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: Space.xl),
            SizedBox(width: c.maxWidth >= 1100 ? 440 : 380, child: DocCard(child: totals)),
          ],
        );
      });
}

/// Label on the left, value on the right; for the totals block.
class TotalLine extends StatelessWidget {
  const TotalLine(this.label, this.value, {super.key, this.strong = false, this.color, this.trailing});
  final String label;
  final String value;
  final bool strong;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final style = strong
        ? context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: color, fontFeatures: tabular)
        : context.tt.bodyMedium?.copyWith(color: color, fontFeatures: tabular);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: strong
                    ? context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)
                    : context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
          ),
          ?trailing,
          Text(value, style: style),
        ],
      ),
    );
  }
}

/// Bottom bar: running total on the left, Share and Save on the right.
class DocActionBar extends StatelessWidget {
  const DocActionBar({
    super.key,
    required this.total,
    required this.caption,
    required this.saving,
    required this.onSave,
    this.onShare,
    this.shareLabel = 'Share',
    this.onSaveNew,
    this.onSavePrint,
    this.saveLabel = 'Save',
    this.captionColor,
  });

  final double total;
  final String caption;
  final Color? captionColor;
  final bool saving;
  final VoidCallback onSave;
  final VoidCallback? onShare;
  final String shareLabel;
  final VoidCallback? onSaveNew;
  final VoidCallback? onSavePrint;
  final String saveLabel;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 420;
    return StickyActionBar(
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.labelMedium?.copyWith(color: captionColor ?? context.cs.onSurfaceVariant)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: MoneyText(inr(total), size: 22),
                ),
              ],
            ),
          ),
          if (onShare != null) ...[
            narrow
                ? IconButton.outlined(
                    tooltip: shareLabel,
                    onPressed: saving ? null : onShare,
                    icon: const Icon(Icons.share_rounded),
                  )
                : OutlinedButton.icon(
                    onPressed: saving ? null : onShare,
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: Text(shareLabel),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  ),
            const SizedBox(width: Space.sm),
          ],
          if (onSavePrint != null && !narrow) ...[
            // Four buttons don't fit beside the total on a small window.
            if (width < 1000)
              IconButton.outlined(
                key: const Key('save-print'),
                tooltip: 'Save and print (${shortcutLabel('P')})',
                onPressed: saving ? null : onSavePrint,
                icon: const Icon(Icons.print_outlined),
              )
            else
              Tooltip(message: shortcutLabel('P'), child: OutlinedButton.icon(
                key: const Key('save-print'),
                onPressed: saving ? null : onSavePrint,
                icon: const Icon(Icons.print_outlined, size: 18),
                label: const Text('Save and print'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              )),
            const SizedBox(width: Space.sm),
          ],
          if (onSaveNew != null && !narrow) ...[
            Tooltip(message: shortcutLabel('Enter'), child: OutlinedButton(
              onPressed: saving ? null : onSaveNew,
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Save and new'),
            )),
            const SizedBox(width: Space.sm),
          ],
          GradientButton(
            label: saving ? 'Saving' : saveLabel,
            icon: Icons.check_rounded,
            height: 48,
            onPressed: saving ? null : onSave,
          ),
        ],
      ),
    );
  }
}

/// Compact dropdown used inside the grid and the totals block.
class SmallDropdown<T> extends StatelessWidget {
  const SmallDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.labelOf,
    required this.onChanged,
    this.dense = true,
  });

  final T value;
  final List<T> items;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;
  final bool dense;

  @override
  Widget build(BuildContext context) => DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: items.contains(value) ? value : null,
          isExpanded: true,
          isDense: dense,
          borderRadius: BorderRadius.circular(Radii.sm),
          style: context.tt.bodyMedium,
          icon: Icon(Icons.arrow_drop_down_rounded, color: context.cs.onSurfaceVariant),
          items: [
            for (final i in items)
              DropdownMenuItem<T>(value: i, child: Text(labelOf(i), maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      );
}

/// Accent colour used by headers and the action bar for a type.
Color docAccent(TxnType t) => colorFor(t);
