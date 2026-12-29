import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/app_lock.dart';
import '../data/backup.dart' show themeKey;
import '../data/providers.dart';
import '../data/txn_type.dart';
import '../features/account/account_menu.dart';
import '../features/companies/company_switcher.dart';
import '../features/nav.dart';
import '../ui/ui.dart';
import '../widgets/responsive.dart';
import '../widgets/common.dart' show InitialsAvatar;
import 'command_palette.dart';
import 'sections.dart';

/// The app frame.
///
/// Desktop and tablets (width >= 840): a sidebar with search, Create and the
/// sections; each section has its own navigator, so screens opened from it
/// stay inside the content pane and keep their back stack when you switch.
///
/// Phones: a bottom bar with Home, Sales, a raised Create button, Parties
/// and More. Screens opened from a tab cover the bar.
///
/// When a desktop window gets narrower than that while a screen is open in a
/// section, the sections keep their navigators until those screens are
/// closed, so a half-filled form is not lost.
///
/// Shortcuts: Ctrl/Cmd K search, Ctrl/Cmd N new sale, Ctrl/Cmd 1-7 sections.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  late final _navKeys = ref.read(sectionNavigatorsProvider);
  late final _observers = {for (final s in AppSection.values) s: _RouteWatcher(_routesChanged)};
  final _built = <AppSection>{};

  static const _sidebarPref = 'ui.sidebar';

  /// The user's choice of sidebar or icon rail; null follows the width.
  bool? _sidebarOpen;

  @override
  void initState() {
    super.initState();
    _loadSidebar();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// The app-wide shortcuts. They don't depend on which control has the
  /// focus: after a click on plain page content nothing may have it.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    if (ref.read(appLockProvider)?.locked ?? false) return false;
    for (final s in _shortcuts.entries) {
      if (s.key.accepts(e, HardwareKeyboard.instance)) {
        s.value();
        return true;
      }
    }
    return false;
  }

  Future<void> _loadSidebar() async {
    final v = await ref.read(companyManagerProvider)?.devicePref(_sidebarPref);
    if (v != null && mounted && _sidebarOpen == null) setState(() => _sidebarOpen = v == 'open');
  }

  void _setSidebar(bool open) {
    setState(() => _sidebarOpen = open);
    ref.read(companyManagerProvider)?.setDevicePref(_sidebarPref, open ? 'open' : 'rail');
  }

  bool _hasOpenScreen(AppSection s) => _navKeys[s]?.currentState?.canPop() ?? false;

  /// What Back does depends on the open screens and, below the desktop
  /// width, so does what is showing.
  void _routesChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  /// Context to open new screens from: the current section's navigator on
  /// desktop, the shell itself on phones.
  BuildContext get _host {
    final s = ref.read(sectionProvider);
    return _navKeys[s]?.currentContext ?? context;
  }

  void _go(AppSection s) {
    final cur = ref.read(sectionProvider);
    if (cur == s) {
      // Tapping the current section again returns to its first screen.
      final nav = _navKeys[s]?.currentState;
      if (nav != null) popToFirst(nav);
    }
    ref.read(sectionProvider.notifier).go(s);
  }

  void _newSale() => openNewTxn(_host, TxnType.saleInvoice);
  void _search() => showCommandPalette(context, host: _host);
  void _create() => showCreateMenu(context, host: _host);

  Map<ShortcutActivator, VoidCallback> get _shortcuts {
    final order = AppSection.values.where((s) => s != AppSection.more).toList();
    return {
      for (final meta in [false, true]) ...{
        SingleActivator(LogicalKeyboardKey.keyK, control: !meta, meta: meta): _search,
        SingleActivator(LogicalKeyboardKey.keyN, control: !meta, meta: meta): _newSale,
        for (var i = 0; i < order.length && i < 9; i++)
          SingleActivator(LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i), control: !meta, meta: meta):
              () => _go(order[i]),
      },
      if (createShortcutsOn)
        for (final e in createShortcuts.entries)
          SingleActivator(e.value, alt: true): () => openNewTxn(_host, e.key),
    };
  }

  // The Semantics node keeps the section in one place in the accessibility
  // tree. Without it, opening a suggestion list regroups the tree around the
  // whole section; on the web that moves the browser's text box, which then
  // loses the keyboard focus while the user is typing.
  //
  // Each section has its own messenger, so messages show on the open screen,
  // above its Save bar instead of over it.
  Widget _sectionNavigator(AppSection s) => Semantics(
        container: true,
        explicitChildNodes: true,
        child: ScaffoldMessenger(child: Navigator(
          key: _navKeys[s],
          observers: [_observers[s]!],
          onGenerateRoute: (_) => PageRouteBuilder(
            pageBuilder: (_, _, _) => s.build(),
            transitionDuration: Duration.zero,
          ),
        )),
      );

  @override
  Widget build(BuildContext context) {
    final section = ref.watch(sectionProvider);
    final wide = isWide(context);

    if (wide || AppSection.values.any(_hasOpenScreen)) {
      final current = wide && section == AppSection.more ? AppSection.home : section;
      _built.add(current);
      const order = AppSection.values;
      final covered = _hasOpenScreen(current);
      final frame = Focus(
          autofocus: true,
          child: Scaffold(
            body: Row(children: [
              if (wide) _Sidebar(
                key: const Key('sidebar'),
                current: current,
                extended: _sidebarOpen ?? MediaQuery.sizeOf(context).width >= 1200,
                onToggle: _setSidebar,
                onSelect: _go,
                onSearch: _search,
                onCreate: _create,
                onAdd: (s, open) {
                  ref.read(sectionProvider.notifier).go(s);
                  // The section may be built for the first time.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) open(_host);
                  });
                },
              ),
              Expanded(
                key: const ValueKey('sections'),
                child: IndexedStack(
                  index: order.indexOf(current),
                  children: [
                    for (final s in order)
                      _built.contains(s)
                          ? HeroMode(enabled: s == current, child: _sectionNavigator(s))
                          : const SizedBox.shrink(),
                  ],
                ),
              ),
            ]),
            bottomNavigationBar: wide || covered
                ? null
                : _BottomBar(
                    key: const Key('bottom-bar'),
                    current: AppSection.mobileTabs.contains(current) ? current : AppSection.more,
                    onSelect: _go,
                    onCreate: _create,
                  ),
          ),
      );
      return PopScope(
        canPop: !covered,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _navKeys[current]?.currentState?.maybePop();
        },
        child: frame,
      );
    }

    final tabs = AppSection.mobileTabs;
    final current = tabs.contains(section) ? section : AppSection.home;
    _built.add(current);
    // Android back on a tab other than Home goes to Home first, then leaves.
    return PopScope(
      canPop: current == AppSection.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(AppSection.home);
      },
      child: Focus(
          autofocus: true,
          child: Scaffold(
            extendBody: false,
            body: IndexedStack(
              index: tabs.indexOf(current),
              children: [for (final s in tabs) _built.contains(s) ? s.build() : const SizedBox.shrink()],
            ),
            bottomNavigationBar: _BottomBar(
              key: const Key('bottom-bar'),
              current: current,
              onSelect: _go,
              onCreate: _create,
            ),
          ),
      ),
    );
  }
}

