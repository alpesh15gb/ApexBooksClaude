import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../widgets/responsive.dart';
import 'charts.dart';
import 'motion.dart';
import 'surfaces.dart';

/// Standard page layout: a large title header that collapses on scroll,
/// optional actions, an optional sticky toolbar (search, filters) and a
/// body made of slivers or a plain list of widgets.
///
/// On wide windows the content is centred with [maxWidth].
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.toolbar,
    this.toolbarHeight = 64,
    this.children,
    this.slivers,
    this.floatingActionButton,
    this.bottomBar,
    this.maxWidth = 1120,
    this.leading,
    this.onRefresh,
    this.padding = const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.xxxl + 40),
  }) : assert(children != null || slivers != null);

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// Sticky area under the header, e.g. a SearchPill and FilterChipBar.
  final Widget? toolbar;
  final double toolbarHeight;
  final List<Widget>? children;
  final List<Widget>? slivers;
  final Widget? floatingActionButton;
  final Widget? bottomBar;
  final double maxWidth;
  final Widget? leading;
  final Future<void> Function()? onRefresh;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final canPop = Navigator.of(context).canPop();
    final content = <Widget>[
      if (wide)
        SliverAppBar(
          pinned: true,
          floating: false,
          // On a laptop screen the room goes to the list, not the title.
          expandedHeight: MediaQuery.sizeOf(context).height < 860 ? null : (subtitle == null ? 104 : 120),
          leading: leading,
          automaticallyImplyLeading: canPop,
          actions: [...actions, const SizedBox(width: Space.sm)],
          flexibleSpace: _CollapsingTitle(title: title, subtitle: subtitle, indent: canPop || leading != null),
        )
      else
        // Phones: a compact standard bar, so the list starts near the top.
        SliverAppBar(
          pinned: true,
          leading: leading,
          automaticallyImplyLeading: canPop,
          titleSpacing: canPop || leading != null ? 0 : Space.lg,
          actions: [...actions, const SizedBox(width: Space.xs)],
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, fontSize: 20, letterSpacing: -0.3)),
            if (subtitle != null)
              Text(subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.bodySmall?.copyWith(color: context.cs.onSurfaceVariant, fontSize: 12)),
          ]),
        ),
      if (toolbar != null)
        SliverPersistentHeader(
          pinned: true,
          delegate: _ToolbarDelegate(toolbar!, toolbarHeight, Theme.of(context).scaffoldBackgroundColor),
        ),
      if (children != null)
        SliverPadding(
          padding: padding,
          sliver: SliverList.list(children: children!),
        ),
      ...?slivers,
    ];

    Widget scroll = CustomScrollView(slivers: content);
    if (onRefresh != null) scroll = RefreshIndicator(onRefresh: onRefresh!, child: scroll);
    if (wide) {
      scroll = Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: scroll),
      );
    }
    return Scaffold(
      body: scroll,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomBar,
    );
  }
}

class _CollapsingTitle extends StatelessWidget {
  const _CollapsingTitle({required this.title, this.subtitle, required this.indent});
  final String title;
  final String? subtitle;
  final bool indent;

  @override
  Widget build(BuildContext context) {
    final settings = context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final min = (settings?.minExtent ?? kToolbarHeight);
    final max = (settings?.maxExtent ?? 104);
    final cur = settings?.currentExtent ?? max;
    final t = max <= min ? 0.0 : ((cur - min) / (max - min)).clamp(0.0, 1.0);
    final size = (max <= min ? 21 : 17) + 11 * t;
    final left = Space.lg + (indent ? 40 * (1 - t) : 0);
    return SizedBox.expand(
        child: Stack(children: [
      Positioned(
        left: left,
        right: 120 * (1 - t) + Space.lg,
        bottom: subtitle == null ? 14 + 4 * t : 12 + 4 * t,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.headlineLarge?.copyWith(fontSize: size, letterSpacing: -0.4 - 0.4 * t)),
            if (subtitle != null && t > 0.4)
              Opacity(
                opacity: ((t - 0.4) / 0.6).clamp(0, 1),
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
                ),
              ),
          ],
        ),
      ),
    ]));
  }
}

class _ToolbarDelegate extends SliverPersistentHeaderDelegate {
  _ToolbarDelegate(this.child, this.height, this.bg);
  final Widget child;
  final double height;
  final Color bg;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => Container(
        color: bg,
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
        alignment: Alignment.centerLeft,
        child: child,
      );

  @override
  bool shouldRebuild(covariant _ToolbarDelegate old) =>
      old.child != child || old.height != height || old.bg != bg;
}

/// Rounded search field.
class SearchPill extends StatelessWidget {
  const SearchPill({
    super.key,
    required this.hint,
    this.onChanged,
    this.controller,
    this.autofocus = false,
    this.trailing,
    this.onTap,
    this.readOnly = false,
    this.onSubmitted,
    this.focusNode,
  });

  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;
  final TextEditingController? controller;
  final bool autofocus;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(Radii.pill);
    OutlineInputBorder b(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: c, width: w));
    return TextField(
      controller: controller,
      autofocus: autofocus,
      readOnly: readOnly,
      onTap: onTap,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      focusNode: focusNode,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search_rounded, size: 21),
        suffixIcon: trailing,
        filled: true,
        fillColor: context.panel,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: b(context.line),
        enabledBorder: b(context.line),
        focusedBorder: b(context.cs.primary, 1.6),
      ),
    );
  }
}

