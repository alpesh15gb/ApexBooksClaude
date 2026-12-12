import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/companies.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';

/// "2 companies", "1 company".
String companyCount(int n) => n == 1 ? '1 company' : '$n companies';

/// Where the open books are, for warnings: the company's name when there
/// are several companies, "ApexBooks on this device" otherwise.
String openBooksLabel(CompanyManager? m) =>
    m != null && m.companies.length > 1 ? m.current.displayName : 'ApexBooks on this device';

/// Lists every company, marks the open one, and offers Add company.
/// Does nothing when the app runs without companies (tests).
Future<void> showCompanySwitcher(BuildContext context, WidgetRef ref) async {
  final manager = ref.read(companyManagerProvider);
  if (manager == null) return;
  final action = await showModalBottomSheet<_SwitcherAction>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) => CompanySwitcherSheet(manager: manager),
  );
  if (action == null) return;
  // Switching rebuilds the whole app around the other company's books.
  if (action.add) {
    await manager.add();
  } else if (action.id != null) {
    await manager.switchTo(action.id!);
  }
}

class _SwitcherAction {
  const _SwitcherAction.open(this.id) : add = false;
  const _SwitcherAction.add()
      : id = null,
        add = true;
  final String? id;
  final bool add;
}

class CompanySwitcherSheet extends StatelessWidget {
  const CompanySwitcherSheet({super.key, required this.manager});
  final CompanyManager manager;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        final current = manager.current;
        return SafeArea(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: Space.lg), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.md),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Companies', style: context.tt.titleLarge),
                const SizedBox(height: 2),
                Text('Each company keeps its own books, settings, invoice numbers and backups.',
                    style: context.tt.bodySmall),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.sm),
              child: Column(children: [
                for (final c in manager.companies)
                  ListRow(
                    key: ValueKey('company-${c.id}'),
                    leading: InitialsAvatar(c.displayName, radius: 20),
                    title: c.displayName,
                    subtitle: c.name.trim().isEmpty
                        ? 'Not set up yet'
                        : (c.gstin.isNotEmpty ? 'GSTIN ${c.gstin}' : 'Not GST registered'),
                    trailing: c.id == current.id
                        ? const Badge2('Open', color: AppColors.positive, icon: Icons.check_rounded)
                        : Icon(Icons.chevron_right_rounded, color: context.cs.onSurfaceVariant),
                    onTap: () => Navigator.pop(context, c.id == current.id ? null : _SwitcherAction.open(c.id)),
                  ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xs),
                  child: Divider(),
                ),
                ListRow(
                  key: const ValueKey('add-company'),
                  leading: const IconBadge(Icons.add_business_rounded, color: AppColors.brand, size: 40),
                  title: 'Add company',
                  subtitle: 'Start separate books for another business',
                  onTap: () => Navigator.pop(context, const _SwitcherAction.add()),
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }
}

/// The company name with a small switch arrow, for headers. Taps open the
/// switcher. Shows plain text when the app runs without companies.
class CompanyNameButton extends ConsumerWidget {
  const CompanyNameButton({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.watch(companyManagerProvider);
    if (manager == null) return child;
    return Semantics(
      button: true,
      label: 'Switch company',
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.sm),
        onTap: () => showCompanySwitcher(context, ref),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: child),
          const SizedBox(width: 2),
          Icon(Icons.unfold_more_rounded, size: 16, color: context.cs.onSurfaceVariant),
        ]),
      ),
    );
  }
}