/// Tells the shell when a section opens or closes a screen.
class _RouteWatcher extends NavigatorObserver {
  _RouteWatcher(this.onChange);
  final VoidCallback onChange;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => onChange();
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => onChange();
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => onChange();
}

// ---------------------------------------------------------------- sidebar

/// Tooltip for the icon rail: to the right of the icon, where it covers
/// nothing else in the rail.
class _RailTooltip extends StatelessWidget {
  const _RailTooltip({required this.message, required this.child});
  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: message,
        excludeFromSemantics: true,
        positionDelegate: (c) => Offset(
          c.target.dx + c.targetSize.width / 2 + Space.sm,
          (c.target.dy - c.tooltipSize.height / 2).clamp(0.0, c.overlaySize.height - c.tooltipSize.height),
        ),
        child: child,
      );
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    super.key,
    required this.current,
    required this.extended,
    required this.onToggle,
    required this.onSelect,
    required this.onSearch,
    required this.onCreate,
    required this.onAdd,
  });

  final AppSection current;
  final bool extended;

  /// Goes to a section and opens a new entry there.
  final void Function(AppSection s, Future<Object?> Function(BuildContext) open) onAdd;

  /// Opens the sidebar (true) or folds it to an icon rail (false).
  final ValueChanged<bool> onToggle;
  final ValueChanged<AppSection> onSelect;
  final VoidCallback onSearch;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final business = ref.watch(businessProvider).value;
    final prefs = ref.watch(prefsProvider).value;
    final dark = context.isDark;
    final w = extended ? 248.0 : 80.0;
    // Laptops at 768 px high: tighter rows, so every section stays in view.
    final short = MediaQuery.sizeOf(context).height < 860;

    // What the + beside a section starts. Opens in that section.
    (String, Future<Object?> Function(BuildContext))? starts(AppSection s) => switch (s) {
          AppSection.sales => ('New sale', (c) => openNewTxn(c, TxnType.saleInvoice)),
          AppSection.purchases => ('New purchase', (c) => openNewTxn(c, TxnType.purchaseBill)),
          AppSection.parties => ('New party', (c) => openNewParty(c)),
          AppSection.items => ('New item', (c) => openNewItem(c)),
          _ => null,
        };

    Widget item(AppSection s) => _NavItem(
          add: extended ? starts(s)?.$1 : null,
          onAdd: () => onAdd(s, starts(s)!.$2),
          section: s,
          selected: s == current,
          extended: extended,
          short: short,
          onTap: () => onSelect(s),
        );

    return AnimatedContainer(
      duration: Motion.medium,
      curve: Motion.curve,
      width: w,
      decoration: BoxDecoration(
        color: context.panel,
        border: Border(right: BorderSide(color: context.line)),
      ),
      // Laid out at its final width while the sidebar slides open or shut.
      child: ClipRect(child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: w - 1,
        maxWidth: w - 1,
        child: SafeArea(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: EdgeInsets.fromLTRB(extended ? Space.lg : Space.md, Space.lg, Space.md, Space.md),
            child: Row(children: [
              const AppLogo(size: 36),
              if (extended) ...[
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('ApexBooks', style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  ]),
                ),
                IconButton(
                  key: const Key('sidebar-toggle'),
                  tooltip: 'Collapse sidebar',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onToggle(false),
                  icon: const Icon(Icons.keyboard_double_arrow_left_rounded, size: 20),
                ),
              ],
            ]),
          ),
          if (!extended)
            Center(
              child: _RailTooltip(
                message: 'Expand sidebar',
                child: IconButton(
                  key: const Key('sidebar-toggle'),
                  constraints: BoxConstraints.tightFor(width: _touch ? 48 : 36, height: _touch ? 48 : 28),
                  padding: EdgeInsets.zero,
                  style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  onPressed: () => onToggle(true),
                  icon: const Icon(Icons.keyboard_double_arrow_right_rounded, size: 20, semanticLabel: 'Expand sidebar'),
                ),
              ),
            ),
          if ((business?.name ?? '').isNotEmpty) _CompanyRow(name: business!.name, extended: extended),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xs),
            child: extended
                ? _SearchButton(onTap: onSearch)
                : _RailTooltip(
                    message: 'Search (${shortcutLabel('K')})',
                    child: IconButton.outlined(
                        onPressed: onSearch, icon: const Icon(Icons.search_rounded, semanticLabel: 'Search')),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, Space.sm),
            child: extended
                ? GradientButton(label: 'Create', icon: Icons.add_rounded, onPressed: onCreate, height: 46)
                : _RailTooltip(
                    message: 'Create',
                    child: Semantics(
                      button: true,
                      label: 'Create',
                      child: SizedBox(
                        height: 48,
                        child: GradientButton(label: '', icon: Icons.add_rounded, onPressed: onCreate, height: 48),
                      ),
                    ),
                  ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: Space.md),
              children: [
                for (final (title, sections) in AppSection.sidebarGroups) ...[
                  if (title != null && extended)
                    Padding(
                      padding: EdgeInsets.fromLTRB(Space.md, short ? Space.sm : Space.lg, 0, short ? 0 : Space.xs),
                      child: Text(title,
                          style: context.tt.labelSmall
                              ?.copyWith(color: context.cs.onSurfaceVariant)),
                    )
                  else if (title != null)
                    const Padding(padding: EdgeInsets.symmetric(vertical: 3), child: Divider()),
                  for (final s in sections) item(s),
                ],
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: Space.md, vertical: short ? Space.xs : Space.md),
            child: Column(children: [
              AccountSidebarButton(extended: extended),
              SizedBox(height: short ? Space.xs : Space.sm),
              item(AppSection.settings),
              SizedBox(height: short ? 0 : Space.xs),
              _NavButton(
                icon: dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                label: dark ? 'Light mode' : 'Dark mode',
                extended: extended,
                short: short,
                onTap: () => ref
                    .read(deviceSettingsProvider.notifier)
                    .set(themeKey, dark ? 'light' : 'dark'),
                trailing: prefs?.themeMode == 'system' ? 'Auto' : null,
              ),
            ]),
          ),
        ])),
      )),
    );
  }
}

