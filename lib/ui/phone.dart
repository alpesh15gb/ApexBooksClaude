// Phone kit: the shared building blocks for phone layouts (below 840 px).
//
// Rules and examples are in docs/MOBILE.md. Every phone screen builds from
// these pieces so lists, forms and detail screens look and behave the same:
//
// * Lists: [PhoneListScaffold] with a compact app bar, a search button that
//   turns the bar into a search field, a pinned filter row
//   ([FilterDropdownButton]), an optional [SummaryStrip], rows made of
//   [PhoneListRow] with a [StatusChip], and a [PhoneFab].
// * Forms: [PhoneFormScaffold] (close button, sections, [PhoneActionBar]
//   that rides above the keyboard), [FormSection], [FieldTile] for anything
//   picked (dates, states, accounts), [PhoneTextField] for typing,
//   [SwitchTile], [AmountLine] for totals.
// * Detail screens: [ActionStrip] for the main actions under the header.
// * Choices: [showChoiceSheet] instead of dropdown menus.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../features/sales/sales_logic.dart' show DocStatus;
import '../widgets/responsive.dart';
import 'surfaces.dart';
import 'unsaved.dart';

/// True below the desktop breakpoint: phones and small tablets in portrait.
bool isPhone(BuildContext context) => !isWide(context);

/// Minimum height of anything tappable on phones.
const double kTapTarget = 48;

/// Side padding of phone screens.
const double kPhonePad = Space.lg;

// ------------------------------------------------------------------ status

/// Meaning of a status, which fixes its colour everywhere in the app.
enum StatusTone {
  /// Draft, estimate, cancelled, settled: nothing to do.
  neutral,

  /// Open, sent, not yet due.
  info,

  /// Paid, received, in stock.
  success,

  /// Partly paid, due soon, low stock.
  warning,

  /// Overdue, out of stock, failed.
  danger;

  Color color(BuildContext context) => switch (this) {
    StatusTone.neutral => context.cs.onSurfaceVariant,
    StatusTone.info => AppColors.sky,
    StatusTone.success => AppColors.positive,
    StatusTone.warning => AppColors.warning,
    StatusTone.danger => AppColors.negative,
  };
}

/// Small rounded label for a document or record status. Colour comes from
/// [tone]; the text always says the status too.
class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.tone = StatusTone.neutral, this.icon});
  final String label;
  final StatusTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = tone.color(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: context.isDark ? 0.2 : 0.11),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: c), const SizedBox(width: 3)],
          Text(
            label,
            maxLines: 1,
            style: TextStyle(color: c, fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.35),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------------- lists

/// One record in a phone list: name and amount on the first line, number,
/// date or other detail and a status on the second.
///
/// ```
/// Kaveri Stores                    ₹26,975.00
/// INV6 · 07 Dec 2026                  [Overdue]
/// ```
class PhoneListRow extends StatelessWidget {
  const PhoneListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.amount,
    this.amountColor,
    this.status,
    this.leading,
    this.onTap,
    this.onLongPress,
    this.onMore,
    this.divider = true,
  });

  final String title;
  final String? subtitle;

  /// Already formatted, e.g. `inr(total)`.
  final String? amount;
  final Color? amountColor;

  /// Usually a [StatusChip]; may be any small widget (e.g. a balance).
  final Widget? status;
  final Widget? leading;
  final VoidCallback? onTap;

  /// Opens the row's quick actions (see [showActionSheet]).
  final VoidCallback? onLongPress;

  /// Shows a ⋮ button at the end of the row for the same quick actions, so
  /// they can be found without knowing about the long press.
  final VoidCallback? onMore;

  /// Hairline under the row, inset to the text.
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final muted = context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant, fontSize: 13);
    final row = Padding(
      padding: EdgeInsets.fromLTRB(kPhonePad, 12, onMore == null ? kPhonePad : 0, 12),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: Space.md)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.titleSmall?.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (amount != null) ...[
                      const SizedBox(width: Space.sm),
                      Text(
                        amount!,
                        style: context.tt.titleSmall?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          fontFeatures: tabular,
                          color: amountColor,
                        ),
                      ),
                    ],
                  ],
                ),
                if (subtitle != null || status != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(subtitle ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                      ),
                      if (status != null) ...[const SizedBox(width: Space.sm), status!],
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (onMore != null)
            IconButton(
              tooltip: 'More actions',
              onPressed: onMore,
              icon: Icon(Icons.more_vert_rounded, size: 20, color: context.cs.onSurfaceVariant),
            ),
        ],
      ),
    );
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: divider
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: context.line, width: 0.8)),
                  ),
                  child: row,
                )
              : row,
        ),
      ),
    );
  }
}