/// Small rounded button for a shortcut or suggestion. A button to assistive
/// technology too; Material's chips announce themselves as checkboxes on the web.
class ActionPill extends StatelessWidget {
  const ActionPill({super.key, required this.label, required this.onPressed, this.icon});
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final style = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      backgroundColor: context.panel,
      textStyle: context.tt.labelMedium,
      side: BorderSide(color: context.line),
      shape: const StadiumBorder(),
    );
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    return icon == null
        ? OutlinedButton(style: style, onPressed: onPressed, child: text)
        : OutlinedButton.icon(style: style, onPressed: onPressed, icon: Icon(icon, size: 18), label: text);
  }
}

/// One option of a [FilterChipBar].
class FilterOption<T> {
  const FilterOption(this.value, this.label, {this.count, this.icon});
  final T value;
  final String label;
  final int? count;
  final IconData? icon;
}

/// Horizontally scrolling single-select chips ("All", "Unpaid", ...).
class FilterChipBar<T> extends StatelessWidget {
  const FilterChipBar({super.key, required this.options, required this.selected, required this.onSelected});
  final List<FilterOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 38,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: options.length,
          separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
          itemBuilder: (context, i) {
            final o = options[i];
            final sel = o.value == selected;
            return Semantics(
              button: true,
              selected: sel,
              child: AnimatedContainer(
              duration: Motion.fast,
              decoration: BoxDecoration(
                color: sel ? context.cs.onSurface : context.panel,
                borderRadius: BorderRadius.circular(Radii.pill),
                border: Border.all(color: sel ? context.cs.onSurface : context.line),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(Radii.pill),
                  onTap: () => onSelected(o.value),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (o.icon != null) ...[
                        Icon(o.icon, size: 16, color: sel ? context.panel : context.cs.onSurfaceVariant),
                        const SizedBox(width: 6),
                      ],
                      Text(o.label,
                          style: context.tt.labelMedium
                              ?.copyWith(color: sel ? context.panel : context.cs.onSurface)),
                      if (o.count != null) ...[
                        const SizedBox(width: 6),
                        Text('${o.count}',
                            style: context.tt.labelSmall?.copyWith(
                                color: sel
                                    ? context.panel.withValues(alpha: 0.7)
                                    : context.cs.onSurfaceVariant)),
                      ],
                    ]),
                  ),
                ),
              ),
            ));
          },
        ),
      );
}

/// Key figure card: label, big amount, optional icon, change and sparkline.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.color,
    this.caption,
    this.delta,
    this.goodWhenUp = true,
    this.trend,
    this.onTap,
    this.animateValue,
    this.formatValue,
  });

  final String label;

  /// Formatted amount (e.g. inr(x)).
  final String value;
  final IconData? icon;
  final Color? color;
  final String? caption;
  final double? delta;
  final bool goodWhenUp;
  final List<double>? trend;
  final VoidCallback? onTap;

  /// When set with [formatValue], the amount counts up on first show.
  final double? animateValue;
  final String Function(double)? formatValue;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.cs.primary;
    Widget money(String s) => MoneyText(s, size: 22, color: context.cs.onSurface);
    return Pressable(
      onTap: onTap,
      child: Panel(
        onTap: onTap,
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [
              if (icon != null) ...[Icon(icon!, color: c, size: 18), const SizedBox(width: 8)],
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.labelMedium?.copyWith(color: context.cs.onSurfaceVariant)),
              ),
            ]),
            const SizedBox(height: Space.md),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: animateValue != null && formatValue != null
                    ? AnimatedNumber(
                        value: animateValue!, format: formatValue!, builder: (_, s) => money(s))
                    : money(value),
              ),
              if (trend != null && trend!.length > 1) Sparkline(values: trend!, color: c, width: 72, height: 30),
            ]),
            // The change sits with the caption so the label keeps its full width.
            if (caption != null || delta != null) ...[
              const SizedBox(height: 4),
              Row(children: [
                Expanded(
                  child: Text(caption ?? '',
                      style: context.tt.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                if (delta != null) ...[const SizedBox(width: 6), DeltaChip(delta, goodWhenUp: goodWhenUp)],
              ]),
            ],
          ],
        ),
      ),
    );
  }
}