/// The open company, under the app's name. Tapping it opens the list of
/// companies.
class _CompanyRow extends ConsumerWidget {
  const _CompanyRow({required this.name, required this.extended});
  final String name;
  final bool extended;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canSwitch = ref.watch(companyManagerProvider) != null;
    final avatar = InitialsAvatar(name, radius: 15);
    final row = Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: const Key('sidebar-company'),
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: canSwitch ? () => showCompanySwitcher(context, ref) : null,
        child: SizedBox(
          height: 48,
          child: extended
              ? Row(children: [
                  const SizedBox(width: Space.sm),
                  avatar,
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  if (canSwitch) Icon(Icons.unfold_more_rounded, size: 18, color: context.cs.onSurfaceVariant),
                  const SizedBox(width: Space.sm),
                ])
              : Center(child: avatar),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.md),
      child: Semantics(
        container: true,
        button: canSwitch,
        label: canSwitch ? 'Switch company' : null,
        child: extended ? row : _RailTooltip(message: canSwitch ? '$name. Switch company' : name, child: row),
      ),
    );
  }
}

/// Sidebar rows are tapped with a finger on tablets, so they are taller there.
bool get _touch =>
    defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

class _NavItem extends StatelessWidget {
  const _NavItem(
      {required this.section, required this.selected, required this.extended, required this.onTap, this.short = false,
      this.add, this.onAdd});