/// Group heading inside a phone list, e.g. a date with the day's total.
class PhoneGroupHeader extends StatelessWidget {
  const PhoneGroupHeader(this.label, {super.key, this.trailing});
  final String label;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final style = context.tt.labelSmall?.copyWith(
      color: context.cs.onSurfaceVariant,
      fontWeight: FontWeight.w600,
      fontSize: 12.5,
    );
    return Container(
      color: context.cs.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(kPhonePad, 8, kPhonePad, 8),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          if (trailing != null) Text(trailing!, style: style?.copyWith(fontFeatures: tabular)),
        ],
      ),
    );
  }
}

/// A figure in a [SummaryStrip].
class SummaryItem {
  const SummaryItem(this.label, this.value, {this.color, this.onTap});
  final String label;
  final String value;
  final Color? color;
  final VoidCallback? onTap;
}

/// Two or three key figures in one compact row at the top of a list, in
/// place of a large hero card. Each figure can filter the list on tap.
class SummaryStrip extends StatelessWidget {
  const SummaryStrip({super.key, required this.items});
  final List<SummaryItem> items;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(kPhonePad, Space.sm, kPhonePad, Space.md),
    child: Container(
      decoration: BoxDecoration(
        color: context.panel,
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: context.line),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) VerticalDivider(width: 1, thickness: 1, color: context.line),
              Expanded(child: _SummaryCell(items[i])),
            ],
          ],
        ),
      ),
    ),
  );
}

class _SummaryCell extends StatelessWidget {
  const _SummaryCell(this.item);
  final SummaryItem item;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: item.onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant, fontSize: 11.5),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              item.value,
              style: context.tt.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                fontFeatures: tabular,
                color: item.color,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// One option in [showChoiceSheet] or a [FilterDropdownButton].
class ChoiceOption<T> {
  const ChoiceOption(this.value, this.label, {this.subtitle, this.icon, this.count});
  final T value;
  final String label;
  final String? subtitle;
  final IconData? icon;

  /// Shown on the right, e.g. how many records the filter keeps.
  final int? count;
}

/// Bottom sheet with a list of options and a tick on the current one.
/// Returns the picked value, or null when dismissed. Use instead of
/// dropdown menus on phones.
Future<T?> showChoiceSheet<T>(
  BuildContext context, {
  required String title,
  required List<ChoiceOption<T>> options,
  T? selected,
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (ctx) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.sm),
          child: Text(title, style: ctx.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: Space.lg),
            children: [
              for (final o in options)
                ListTile(
                  minTileHeight: kTapTarget + 8,
                  leading: o.icon == null ? null : Icon(o.icon, color: ctx.cs.onSurfaceVariant),
                  title: Text(
                    o.label,
                    style: TextStyle(fontWeight: o.value == selected ? FontWeight.w700 : FontWeight.w500),
                  ),
                  subtitle: o.subtitle == null ? null : Text(o.subtitle!),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (o.count != null)
                        Text('${o.count}', style: ctx.tt.bodyMedium?.copyWith(color: ctx.cs.onSurfaceVariant)),
                      if (o.value == selected) ...[
                        const SizedBox(width: Space.sm),
                        Icon(Icons.check_rounded, color: ctx.cs.primary),
                      ],
                    ],
                  ),
                  onTap: () => Navigator.pop(ctx, o.value),
                ),
            ],
          ),
        ),
      ],
    ),
  ),
);

