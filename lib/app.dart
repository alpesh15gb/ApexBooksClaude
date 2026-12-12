import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'data/companies.dart';
import 'data/providers.dart';
import 'app/shell.dart';
import 'features/onboarding/business_form_screen.dart';
import 'ui/ui.dart';
import 'widgets/common.dart';

class ApexBooksApp extends ConsumerWidget {
  const ApexBooksApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(prefsProvider).value;
    final mode = switch (prefs?.themeMode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    return MaterialApp(
      title: 'ApexBooks',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: mode,
      home: const _RootGate(),
    );
  }
}

/// Shows business setup on first run (and for a newly added company), then
/// the main app.
class _RootGate extends ConsumerWidget {
  const _RootGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final business = ref.watch(businessProvider);
    final companies = ref.watch(companyManagerProvider);
    return AsyncBody(
      value: business,
      builder: (b) {
        if (companies != null) {
          // Keep the switcher's copy of the name and GSTIN current.
          WidgetsBinding.instance.addPostFrameCallback((_) => companies.syncProfile(b));
        }
        if (b.isSetUp) return const AppShell();
        final back = companies?.previous ??
            companies?.companies.where((c) => c.id != companies.current.id).firstOrNull;
        if (companies == null || back == null || companies.current.dbName == defaultCompanyDb) {
          return const BusinessFormScreen(onboarding: true);
        }
        // A company being added: offer a way back to the one that was open.
        return Stack(children: [
          const BusinessFormScreen(onboarding: true),
          Positioned(
            top: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(Space.sm),
                child: TextButton.icon(
                  key: const Key('cancel-new-company'),
                  onPressed: () => companies.discardUnsetUp(companies.current.id, backTo: back.id),
                  icon: const Icon(Icons.close_rounded),
                  label: Text('Back to ${back.displayName}', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
          ),
        ]);
      },
    );
  }
}
