import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/companies.dart';
import '../../data/sync/sync_service.dart';
import '../../data/providers.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/responsive.dart';
import '../../app/sections.dart';

/// "2 companies", "1 company".
String companyCount(int n) => n == 1 ? '1 company' : '$n companies';

/// Where the open books are, for warnings: the company's name when there
/// are several companies, "ApexBooks on this device" otherwise.
String openBooksLabel(CompanyManager? m) =>
    m != null && m.companies.length > 1 ? m.current.displayName : 'ApexBooks on this device';

/// Closes the open screens before another company's books replace them. A
/// form with unsaved work asks first; false when the user keeps editing.
Future<bool> closeOpenScreens(BuildContext context) async {
  final root = Navigator.of(context, rootNavigator: true);
  final scope = ProviderScope.containerOf(context, listen: false);
  // The screens that cover the whole app first: they are on top.
  if (!await popToFirst(root)) return false;
  for (final e in scope.read(sectionNavigatorsProvider).entries) {
    final nav = e.value.currentState;
    if (nav == null || !nav.canPop()) continue;
    // So the user sees the form the question is about.
    scope.read(sectionProvider.notifier).go(e.key);
    if (!await popToFirst(nav)) return false;
  }
  return true;
}

/// Opens another company's books, unless the user stays with an open form.
Future<void> openCompany(BuildContext context, CompanyManager manager, String id) async {
  if (await closeOpenScreens(context)) await manager.switchTo(id);
}

/// Starts a new company, unless the user stays with an open form.
Future<void> addCompany(BuildContext context, CompanyManager manager) async {
  if (await closeOpenScreens(context)) await manager.add();
}

/// Lists every company, marks the open one, and offers Add company, and
/// Rename and Delete for each company.
/// Does nothing when the app runs without companies (tests).
Future<void> showCompanySwitcher(BuildContext context, WidgetRef ref) async {
  final manager = ref.read(companyManagerProvider);
  if (manager == null) return;
  final sync = ref.read(syncServiceProvider);
  final action = isWide(context)
      ? await showDialog<_SwitcherAction>(
          context: context,
          builder: (ctx) => Dialog(
            insetPadding: const EdgeInsets.all(Space.xl),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.only(top: Space.xl),
                child: CompanySwitcherSheet(manager: manager, sync: sync),
              ),
            ),
          ),
        )
      : await showModalBottomSheet<_SwitcherAction>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          showDragHandle: true,
          constraints: const BoxConstraints(maxWidth: 560),
          builder: (ctx) => CompanySwitcherSheet(manager: manager, sync: sync),
        );
  if (action == null || !context.mounted) return;
  switch (action.kind) {
    // Switching rebuilds the whole app around the other company's books.
    case _Kind.add:
      await addCompany(context, manager);
    case _Kind.open:
      await openCompany(context, manager, action.id!);
    case _Kind.upload:
      await sync?.upload([for (final c in manager.companies) if (c.id == action.id) c]);
    case _Kind.rename:
      await renameCompanyFlow(context, manager, sync, action.id!);
    case _Kind.delete:
      await deleteCompanyFlow(context, manager, sync, action.id!);
  }
}

enum _Kind { open, add, upload, rename, delete }

class _SwitcherAction {
  const _SwitcherAction(this.kind, [this.id]);
  final _Kind kind;
  final String? id;
}

String _errorText(Object e) => e is StateError ? e.message : e.toString();

/// Asks for a new name and renames the company.
Future<void> renameCompanyFlow(BuildContext context, CompanyManager manager, SyncService? sync, String id) async {
  final company = manager.companies.firstWhere((c) => c.id == id);
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => _RenameDialog(initial: company.name),
  );
  if (name == null || name.trim() == company.name.trim()) return;
  try {
    if (sync != null) {
      await sync.renameCompany(id, name);
    } else {
      await manager.rename(id, name);
    }
  } catch (e) {
    if (context.mounted) showSnack(context, "Couldn't rename the company. ${_errorText(e)}");
  }
}