/// An action in [showActionSheet] or an [ActionStrip].
class SheetAction {
  const SheetAction(this.icon, this.label, this.onTap, {this.color, this.destructive = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final bool destructive;
}

/// Bottom sheet of quick actions for a record, e.g. on long-press of a list
/// row: Share, Record payment, Edit, Duplicate, Delete.
Future<void> showActionSheet(BuildContext context, {String? title, required List<SheetAction> actions}) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(kPhonePad, 0, kPhonePad, Space.sm),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ctx.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            for (final a in actions)
              ListTile(
                minTileHeight: kTapTarget + 4,
                leading: Icon(a.icon, color: a.destructive ? AppColors.negative : (a.color ?? ctx.cs.onSurfaceVariant)),
                title: Text(a.label, style: TextStyle(color: a.destructive ? AppColors.negative : null)),
                onTap: () {
                  Navigator.pop(ctx);
                  a.onTap();
                },
              ),
            const SizedBox(height: Space.sm),
          ],
        ),
      ),
    );

/// "All invoices ▾": the current filter of a list; tap to pick another
/// from a sheet. Put it in [PhoneListScaffold.filterBar].
class FilterDropdownButton<T> extends StatelessWidget {
  const FilterDropdownButton({
    super.key,
    required this.title,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  /// Sheet title, e.g. "Show invoices".
  final String title;
  final List<ChoiceOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = options.where((o) => o.value == value).firstOrNull ?? options.first;
    return InkWell(
      borderRadius: BorderRadius.circular(Radii.sm),
      onTap: () async {
        final v = await showChoiceSheet<T>(context, title: title, options: options, selected: value);
        if (v != null) onChanged(v);
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                current.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (current.count != null) ...[
              const SizedBox(width: 6),
              Text('${current.count}', style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
            ],
            const SizedBox(width: 2),
            Icon(Icons.keyboard_arrow_down_rounded, color: context.cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// The main "new" button of a phone list, bottom right.
class PhoneFab extends StatelessWidget {
  const PhoneFab({super.key, required this.label, required this.onPressed, this.icon = Icons.add_rounded});
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FloatingActionButton.extended(
    heroTag: null,
    onPressed: onPressed,
    backgroundColor: AppColors.brand,
    foregroundColor: Colors.white,
    elevation: 0,
    highlightElevation: 0,
    icon: Icon(icon),
    label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
  );
}

/// Page frame for a phone list screen.
///
/// Compact app bar with [title] and [actions]; when [onSearch] is set a
/// search button turns the bar into a search field. [filterBar] stays
/// pinned under the bar (put a [FilterDropdownButton] in it), [header]
/// scrolls away (e.g. a [SummaryStrip]). Content goes in [slivers]; leave
/// [empty] for when there is nothing to show. The [fab] sits in a bar under
/// the list, so it never covers a row.
class PhoneListScaffold extends StatefulWidget {
  const PhoneListScaffold({
    super.key,
    required this.title,
    this.actions = const [],
    this.searchHint,
    this.onSearch,
    this.filterBar,
    this.header,
    this.slivers = const [],
    this.empty,
    this.fab,
    this.onRefresh,
    this.leading,
  });

  final String title;
  final List<Widget> actions;
  final String? searchHint;
  final ValueChanged<String>? onSearch;
  final Widget? filterBar;
  final Widget? header;
  final List<Widget> slivers;

  /// Shown under the header and filter instead of [slivers] when set.
  final Widget? empty;
  final Widget? fab;
  final Future<void> Function()? onRefresh;
  final Widget? leading;

  @override
  State<PhoneListScaffold> createState() => _PhoneListScaffoldState();
}

class _PhoneListScaffoldState extends State<PhoneListScaffold> {
  bool _searching = false;
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _close() {
    setState(() => _searching = false);
    if (_q.text.isNotEmpty) {
      _q.clear();
      widget.onSearch?.call('');
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSearch = widget.onSearch != null;
    final appBar = AppBar(
      leading: _searching
          ? IconButton(tooltip: 'Close search', onPressed: _close, icon: const BackButtonIcon())
          : widget.leading,
      titleSpacing: _searching ? 0 : null,
      title: _searching
          ? TextField(
              key: const Key('phone-search'),
              controller: _q,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: widget.searchHint ?? 'Search',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
              ),
              onChanged: widget.onSearch,
            )
          : Text(widget.title, style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, fontSize: 20)),
      actions: _searching
          ? [
              IconButton(
                tooltip: 'Clear',
                onPressed: () {
                  _q.clear();
                  widget.onSearch?.call('');
                },
                icon: const Icon(Icons.close_rounded),
              ),
            ]
          : [
              if (canSearch)
                IconButton(
                  key: const Key('phone-search-button'),
                  tooltip: 'Search',
                  onPressed: () => setState(() => _searching = true),
                  icon: const Icon(Icons.search_rounded),
                ),
              ...widget.actions,
              const SizedBox(width: Space.xs),
            ],
    );

    final slivers = <Widget>[
      if (widget.header != null && !_searching) SliverToBoxAdapter(child: widget.header),
      if (widget.filterBar != null)
        SliverPersistentHeader(
          pinned: true,
          delegate: _PinnedBar(widget.filterBar!, Theme.of(context).scaffoldBackgroundColor, context.line),
        ),
      if (widget.empty != null)
        // Not SliverFillRemaining(hasScrollBody: false): it measures the
        // child's intrinsic height, which a scrollable empty state such as
        // EmptyIllustration can't report.
        SliverLayoutBuilder(
          builder: (context, constraints) => SliverToBoxAdapter(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.remainingPaintExtent),
              child: Center(child: widget.empty),
            ),
          ),
        )
      else ...[
        ...widget.slivers,
        const SliverToBoxAdapter(child: SizedBox(height: Space.xl)),
      ],
    ];
    Widget body = CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: slivers,
    );
    if (widget.onRefresh != null) body = RefreshIndicator(onRefresh: widget.onRefresh!, child: body);
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        appBar: appBar,
        body: body,
        // In its own bar under the list, never over a name or an amount.
        bottomNavigationBar: widget.fab == null
            ? null
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: context.panel,
                  border: Border(top: BorderSide(color: context.line, width: 0.8)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: kPhonePad, vertical: Space.sm),
                    child: SizedBox(height: kTapTarget, width: double.infinity, child: widget.fab),
                  ),
                ),
              ),
      ),
    );
  }
}

