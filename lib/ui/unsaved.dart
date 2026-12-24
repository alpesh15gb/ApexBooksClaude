import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// The question on screen now, so [popToFirst] can wait for the answer.
Future<bool?>? _asking;

/// Asks before throwing away what was typed. True to go ahead.
Future<bool> confirmDiscard(BuildContext context) async {
  final ok = await (_asking = showDialog<bool>(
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
  ));
  _asking = null;
  return ok ?? false;
}

/// Stops a form from closing on its own while it holds unsaved work: going
/// back, closing it or choosing another place in the sidebar asks first.
class UnsavedGuard extends StatelessWidget {
  const UnsavedGuard({super.key, required this.isDirty, required this.child, this.onDiscard});
  final bool Function() isDirty;
  final VoidCallback? onDiscard;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
        // Always asked, never worked out ahead: typing in a field doesn't
        // rebuild this widget, so a value from the last build could be old.
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;
          final nav = Navigator.of(context);
          if (!isDirty()) return nav.pop(result);
          if (!await confirmDiscard(context)) return;
          onDiscard?.call();
          nav.pop(result);
        },
        child: child,
      );
}

/// Closes every screen above the first one, stopping at a form with unsaved
/// work the user wants to keep.
Future<void> popToFirst(NavigatorState nav) async {
  while (nav.mounted && nav.canPop()) {
    Route<dynamic>? top;
    nav.popUntil((r) {
      top = r;
      return true;
    });
    if (top == null || top!.isFirst) return;
    if (top!.popDisposition == RoutePopDisposition.doNotPop) {
      await nav.maybePop();
      if (_asking != null) {
        await _asking;
        // The form closes itself once it has the answer.
        await Future<void>.delayed(Duration.zero);
      }
      if (top!.isActive) return;
    } else {
      nav.pop();
    }
  }
}