/// Explains what deleting erases, asks for the company's name to be typed,
/// then deletes it. The open company is replaced by another one.
Future<void> deleteCompanyFlow(BuildContext context, CompanyManager manager, SyncService? sync, String id) async {
  if (manager.companies.length < 2) {
    showSnack(context, "This is your only company, so it can't be deleted.");
    return;
  }
  final company = manager.companies.firstWhere((c) => c.id == id);
  final isOpen = id == manager.current.id;
  final next = isOpen ? (manager.previous ?? manager.companies.firstWhere((c) => c.id != id)) : null;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) =>
        _DeleteDialog(company: company, onServer: sync?.isOnServer(company) ?? false, opensNext: next?.displayName),
  );
  if (ok != true) return;
  final name = company.displayName;
  try {
    if (sync != null) {
      await sync.deleteCompany(id);
    } else {
      await manager.remove(id);
    }
    if (context.mounted) showSnack(context, 'Deleted $name.');
  } catch (e) {
    if (context.mounted) showSnack(context, "Couldn't delete $name. ${_errorText(e)}");
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initial});
  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _save() {
    if (_c.text.trim().isEmpty) return;
    Navigator.pop(context, _c.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename company'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('rename-company-field'),
            controller: _c,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Business name'),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: Space.sm),
          Text('The new name shows on invoices and reports from now on.', style: context.tt.bodySmall),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          key: const Key('rename-company-save'),
          onPressed: _c.text.trim().isEmpty ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog({required this.company, required this.onServer, this.opensNext});
  final Company company;
  final bool onServer;
  final String? opensNext;

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  bool get _matches => _c.text.trim().toLowerCase() == widget.company.displayName.toLowerCase();

  @override
  Widget build(BuildContext context) {
    final name = widget.company.displayName;
    return AlertDialog(
      title: Text('Delete $name?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "This erases all of $name's parties, items, invoices, payments and settings on this device. "
              "It can't be undone.",
            ),
            if (widget.onServer) ...[
              const SizedBox(height: Space.sm),
              const Text('It is also deleted from your ApexBooks account, so it disappears from your other devices.'),
            ],
            const SizedBox(height: Space.sm),
            const Text('If you might need these books later, make a backup first.'),
            if (widget.opensNext != null) ...[
              const SizedBox(height: Space.sm),
              Text('${widget.opensNext} opens after this one is deleted.'),
            ],
            const SizedBox(height: Space.md),
            TextField(
              key: const Key('delete-company-field'),
              controller: _c,
              decoration: InputDecoration(labelText: 'Type $name to confirm'),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          key: const Key('delete-company-confirm'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.negative),
          onPressed: _matches ? () => Navigator.pop(context, true) : null,
          child: const Text('Delete company'),
        ),
      ],
    );
  }
}

class CompanySwitcherSheet extends StatefulWidget {
  const CompanySwitcherSheet({super.key, required this.manager, this.sync});
  final CompanyManager manager;
  final SyncService? sync;

  /// From this many companies on, the list has a search box.
  static const searchFrom = 5;

  @override
  State<CompanySwitcherSheet> createState() => _CompanySwitcherSheetState();
}

class _CompanySwitcherSheetState extends State<CompanySwitcherSheet> {
  String _q = '';

  CompanyManager get manager => widget.manager;
  SyncService? get sync => widget.sync;

  bool _matches(Company c) =>
      c.displayName.toLowerCase().contains(_q) || c.gstin.toLowerCase().contains(_q);