class _PinnedBar extends SliverPersistentHeaderDelegate {
  _PinnedBar(this.child, this.bg, this.line);
  final Widget child;
  final Color bg;
  final Color line;

  @override
  double get minExtent => 52;
  @override
  double get maxExtent => 52;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => Container(
    decoration: BoxDecoration(
      color: bg,
      border: Border(bottom: BorderSide(color: line)),
    ),
    padding: const EdgeInsets.symmetric(horizontal: kPhonePad - Space.xs),
    alignment: Alignment.centerLeft,
    child: child,
  );

  @override
  bool shouldRebuild(covariant _PinnedBar old) => old.child != child || old.bg != bg || old.line != line;
}

// -------------------------------------------------------------------- forms

/// Page frame for a phone create or edit form: a close button, the form's
/// sections and a [PhoneActionBar] that stays above the keyboard.
///
/// When [confirmClose] returns true (unsaved changes), closing asks first.
class PhoneFormScaffold extends StatelessWidget {
  const PhoneFormScaffold({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.actions = const [],
    this.bottomBar,
    this.confirmClose,
    this.accent,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final List<Widget> children;
  final Widget? bottomBar;
  final bool Function()? confirmClose;

  /// Colour of the thin line under the app bar, e.g. the document type's.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final guard = confirmClose;
    final page = Scaffold(
        backgroundColor: context.isDark ? AppColors.canvasDark : AppColors.canvasLight,
        appBar: AppBar(
          leading: IconButton(
            key: const Key('form-close'),
            tooltip: 'Close',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.maybePop(context),
          ),
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800, fontSize: 18),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant),
                ),
            ],
          ),
          actions: [
            ...actions,
            const SizedBox(width: Space.xs),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(2),
            child: Container(height: 2, color: (accent ?? context.line).withValues(alpha: accent == null ? 1 : 0.7)),
          ),
        ),
        // As the scaffold's bottom bar, so messages show above it. The padding
        // lifts it over the on-screen keyboard.
        bottomNavigationBar: bottomBar == null
            ? null
            : Padding(
                padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
                child: bottomBar,
              ),
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(top: Space.sm, bottom: Space.xl),
            children: children,
          ),
        ),
      );
    return guard == null ? page : UnsavedGuard(isDirty: guard, child: page);
  }
}

/// A titled block of a phone form or detail screen: full-width surface
/// with hairlines between its rows.
class FormSection extends StatelessWidget {
  const FormSection({
    super.key,
    this.title,
    this.trailing,
    required this.children,
    this.padding = EdgeInsets.zero,
    this.dividers = true,
  });

