import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/theme.dart';
import 'data/providers.dart';
import 'features/home/home_shell.dart';
import 'widgets/responsive.dart';
import 'features/onboarding/business_form_screen.dart';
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

/// Shows business setup on first run, then the main app.
class _RootGate extends ConsumerWidget {
  const _RootGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final business = ref.watch(businessProvider);
    return AsyncBody(
      value: business,
      builder: (b) => b.isSetUp
          ? const HomeShell()
          : const WideFrame(maxWidth: 720, child: BusinessFormScreen(onboarding: true)),
    );
  }
}
