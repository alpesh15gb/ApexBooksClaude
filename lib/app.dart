import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'data/companies.dart';
import 'data/providers.dart';
import 'data/sync/sync_service.dart';
import 'app/shell.dart';
import 'features/account/sign_in_screen.dart';
import 'features/account/sync_banner.dart';
import 'features/onboarding/business_form_screen.dart';
import 'ui/ui.dart';
import 'widgets/common.dart';

class ApexBooksApp extends ConsumerStatefulWidget {
  const ApexBooksApp({super.key});

  @override
  ConsumerState<ApexBooksApp> createState() => _ApexBooksAppState();
}

class _ApexBooksAppState extends ConsumerState<ApexBooksApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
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
      navigatorKey: _navigatorKey,
      builder: (context, child) => SyncBanner(navigatorKey: _navigatorKey, child: child ?? const SizedBox()),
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
        final back = companies?.previous ?? companies?.companies.where((c) => c.id != companies.current.id).firstOrNull;
        if (companies == null || back == null || companies.current.dbName == defaultCompanyDb) {
          return const _SetupWithSignIn();
        }
        // A company being added: offer a way back to the one that was open.
        return Stack(
          children: [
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
          ],
        );
      },
    );
  }
}

/// First-run setup, with a way in for people who already have an account,
/// so a new browser or device can open the same books instead of starting
/// over.
class _SetupWithSignIn extends ConsumerWidget {
  const _SetupWithSignIn();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncServiceProvider);
    if (sync == null) return const BusinessFormScreen(onboarding: true);
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) => Stack(
        children: [
          const BusinessFormScreen(onboarding: true),
          Positioned(
            top: 0,
            right: 0,
            child: SafeArea(
              child: Material(
                type: MaterialType.transparency,
                child: Padding(
                  padding: const EdgeInsets.all(Space.sm),
                  child: sync.signedIn
                      ? Chip(
                          key: const Key('setup-signed-in'),
                          avatar: Icon(
                            sync.state == SyncState.syncing ? Icons.sync_rounded : Icons.cloud_done_rounded,
                            size: 18,
                          ),
                          label: Text(sync.state == SyncState.syncing ? 'Getting your books…' : sync.email ?? ''),
                        )
                      : FilledButton.tonalIcon(
                          key: const Key('setup-sign-in'),
                          onPressed: () => openSignIn(context),
                          icon: const Icon(Icons.login_rounded, size: 18),
                          label: const Text('Have an account? Sign in'),
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