  final String? title;

  /// E.g. a small toggle or "Edit" button on the title row.
  final Widget? trailing;
  final List<Widget> children;
  final EdgeInsets padding;
  final bool dividers;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0 && dividers) rows.add(Divider(height: 1, thickness: 0.8, indent: kPhonePad, color: context.line));
      rows.add(children[i]);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null || trailing != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(kPhonePad, Space.sm, Space.sm, Space.xs),
              child: SizedBox(
                height: 32,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title ?? '',
                        style: context.tt.labelSmall?.copyWith(
                          color: context.cs.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            ),
          Material(
            color: context.panel,
            shape: Border.symmetric(horizontal: BorderSide(color: context.line, width: 0.8)),
            child: Padding(
              padding: padding,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
            ),
          ),
        ],
      ),
    );
  }
}

/// A form row whose value is picked rather than typed (date, state,
/// account, party): label above the value, an icon on the right.
class FieldTile extends StatelessWidget {
  const FieldTile({
    super.key,
    required this.label,
    this.value,
    this.placeholder,
    this.onTap,
    this.icon = Icons.chevron_right_rounded,
    this.leading,
    this.caption,
    this.error,
    this.trailing,
  });

  final String label;
  final String? value;
  final String? placeholder;
  final VoidCallback? onTap;
  final IconData? icon;
  final Widget? leading;

  /// Small line under the value, e.g. "IGST applies".
  final String? caption;
  final String? error;

  /// Replaces [icon], e.g. a clear button.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final empty = value == null || value!.isEmpty;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kPhonePad, 8, Space.sm, 8),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: Space.md)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: context.tt.labelMedium?.copyWith(
                        color: error != null ? AppColors.negative : context.cs.onSurfaceVariant,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      empty ? (placeholder ?? 'Select') : value!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.bodyLarge?.copyWith(
                        fontSize: 15.5,
                        fontWeight: empty ? FontWeight.w400 : FontWeight.w600,
                        color: empty ? context.cs.onSurfaceVariant.withValues(alpha: 0.8) : null,
                      ),
                    ),
                    if (caption != null || error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          error ?? caption!,
                          style: context.tt.bodySmall?.copyWith(
                            color: error != null ? AppColors.negative : context.cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null)
                trailing!
              else if (icon != null)
                Padding(
                  padding: const EdgeInsets.all(Space.sm),
                  child: Icon(icon, size: 22, color: context.cs.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A typed form row: label above a borderless field, sized for thumbs.
class PhoneTextField extends StatelessWidget {
  const PhoneTextField({
    super.key,
    required this.label,
    this.controller,
    this.focusNode,
    this.hint,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.maxLines = 1,
    this.minLines,
    this.prefixText,
    this.suffix,
    this.textAlign = TextAlign.start,
    this.autofocus = false,
    this.readOnly = false,
    this.inputFormatters,
    this.fieldKey,
    this.error,
    this.textCapitalization = TextCapitalization.none,
  });

  final String label;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hint;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final int? maxLines;
  final int? minLines;
  final String? prefixText;
  final Widget? suffix;
  final TextAlign textAlign;
  final bool autofocus;
  final bool readOnly;
  final List<TextInputFormatter>? inputFormatters;

  /// Key for the inner [TextField], for tests.
  final Key? fieldKey;
  final String? error;
  final TextCapitalization textCapitalization;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(kPhonePad, 10, kPhonePad, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: context.tt.labelMedium?.copyWith(
            color: error != null ? AppColors.negative : context.cs.onSurfaceVariant,
            fontSize: 12.5,
          ),
        ),
        TextField(
          key: fieldKey,
          controller: controller,
          focusNode: focusNode,
          keyboardType: keyboardType,
          textInputAction: textInputAction ?? (maxLines == 1 ? TextInputAction.next : TextInputAction.newline),
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          maxLines: maxLines,
          minLines: minLines,
          textAlign: textAlign,
          autofocus: autofocus,
          readOnly: readOnly,
          inputFormatters: inputFormatters,
          textCapitalization: textCapitalization,
          style: context.tt.bodyLarge?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            hintText: hint,
            prefixText: prefixText,
            suffixIcon: suffix,
            isDense: true,
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            errorText: error,
          ),
        ),
      ],
    ),
  );
}

