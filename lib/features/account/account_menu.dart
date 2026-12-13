import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../data/sync/sync_api.dart';
import '../../data/sync/sync_service.dart';
import '../../ui/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/responsive.dart';
import 'sign_in_screen.dart';

/// Short sync state for the account button.
String syncShortLabel(SyncService sync) => switch (sync.state) {
  SyncState.signedOut => 'Not signed in',
  SyncState.localOnly => 'This company is only here',
  SyncState.syncing => 'Syncing…',
  SyncState.synced => 'Synced',
  SyncState.offline => 'Offline',
  SyncState.conflict => 'Needs your choice',
  SyncState.error => 'Sync stopped',
};

IconData syncIcon(SyncService sync) => switch (sync.state) {
  SyncState.signedOut => Icons.cloud_off_rounded,
  SyncState.synced => Icons.cloud_done_rounded,
  SyncState.syncing => Icons.sync_rounded,
  SyncState.offline => Icons.cloud_off_rounded,
  SyncState.localOnly => Icons.phone_android_rounded,
  _ => Icons.sync_problem_rounded,
};

Color syncColor(SyncService sync) => switch (sync.state) {
  SyncState.synced => AppColors.positive,
  SyncState.syncing || SyncState.localOnly || SyncState.signedOut => AppColors.brand,
  _ => AppColors.warning,
};

String _accountName(SyncService sync) {
  final u = sync.account?.user;
  if (u == null) return sync.email ?? '';
  return u.name.trim().isNotEmpty ? u.name.trim() : u.email;
}

/// Account entry at the bottom of the desktop sidebar: who is signed in and
/// whether the books are synced, or a Sign in button.
class AccountSidebarButton extends ConsumerWidget {
  const AccountSidebarButton({super.key, required this.extended});
  final bool extended;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncServiceProvider);
    if (sync == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final signedIn = sync.signedIn;
        final avatar = signedIn
            ? Stack(
                clipBehavior: Clip.none,
                children: [
                  InitialsAvatar(_accountName(sync), radius: 16),
                  Positioned(
                    right: -3,
                    bottom: -3,
                    child: Container(
                      padding: const EdgeInsets.all(1.5),
                      decoration: BoxDecoration(color: context.panel, shape: BoxShape.circle),
                      child: Icon(syncIcon(sync), size: 12, color: syncColor(sync)),
                    ),
                  ),
                ],
              )
            : Icon(Icons.account_circle_outlined, size: 24, color: context.cs.primary);

        final tile = Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const Key('sidebar-account'),
            borderRadius: BorderRadius.circular(Radii.md),
            onTap: () => showAccountMenu(context),
            child: Container(
              height: 52,
              padding: EdgeInsets.symmetric(horizontal: extended ? Space.md : 0),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Radii.md),
                border: Border.all(color: context.line),
              ),
              child: Row(
                mainAxisAlignment: extended ? MainAxisAlignment.start : MainAxisAlignment.center,
                children: [
                  avatar,
                  if (extended) ...[
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            signedIn ? _accountName(sync) : 'Sign in',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.tt.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            signedIn ? syncShortLabel(sync) : 'Use your books on any device',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.tt.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.unfold_more_rounded, size: 18, color: context.cs.onSurfaceVariant),
                  ],
                ],
              ),
            ),
          ),
        );
        return extended
            ? tile
            : Tooltip(message: signedIn ? '${sync.email} · ${syncShortLabel(sync)}' : 'Sign in', child: tile);
      },
    );
  }
}