/// Modern list row: leading visual, title / subtitle, trailing amount area.
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleLines = 1,
    this.leading,
    this.trailing,
    this.trailingSub,
    this.onTap,
    this.onLongPress,
    this.dense = false,
    this.badge,
  });

  final String title;
  final String? subtitle;
  final int subtitleLines;
  final Widget? leading;

  /// Usually an amount; rendered bold and tabular when a String.
  final Object? trailing;
  final Widget? trailingSub;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool dense;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final tr = trailing;
    // Own transparent Material so the ripple shows inside decorated panels.
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(Radii.md),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: Space.md, vertical: dense ? 8 : 12),
        child: Row(children: [
          if (leading != null) ...[leading!, const SizedBox(width: Space.md)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.titleSmall?.copyWith(fontSize: 14.5)),
                ),
                if (badge != null) ...[const SizedBox(width: 6), badge!],
              ]),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(subtitle!, maxLines: subtitleLines, overflow: TextOverflow.ellipsis, style: context.tt.bodySmall),
                ),
            ]),
          ),
          if (tr != null || trailingSub != null) ...[
            const SizedBox(width: Space.sm),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (tr is String)
                Text(tr,
                    style: context.tt.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular, fontSize: 14.5))
              else if (tr is Widget)
                tr,
              if (trailingSub != null) Padding(padding: const EdgeInsets.only(top: 3), child: trailingSub),
            ]),
          ],
        ]),
      ),
      ),
    );
  }
}

/// Illustrated empty state: layered rings behind an icon, title, message
/// and an optional call to action.
class EmptyIllustration extends StatelessWidget {
  const EmptyIllustration({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.color,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.cs.primary;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.xxl),
        child: FadeSlideIn(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox.square(
                dimension: 132,
                child: Stack(alignment: Alignment.center, children: [
                  for (final (s, a) in [(132.0, 0.05), (100.0, 0.08), (70.0, 0.0)])
                    Container(
                      width: s,
                      height: s,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.withValues(alpha: a),
                        gradient: a == 0 ? AppGradients.tint(c) : null,
                        boxShadow: a == 0 ? Elevations.glow(c) : null,
                      ),
                    ),
                  Icon(icon, color: Colors.white, size: 32),
                  Positioned(top: 18, right: 22, child: _dot(c, 10)),
                  Positioned(bottom: 22, left: 16, child: _dot(AppColors.accent, 8)),
                  Positioned(top: 34, left: 10, child: _dot(AppColors.warning, 6)),
                ]),
              ),
              const SizedBox(height: Space.xl),
              Text(title, textAlign: TextAlign.center, style: context.tt.titleLarge),
              if (message != null) ...[
                const SizedBox(height: Space.sm),
                Text(message!,
                    textAlign: TextAlign.center,
                    style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
              ],
              if (action != null) ...[const SizedBox(height: Space.xl), action!],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _dot(Color c, double s) =>
      Container(width: s, height: s, decoration: BoxDecoration(color: c, shape: BoxShape.circle));
}

/// Grid of quick actions: icon tiles with a label.
class ActionTile extends StatelessWidget {
  const ActionTile({super.key, required this.icon, required this.label, required this.onTap, this.color});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Panel(
          onTap: onTap,
          elevated: false,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            IconBadge(icon, color: color, size: 42),
            const SizedBox(height: 8),
            // Shrinks rather than breaking a word when the tile is narrow or
            // the text is large.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label,
                  maxLines: 1,
                  style: context.tt.labelMedium?.copyWith(height: 1.2)),
            ),
          ]),
        ),
      );
}

/// Responsive grid that picks a column count from the available width.
class AutoGrid extends StatelessWidget {
  const AutoGrid({
    super.key,
    required this.children,
    this.minItemWidth = 160,
    this.spacing = Space.md,
    this.maxColumns = 6,
    this.pairs = false,
  });

  final List<Widget> children;
  final double minItemWidth;
  final double spacing;
  final int maxColumns;

  /// Four cards make two rows of two, not three and one left over.
  final bool pairs;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        var cols = ((c.maxWidth + spacing) / (minItemWidth + spacing)).floor().clamp(1, maxColumns);
        if (pairs && cols == 3) cols = 2;
        final w = (c.maxWidth - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [for (final ch in children) SizedBox(width: w, child: ch)],
        );
      });
}

/// The panels of a form: one column, or two side by side where there is room.
/// Tab goes down the left column first.
class FormColumns extends StatelessWidget {
  const FormColumns({super.key, required this.top, required this.left, required this.right, required this.padding});
  final Widget top;
  final List<Widget> left;
  final List<Widget> right;
  final EdgeInsets padding;

  static List<Widget> _spaced(List<Widget> xs) => [
        for (final (i, x) in xs.indexed) ...[if (i > 0) const SizedBox(height: Space.lg), x],
      ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < 860) {
          return ListView(padding: padding, children: _spaced([top, ...left, ...right]));
        }
        Widget column(List<Widget> xs) => Expanded(
              child: FocusTraversalGroup(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _spaced(xs)),
              ),
            );
        return ListView(padding: padding, children: [
          top,
          const SizedBox(height: Space.lg),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            column(left),
            const SizedBox(width: Space.lg),
            column(right),
          ]),
        ]);
      });
}

/// Bottom bar that holds a total and a primary action, used by forms.
class StickyActionBar extends StatelessWidget {
  const StickyActionBar({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: context.panel,
          border: Border(top: BorderSide(color: context.line)),
          boxShadow: Elevations.e2(Theme.of(context).brightness),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.md),
            child: child,
          ),
        ),
      );
}
