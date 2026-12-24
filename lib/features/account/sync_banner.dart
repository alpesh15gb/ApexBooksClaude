import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../data/sync/sync_service.dart';
import '../../ui/ui.dart';
import 'conflict_dialog.dart';
import 'sign_in_screen.dart';

/// Shows, above every screen, the few sync matters that need the user:
/// books changed on two devices, something the server refused, a company that
/// was deleted elsewhere, an account that was signed out, and books
/// on this device that aren't in the account yet. That last one is only about
/// the open company; the company list marks the others.
class SyncBanner extends ConsumerWidget {
  const SyncBanner({super.key, required this.child, required this.navigatorKey});

  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncServiceProvider);
    if (sync == null) return child;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final banner = _banner(context, sync);
        if (banner == null) return child;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: context.cs.surfaceContainerHighest,
              child: SafeArea(bottom: false, child: banner),
            ),
            Expanded(
              child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
            ),
          ],
        );
      },
    );
  }

  Widget? _banner(BuildContext context, SyncService sync) {
    final quiet = TextButton.styleFrom(foregroundColor: context.cs.onSurface);
    if (sync.state == SyncState.conflict) {
      return _Bar(
        key: const Key('sync-conflict'),
        icon: Icons.sync_problem_rounded,
        color: AppColors.warning,
        text:
            '${sync.message ?? 'These books were changed on two devices.'} '
            'Compare the two and choose which to keep.',
        actions: [
          FilledButton(
            key: const Key('sync-compare'),
            onPressed: () {
              final ctx = navigatorKey.currentContext;
              if (ctx != null) showConflict(ctx, sync);
            },
            child: const Text('Compare'),
          ),
        ],
      );
    }
    if (sync.notice != null) {
      return _Bar(
        key: const Key('sync-notice'),
        icon: Icons.info_outline_rounded,
        color: AppColors.warning,
        text: sync.notice!,
        actions: [FilledButton(onPressed: sync.dismissNotice, child: const Text('OK'))],
      );
    }
    if (sync.refused) {
      return _Bar(
        key: const Key('sync-refused'),
        icon: Icons.sync_problem_rounded,
        color: AppColors.warning,
        text: "Your latest changes are only on this device. ${sync.message ?? ''}",
        actions: [
          FilledButton(onPressed: () => sync.syncNow(refreshList: true), child: const Text('Try again')),
        ],
      );
    }
    if (sync.state == SyncState.signedOut && sync.message != null) {
      return _Bar(
        key: const Key('sync-signed-out'),
        icon: Icons.cloud_off_rounded,
        color: AppColors.warning,
        text: sync.message!,
        actions: [
          FilledButton(
            onPressed: () {
              final ctx = navigatorKey.currentContext;
              if (ctx != null) openSignIn(ctx);
            },
            child: const Text('Sign in'),
          ),
        ],
      );
    }
    final open = sync.uploadOffer.where((c) => c.id == sync.manager.current.id).firstOrNull;
    if (open != null) {
      return _Bar(
        key: const Key('sync-upload-offer'),
        icon: Icons.cloud_upload_rounded,
        color: AppColors.brand,
        text:
            "${open.displayName}'s books are only on this device. "
            'Add them to your account, so they show on your other devices?',
        actions: [
          TextButton(style: quiet, onPressed: () => sync.dismissUploadOffer(only: open), child: const Text('Not now')),
          FilledButton(onPressed: () => sync.upload([open]), child: const Text('Add to my account')),
        ],
      );
    }
    return null;
  }
}

class _Bar extends StatelessWidget {
  const _Bar({super.key, required this.icon, required this.color, required this.text, required this.actions});
  final IconData icon;
  final Color color;
  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.md, Space.sm),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      spacing: Space.md,
      runSpacing: Space.xs,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: Space.sm),
              Flexible(child: Text(text, style: context.tt.bodyMedium)),
            ],
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, a) in actions.indexed) ...[if (i > 0) const SizedBox(width: Space.sm), a],
          ],
        ),
      ],
    ),
  );
}