  /// Label of the + at the end of the row, null for none.
  final String? add;
  final VoidCallback? onAdd;
  final bool short;
  final AppSection section;
  final bool selected;
  final bool extended;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _NavButton(
        icon: selected ? section.selectedIcon : section.icon,
        label: section.label,
        selected: selected,
        extended: extended,
        short: short,
        onTap: onTap,
        add: add,
        onAdd: onAdd,
      );
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.label,
    required this.extended,
    required this.onTap,
    this.selected = false,
    this.trailing,
    this.short = false,
    this.add,
    this.onAdd,
  });

  final String? add;
  final VoidCallback? onAdd;

  final bool short;

  final IconData icon;
  final String label;
  final bool extended;
  final bool selected;
  final VoidCallback onTap;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? context.cs.primary : context.cs.onSurfaceVariant;
    final tile = AnimatedContainer(
      duration: Motion.fast,
      margin: EdgeInsets.symmetric(vertical: extended && !short ? 2 : 1),
      decoration: BoxDecoration(
        color: selected ? context.cs.primaryContainer.withValues(alpha: context.isDark ? 0.6 : 0.8) : null,
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.md),
          onTap: onTap,
          child: SizedBox(
            height: _touch ? 48 : (extended && !short ? 44 : 38),
            child: Row(
              mainAxisAlignment: extended ? MainAxisAlignment.start : MainAxisAlignment.center,
              children: [
                if (extended) const SizedBox(width: Space.md),
                Icon(icon, size: 21, color: fg),
                if (extended) ...[
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Text(label,
                        style: context.tt.labelLarge?.copyWith(
                          color: selected ? context.cs.onSurface : context.cs.onSurfaceVariant,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        )),
                  ),
                  if (trailing != null)
                    Padding(
                      padding: const EdgeInsets.only(right: Space.md),
                      child: Text(trailing!, style: context.tt.labelSmall?.copyWith(color: context.cs.onSurfaceVariant)),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    final button = Semantics(
      container: true,
      button: true,
      selected: selected,
      label: extended ? null : label,
      child: extended ? tile : _RailTooltip(message: label, child: tile),
    );
    if (add == null) return button;
    return Stack(alignment: Alignment.centerRight, children: [
      button,
      Padding(
        padding: const EdgeInsets.only(right: 4),
        child: IconButton(
          key: Key('nav-add-$label'),
          tooltip: add,
          visualDensity: VisualDensity.compact,
          onPressed: onAdd,
          icon: Icon(Icons.add_rounded, size: 18, color: fg),
        ),
      ),
    ]);
  }
}

class _SearchButton extends StatelessWidget {
  const _SearchButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: context.cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(Radii.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.md),
          onTap: onTap,
          child: Container(
            height: _touch ? 48 : 42,
            padding: const EdgeInsets.symmetric(horizontal: Space.md),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.md),
              border: Border.all(color: context.line),
            ),
            child: Row(children: [
              Icon(Icons.search_rounded, size: 19, color: context.cs.onSurfaceVariant),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text('Search or jump to',
                    style: context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
              ),
              KbdHint(shortcutLabel('K')),
            ]),
          ),
        ),
      );
}

