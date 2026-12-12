import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../data/companies.dart';
import '../data/db.dart';
import '../data/providers.dart';

/// Loads the list of companies, opens the current company's books and runs
/// the app on them.
///
/// The app's providers live in a scope keyed by the company, so switching
/// company throws away every cached list, report and open screen and starts
/// fresh on the other company's database.
class CompanyHost extends StatefulWidget {
  const CompanyHost({super.key, this.store, this.openDb});

  /// Defaults to the on-device list ([DriftCompanyStore]).
  final CompanyStore? store;

  /// Defaults to [AppDatabase.open] with the company's database name.
  final CompanyDbOpener? openDb;

  @override
  State<CompanyHost> createState() => _CompanyHostState();
}

class _CompanyHostState extends State<CompanyHost> {
  CompanyManager? _manager;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final open = widget.openDb ?? (Company c) => AppDatabase.open(name: c.dbName);
    CompanyManager manager;
    try {
      manager = await CompanyManager.load(widget.store ?? DriftCompanyStore.open(), open);
    } catch (e) {
      // The books matter more than the list: if the list can't be read,
      // open the original books on their own.
      debugPrint('Could not load companies: $e');
      manager = await CompanyManager.load(MemoryCompanyStore(), open);
    }
    if (!mounted) {
      manager.dispose();
      return;
    }
    setState(() => _manager = manager);
  }

  @override
  void dispose() {
    _manager?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final manager = _manager;
    if (manager == null) return const ColoredBox(color: Color(0xFFF6F7FB));
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) => ProviderScope(
        key: ValueKey('company-${manager.current.id}'),
        overrides: [
          databaseProvider.overrideWithValue(manager.db),
          companyManagerProvider.overrideWithValue(manager),
        ],
        child: const ApexBooksApp(),
      ),
    );
  }
}