/// Round account button for page headers (the dashboard on every screen
/// size): initials when signed in, a person icon when not.
class AccountAvatarButton extends ConsumerWidget {
  const AccountAvatarButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncServiceProvider);
    if (sync == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        if (!sync.signedIn) {
          return IconButton.filledTonal(
            key: const Key('header-account'),
            tooltip: 'Sign in',
            onPressed: () => showAccountMenu(context),
            icon: const Icon(Icons.person_outline_rounded),
          );
        }
        return Tooltip(
          message: '${sync.email} · ${syncShortLabel(sync)}',
          child: InkResponse(
            key: const Key('header-account'),
            radius: 26,
            onTap: () => showAccountMenu(context),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                InitialsAvatar(_accountName(sync), radius: 20),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: Container(
                    padding: const EdgeInsets.all(1.5),
                    decoration: BoxDecoration(color: context.cs.surface, shape: BoxShape.circle),
                    child: Icon(syncIcon(sync), size: 14, color: syncColor(sync)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Opens the account menu: a dialog on wide screens, a sheet on phones.
Future<void> showAccountMenu(BuildContext context) {
  if (isWide(context)) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(Space.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: const SingleChildScrollView(child: AccountPanel()),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => const SafeArea(child: SingleChildScrollView(child: AccountPanel())),
  );
}

/// Everything about the ApexBooks account in one place: sign in or create
/// an account, or see who is signed in, sync now, change the password and
/// sign out.
class AccountPanel extends ConsumerWidget {
  const AccountPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncServiceProvider);
    if (sync == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.lg),
        child: sync.signedIn ? _signedIn(context, sync) : _signedOut(context, sync),
      ),
    );
  }

  Widget _signedOut(BuildContext context, SyncService sync) {
    Future<void> go({required bool create}) async {
      final nav = Navigator.of(context);
      nav.pop();
      await openSignIn(context, create: create, navigator: nav);
    }

    return Column(
      key: const Key('account-signed-out'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconBadge(Icons.cloud_off_rounded, color: AppColors.brand, size: 44),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("You're not signed in", style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(sync.message ?? 'Your books are only on this device.', style: context.tt.bodySmall),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        Text(
          'Sign in to keep your books on your ApexBooks server and open them on any browser or device.',
          style: context.tt.bodyMedium,
        ),
        const SizedBox(height: Space.lg),
        FilledButton.icon(
          key: const Key('account-sign-in'),
          onPressed: () => go(create: false),
          icon: const Icon(Icons.login_rounded),
          label: const Text('Sign in'),
        ),
        const SizedBox(height: Space.sm),
        OutlinedButton(
          key: const Key('account-create'),
          onPressed: () => go(create: true),
          child: const Text('Create an account'),
        ),
      ],
    );
  }

  Widget _signedIn(BuildContext context, SyncService sync) {
    final u = sync.account!.user;
    Widget action(Key key, IconData icon, String label, VoidCallback? onTap, {Color? color, String? subtitle}) =>
        ListTile(
          key: key,
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon, color: color ?? context.cs.onSurfaceVariant),
          title: Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
          subtitle: subtitle == null ? null : Text(subtitle),
          onTap: onTap,
        );

    return Column(
      key: const Key('account-signed-in'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            InitialsAvatar(_accountName(sync), radius: 24),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (u.name.trim().isNotEmpty)
                    Text(
                      u.name.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  Text(
                    u.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: u.name.trim().isNotEmpty
                        ? context.tt.bodySmall
                        : context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        Container(
          padding: const EdgeInsets.all(Space.md),
          decoration: BoxDecoration(
            color: syncColor(sync).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: Row(
            children: [
              Icon(syncIcon(sync), color: syncColor(sync), size: 20),
              const SizedBox(width: Space.sm),
              Expanded(child: Text(syncSummary(sync), key: const Key('account-sync-state'))),
            ],
          ),
        ),
        const SizedBox(height: Space.sm),
        if (sync.state != SyncState.localOnly)
          action(
            const Key('account-sync-now'),
            Icons.sync_rounded,
            'Sync now',
            sync.state == SyncState.syncing ? null : () => sync.syncNow(refreshList: true),
          ),
        if (sync.uploadable.isNotEmpty)
          action(
            const Key('account-upload'),
            Icons.cloud_upload_rounded,
            "Add this device's books to your account",
            () => sync.upload(sync.uploadable),
            subtitle: sync.uploadable.map((c) => c.displayName).join(', '),
          ),
        action(
          const Key('account-change-password'),
          Icons.password_rounded,
          'Change password',
          () => showChangePassword(context, sync),
        ),
        action(
          const Key('account-sign-out-others'),
          Icons.devices_other_rounded,
          'Sign out on other devices',
          () async {
            final ok = await confirmDialog(
              context,
              title: 'Sign out on other devices?',
              message:
                  'Every other browser and device signed in to ${u.email} will need to sign in again. '
                  'This one stays signed in.',
              confirm: 'Sign them out',
              destructive: false,
            );
            if (!ok || !context.mounted) return;
            try {
              final n = await sync.signOutOtherDevices();
              if (context.mounted) {
                showSnack(
                  context,
                  n == 0
                      ? 'No other devices were signed in.'
                      : 'Signed out on $n other ${n == 1 ? 'device' : 'devices'}.',
                );
              }
            } on OfflineException {
              if (context.mounted) {
                showSnack(context, "Couldn't reach the ApexBooks server. Try again when you're online.");
              }
            } on ApiException catch (e) {
              if (context.mounted) showSnack(context, e.message);
            }
          },
        ),
        const Divider(height: Space.lg),
        action(const Key('account-sign-out'), Icons.logout_rounded, 'Sign out', () async {
          final ok = await confirmDialog(
            context,
            title: 'Sign out?',
            message:
                "Your books stay on this device. Changes made here won't reach your other devices "
                'until you sign in again.',
            confirm: 'Sign out',
            destructive: false,
          );
          if (!ok || !context.mounted) return;
          final nav = Navigator.of(context);
          final messenger = ScaffoldMessenger.maybeOf(context);
          await sync.signOut();
          nav.pop();
          messenger
            ?..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('Signed out. Your books are still on this device.'),
                behavior: SnackBarBehavior.floating,
              ),
            );
        }, color: AppColors.negative),
      ],
    );
  }
}

/// Asks for the current and a new password, then changes it. Other devices
/// are signed out; this one stays signed in.
Future<void> showChangePassword(BuildContext context, SyncService sync) async {
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => _ChangePasswordDialog(sync: sync),
  );
  if (changed == true && context.mounted) {
    showSnack(context, 'Password changed. Other devices will need to sign in with the new password.');
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog({required this.sync});
  final SyncService sync;

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _again = TextEditingController();
  bool _show = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.sync.changePassword(current: _current.text, password: _new.text);
      if (mounted) Navigator.of(context).pop(true);
    } on OfflineException {
      setState(() => _error = "Couldn't reach the ApexBooks server. Try again when you're online.");
    } on ApiException catch (e) {
      if (!widget.sync.signedIn) {
        if (mounted) Navigator.of(context).pop(false);
        return;
      }
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final eye = IconButton(
      tooltip: _show ? 'Hide passwords' : 'Show passwords',
      onPressed: () => setState(() => _show = !_show),
      icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
    );
    return AlertDialog(
      title: const Text('Change password'),
      content: SizedBox(
        width: 380,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('password-current'),
                controller: _current,
                obscureText: !_show,
                autofillHints: const [AutofillHints.password],
                decoration: InputDecoration(labelText: 'Current password', suffixIcon: eye),
                validator: (v) => (v ?? '').isEmpty ? 'Enter your current password' : null,
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                key: const Key('password-new'),
                controller: _new,
                obscureText: !_show,
                autofillHints: const [AutofillHints.newPassword],
                decoration: const InputDecoration(labelText: 'New password', helperText: 'At least 8 characters'),
                validator: (v) {
                  final s = v ?? '';
                  if (s.length < 8) return 'Use at least 8 characters';
                  if (s.length > 72) return 'Use 72 characters or fewer';
                  if (s == _current.text) return 'Choose a password different from the current one';
                  return null;
                },
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                key: const Key('password-again'),
                controller: _again,
                obscureText: !_show,
                autofillHints: const [AutofillHints.newPassword],
                decoration: const InputDecoration(labelText: 'New password again'),
                validator: (v) => v != _new.text ? "The two new passwords don't match" : null,
                onFieldSubmitted: (_) => _submit(),
              ),
              if (_error != null) ...[
                const SizedBox(height: Space.md),
                Text(
                  _error!,
                  key: const Key('password-error'),
                  style: TextStyle(color: context.cs.error),
                ),
              ],
              const SizedBox(height: Space.sm),
              Text('Other browsers and devices will be signed out.', style: context.tt.bodySmall),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(
          key: const Key('password-submit'),
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Change password'),
        ),
      ],
    );
  }
}