  /// Where a company's books are kept, when signed in: two companies with
  /// the same name can then be told apart.
  Widget? _where(Company c) {
    final s = sync;
    if (s == null || !s.signedIn || c.name.trim().isEmpty) return null;
    return switch (s.statusOf(c)) {
      CompanySync.synced => const Badge2('Synced', color: AppColors.positive, icon: Icons.cloud_done_rounded),
      CompanySync.waiting =>
        const Badge2('Waiting to upload', color: AppColors.warning, icon: Icons.cloud_upload_rounded),
      CompanySync.inAccount => const Badge2('In your account', color: AppColors.brand, icon: Icons.cloud_rounded),
      CompanySync.notKept => const Badge2('This device only', color: AppColors.warning, icon: Icons.devices_rounded),
      CompanySync.otherAccount => const Badge2('Another account', color: AppColors.muted, icon: Icons.cloud_off_rounded),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([manager, ?sync]),
      builder: (context, _) {
        final current = manager.current;
        final search = manager.companies.length >= CompanySwitcherSheet.searchFrom;
        final shown = search ? manager.companies.where(_matches).toList() : manager.companies;
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: Space.lg),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Companies', style: context.tt.titleLarge),
                    const SizedBox(height: 2),
                    Text(
                      'Each company keeps its own books, settings, invoice numbers and backups.',
                      style: context.tt.bodySmall,
                    ),
                  ],
                ),
              ),
              if (search)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.sm),
                  child: SearchPill(
                    key: const Key('company-search'),
                    hint: 'Search name or GSTIN',
                    onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                  ),
                ),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.md),
                  child: Text('No company matches that.', style: context.tt.bodyMedium),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                child: Column(
                  children: [
                    for (final c in shown)
                      _CompanyTile(
                        key: ValueKey('company-${c.id}'),
                        company: c,
                        badges: [
                          if (c.id == current.id)
                            const Badge2('Open', color: AppColors.positive, icon: Icons.check_rounded),
                          ?_where(c),
                        ],
                        menu: PopupMenuButton<_Kind>(
                              key: ValueKey('company-menu-${c.id}'),
                              tooltip: 'More for ${c.displayName}',
                              icon: Icon(Icons.more_vert_rounded, color: context.cs.onSurfaceVariant),
                              onSelected: (k) => Navigator.pop(context, _SwitcherAction(k, c.id)),
                              itemBuilder: (_) => [
                                if (sync?.uploadable.any((u) => u.id == c.id) ?? false)
                                  const PopupMenuItem(
                                    value: _Kind.upload,
                                    child: ListTile(
                                      leading: Icon(Icons.cloud_upload_outlined),
                                      title: Text('Add to my account'),
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                  ),
                                const PopupMenuItem(
                                  value: _Kind.rename,
                                  child: ListTile(
                                    leading: Icon(Icons.edit_outlined),
                                    title: Text('Rename'),
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                                PopupMenuItem(
                                  value: _Kind.delete,
                                  enabled: manager.companies.length > 1,
                                  child: ListTile(
                                    leading: const Icon(Icons.delete_outline_rounded, color: AppColors.negative),
                                    title: const Text('Delete'),
                                    subtitle: manager.companies.length > 1
                                        ? null
                                        : const Text("Your only company can't be deleted"),
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                              ],
                            ),
                        onTap: () =>
                            Navigator.pop(context, c.id == current.id ? null : _SwitcherAction(_Kind.open, c.id)),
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
                      onTap: () => Navigator.pop(context, const _SwitcherAction(_Kind.add)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One company in the list. Its badges have a line of their own, so the name
/// stays readable on a small phone.
class _CompanyTile extends StatelessWidget {
  const _CompanyTile(
      {super.key, required this.company, required this.badges, required this.menu, required this.onTap});
  final Company company;
  final List<Widget> badges;
  final Widget menu;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 12),
            child: Row(children: [
              InitialsAvatar(company.displayName, radius: 20),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(company.displayName,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    company.name.trim().isEmpty
                        ? 'Not set up yet'
                        : (company.gstin.isNotEmpty ? 'GSTIN ${company.gstin}' : 'Not GST registered'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.bodySmall,
                  ),
                  if (badges.isNotEmpty) ...[
                    const SizedBox(height: Space.xs),
                    Wrap(spacing: Space.xs, runSpacing: Space.xs, children: badges),
                  ],
                ]),
              ),
              menu,
            ]),
          ),
        ),
      );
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
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: child),
            const SizedBox(width: 2),
            Icon(Icons.unfold_more_rounded, size: 16, color: context.cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
