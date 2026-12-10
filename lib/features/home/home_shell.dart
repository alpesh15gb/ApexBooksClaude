import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/txn_type.dart';
import '../../widgets/responsive.dart';
import '../items/item_list_screen.dart';
import '../nav.dart';
import '../parties/party_list_screen.dart';
import '../reports/reports_screen.dart';
import 'dashboard_screen.dart';
import 'more_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _Dest {
  const _Dest(this.icon, this.selected, this.label);
  final IconData icon;
  final IconData selected;
  final String label;
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _pages = [
    DashboardScreen(),
    PartyListScreen(),
    ItemListScreen(),
    ReportsScreen(),
    MoreScreen(),
  ];

  static const _dests = [
    _Dest(Icons.home_outlined, Icons.home, 'Home'),
    _Dest(Icons.people_outline, Icons.people, 'Parties'),
    _Dest(Icons.inventory_2_outlined, Icons.inventory_2, 'Items'),
    _Dest(Icons.bar_chart_outlined, Icons.bar_chart, 'Reports'),
    _Dest(Icons.menu, Icons.menu, 'More'),
  ];

  void _newSale() => openNewTxn(context, TxnType.saleInvoice);

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final body = IndexedStack(
      index: _index,
      children: [for (final p in _pages) WideFrame(maxWidth: 1200, child: p)],
    );
    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyN, control: true): _newSale,
      const SingleActivator(LogicalKeyboardKey.keyN, meta: true): _newSale,
      for (var i = 0; i < _dests.length; i++)
        SingleActivator(LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i), control: true): () =>
            setState(() => _index = i),
    };

    if (wide) {
      final extended = MediaQuery.sizeOf(context).width >= 1200;
      return CallbackShortcuts(
        bindings: shortcuts,
        child: Focus(
          autofocus: true,
          child: Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  extended: extended,
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: extended
                        ? FloatingActionButton.extended(
                            heroTag: 'new-sale',
                            tooltip: 'New sale (Ctrl+N)',
                            onPressed: _newSale,
                            icon: const Icon(Icons.add),
                            label: const Text('New Sale'),
                          )
                        : FloatingActionButton(
                            heroTag: 'new-sale',
                            tooltip: 'New sale (Ctrl+N)',
                            onPressed: _newSale,
                            child: const Icon(Icons.add),
                          ),
                  ),
                  destinations: [
                    for (final d in _dests)
                      NavigationRailDestination(
                          icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: Text(d.label)),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            ),
          ),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: shortcuts,
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: body,
          floatingActionButton: _index == 0
              ? FloatingActionButton.extended(
                  heroTag: 'new-sale',
                  onPressed: _newSale,
                  icon: const Icon(Icons.add),
                  label: const Text('New Sale'),
                )
              : null,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              for (final d in _dests)
                NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: d.label),
            ],
          ),
        ),
      ),
    );
  }
}
