import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// Asks before throwing away what was typed. True to go ahead.
Future<bool> confirmDiscard(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Discard changes?'),
      content: const Text('What you entered here has not been saved.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep editing')),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: TextButton.styleFrom(foregroundColor: AppColors.negative),
          child: const Text('Discard'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Stops a form from closing on its own while it holds unsaved work: going
/// back, closing it or choosing another place in the sidebar asks first.
class UnsavedGuard extends StatelessWidget {
  const UnsavedGuard({super.key, required this.isDirty, required this.child, this.onDiscard});
  final bool Function() isDirty;
  final VoidCallback? onDiscard;
  final Widget child;

  /// The answer being waited for, so [popToFirst] can wait too.
  static Future<void>? _asking;

  Future<void> _leave(BuildContext context, Object? result) async {
    final nav = Navigator.of(context);
    if (isDirty()) {
      if (!await confirmDiscard(context)) return;
      onDiscard?.call();
    }
    if (nav.mounted) nav.pop(result);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        // Always asked, never worked out ahead: typing in a field doesn't
        // rebuild this widget, so a value from the last build could be old.
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (!didPop) await (_asking = _leave(context, result));
        },
        child: child,
      );
}

/// Closes every screen above the first one, stopping at a form with unsaved
/// work so it can ask. False when the user keeps editing.
Future<bool> popToFirst(NavigatorState nav) async {
  while (nav.mounted && nav.canPop()) {
    Route<dynamic>? top;
    nav.popUntil((r) {
      top = r;
      return true;
    });
    if (top == null || top!.isFirst) return true;
    if (top!.popDisposition == RoutePopDisposition.doNotPop) {
      await nav.maybePop();
      if (UnsavedGuard._asking != null) {
        await UnsavedGuard._asking;
        // The form closes itself once it has the answer.
        await Future<void>.delayed(Duration.zero);
      }
      if (top!.isActive) return false;
    } else {
      nav.pop();
    }
  }
  return true;
}