/// Amount keyboard for [PhoneTextField]: digits and one decimal point.
final amountFormatters = <TextInputFormatter>[FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];

/// On/off row with a title and an optional explanation.
class SwitchTile extends StatelessWidget {
  const SwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.switchKey,
  });
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Key? switchKey;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onChanged == null ? null : () => onChanged!(!value),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(kPhonePad, 6, Space.sm, 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: context.tt.bodyLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                  if (subtitle != null)
                    Text(subtitle!, style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
                ],
              ),
            ),
            Switch(key: switchKey, value: value, onChanged: onChanged),
          ],
        ),
      ),
    ),
  );
}

/// A line of a totals block: label left, amount right.
class AmountLine extends StatelessWidget {
  const AmountLine(this.label, this.value, {super.key, this.strong = false, this.color, this.trailing});
  final String label;
  final String value;
  final bool strong;
  final Color? color;

  /// Replaces the value text, e.g. a small field.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final base = strong
        ? context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800, fontSize: 17)
        : context.tt.bodyMedium?.copyWith(fontSize: 14.5);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: kPhonePad, vertical: strong ? 12 : 7),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: strong ? base : base?.copyWith(color: context.cs.onSurfaceVariant)),
          ),
          trailing ??
              Text(
                value,
                style: base?.copyWith(fontFeatures: tabular, color: color),
              ),
        ],
      ),
    );
  }
}

/// A button in a [PhoneActionBar].
class BarButton {
  const BarButton(this.label, this.onPressed, {this.icon, this.key});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Key? key;
}

/// Bottom bar of a phone form: an optional figure on the left (total and a
/// caption), an optional secondary button and the primary button. Place it
/// in [PhoneFormScaffold.bottomBar] so it stays above the keyboard.
class PhoneActionBar extends StatelessWidget {
  const PhoneActionBar({
    super.key,
    required this.primary,
    this.secondary,
    this.amount,
    this.caption,
    this.captionColor,
    this.busy = false,
    this.more,
  });

  final BarButton primary;
  final BarButton? secondary;

  /// Already formatted, e.g. `inr(total)`.
  final String? amount;
  final String? caption;
  final Color? captionColor;
  final bool busy;

  /// Extra actions in a ⋮ menu, e.g. "Save and new".
  final List<SheetAction>? more;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Container(
      decoration: BoxDecoration(
        color: context.panel,
        border: Border(top: BorderSide(color: context.line)),
        boxShadow: Elevations.e2(Theme.of(context).brightness),
      ),
      child: SafeArea(
        top: false,
        bottom: !keyboard,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kPhonePad, 10, Space.md, 10),
          child: Row(
            children: [
              if (amount != null)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (caption != null)
                        Text(
                          caption!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.tt.labelSmall?.copyWith(
                            color: captionColor ?? context.cs.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          amount!,
                          style: context.tt.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontSize: 20,
                            fontFeatures: tabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                const Spacer(),
              if (more != null && more!.isNotEmpty)
                IconButton(
                  key: const Key('bar-more'),
                  tooltip: 'More options',
                  onPressed: busy ? null : () => showActionSheet(context, actions: more!),
                  icon: const Icon(Icons.more_vert_rounded),
                ),
              if (secondary != null) ...[
                OutlinedButton(
                  key: secondary!.key,
                  onPressed: busy ? null : secondary!.onPressed,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, kTapTarget),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
                  ),
                  child: secondary!.icon == null
                      ? Text(secondary!.label)
                      : Tooltip(message: secondary!.label, child: Icon(secondary!.icon, size: 20)),
                ),
                const SizedBox(width: Space.sm),
              ],
              FilledButton.icon(
                key: primary.key,
                onPressed: busy ? null : primary.onPressed,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.brand,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(112, kTapTarget),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  textStyle: context.tt.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
                ),
                icon: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Icon(primary.icon ?? Icons.check_rounded, size: 20),
                label: Text(primary.label),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ detail

/// Row of the main actions under a detail screen's header: icon over a
/// short label, evenly spaced. Up to five; put the rest in the ⋮ menu.
class ActionStrip extends StatelessWidget {
  const ActionStrip({super.key, required this.actions});
  final List<SheetAction> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xs),
    child: Row(
      // Top-aligned so a label that wraps to two lines keeps its icon in line.
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final a in actions)
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(Radii.md),
              onTap: a.onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.sm),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: (a.color ?? context.cs.primary).withValues(alpha: context.isDark ? 0.2 : 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(a.icon, size: 21, color: a.color ?? context.cs.primary),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      a.label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      // Five across leaves too little room for larger text.
                      textScaler: actions.length > 4
                          ? MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1)
                          : null,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.labelMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Plus and minus buttons around a quantity.
class QtyStepper extends StatelessWidget {
  const QtyStepper({super.key, required this.label, required this.onMinus, required this.onPlus});
  final String label;
  final VoidCallback? onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(color: context.line),
      borderRadius: BorderRadius.circular(Radii.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _btn(context, Icons.remove_rounded, onMinus, 'Less'),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 20),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: context.tt.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular),
          ),
        ),
        _btn(context, Icons.add_rounded, onPlus, 'More'),
      ],
    ),
  );

  Widget _btn(BuildContext context, IconData icon, VoidCallback? onTap, String tip) => Tooltip(
    message: tip,
    child: InkResponse(
      onTap: onTap,
      radius: kTapTarget / 2,
      child: SizedBox(
        width: kTapTarget,
        height: kTapTarget,
        child: Icon(icon, size: 18, color: onTap == null ? context.cs.outline : context.cs.primary),
      ),
    ),
  );
}