// ------------------------------------------------------------- bottom bar

class _BottomBar extends StatelessWidget {
  const _BottomBar({super.key, required this.current, required this.onSelect, required this.onCreate});
  final AppSection current;
  final ValueChanged<AppSection> onSelect;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final tabs = AppSection.mobileTabs;
    Widget tab(AppSection s) {
      final sel = s == current;
      return Expanded(
        child: InkResponse(
          onTap: () => onSelect(s),
          radius: 36,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedContainer(
              duration: Motion.fast,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: sel ? context.cs.primaryContainer : Colors.transparent,
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
              child: Icon(sel ? s.selectedIcon : s.icon,
                  size: 22, color: sel ? context.cs.primary : context.cs.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Text(s.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.tt.labelSmall?.copyWith(
                  color: sel ? context.cs.onSurface : context.cs.onSurfaceVariant,
                  fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                )),
          ]),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: context.panel,
        border: Border(top: BorderSide(color: context.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: Row(children: [
            tab(tabs[0]),
            tab(tabs[1]),
            Expanded(
              child: Center(
                child: Semantics(
                  button: true,
                  label: 'Create',
                  child: Pressable(
                    onTap: onCreate,
                    scale: 0.92,
                    child: Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        gradient: AppGradients.brand,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: Elevations.glow(AppColors.brand),
                      ),
                      child: const Icon(Icons.add_rounded, color: Colors.white, size: 30),
                    ),
                  ),
                ),
              ),
            ),
            tab(tabs[2]),
            tab(tabs[3]),
          ]),
        ),
      ),
    );
  }
}

/// The ApexBooks mark: a gradient tile with an upward "A" stroke.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 40});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: AppGradients.brand,
          borderRadius: BorderRadius.circular(size * 0.3),
          boxShadow: Elevations.glow(AppColors.brand),
        ),
        child: CustomPaint(painter: _LogoPainter()),
      );
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = s.width * 0.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(s.width * 0.26, s.height * 0.74)
      ..lineTo(s.width * 0.5, s.height * 0.26)
      ..lineTo(s.width * 0.74, s.height * 0.74);
    canvas.drawPath(path, p);
    canvas.drawLine(Offset(s.width * 0.36, s.height * 0.56), Offset(s.width * 0.64, s.height * 0.56),
        p..strokeWidth = s.width * 0.08);
    canvas.drawCircle(Offset(s.width * 0.5, s.height * 0.26), s.width * 0.07, Paint()..color = const Color(0xFF5EEAD4));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