/// The phone status colour for a document status (see the status colour
/// table in docs/MOBILE.md). A converted estimate or order is closed, so grey.
StatusTone toneFor(DocStatus s) => switch (s) {
      DocStatus.paid => StatusTone.success,
      DocStatus.partial => StatusTone.info,
      DocStatus.unpaid => StatusTone.warning,
      DocStatus.open => StatusTone.info,
      DocStatus.overdue => StatusTone.danger,
      DocStatus.converted ||
      DocStatus.cancelled ||
      DocStatus.deleted ||
      DocStatus.done => StatusTone.neutral,
    };

/// A navigation or settings row for phones: icon badge, title, optional
/// subtitle, and a chevron (or [trailing]). At least 56 high.
class MenuRow extends StatelessWidget {
  const MenuRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.color,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.chevron = true,
    this.subtitleLines = 1,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? color;

  /// Replaces the icon badge.
  final Widget? leading;

  /// Replaces the chevron, e.g. a button or a value.
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool chevron;
  final int subtitleLines;

  @override
  Widget build(BuildContext context) {
    final lead = leading ??
        (icon == null
            ? null
            : SizedBox(width: 28, child: Icon(icon!, size: 22, color: color ?? context.cs.onSurfaceVariant)));
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(kPhonePad, 8, Space.sm, 8),
            child: Row(children: [
              if (lead != null) ...[lead, const SizedBox(width: Space.md)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.bodyLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(subtitle!,
                            maxLines: subtitleLines,
                            overflow: TextOverflow.ellipsis,
                            style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant)),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: Space.sm), trailing!],
              if (trailing == null && chevron)
                Padding(
                  padding: const EdgeInsets.all(Space.xs),
                  child: Icon(Icons.chevron_right_rounded, size: 22, color: context.cs.onSurfaceVariant),
                )
              else if (trailing == null)
                const SizedBox(width: Space.sm),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A rounded card holding phone rows, with hairlines between them and an
/// optional heading row (title and a "See all" style action) above.
class PhoneCard extends StatelessWidget {
  const PhoneCard({super.key, this.title, this.action, this.onAction, required this.children, this.dividers = true});
  final String? title;
  final String? action;
  final VoidCallback? onAction;
  final List<Widget> children;
  final bool dividers;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0 && dividers) rows.add(Divider(height: 1, thickness: 0.8, indent: kPhonePad, color: context.line));
      rows.add(children[i]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (title != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xs, 0, 0, Space.xs),
          child: SizedBox(
            height: 40,
            child: Row(children: [
              Expanded(
                child: Text(title!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ),
              if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
            ]),
          ),
        ),
      Panel(
        padding: EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.lg),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
        ),
      ),
    ]);
  }
}
