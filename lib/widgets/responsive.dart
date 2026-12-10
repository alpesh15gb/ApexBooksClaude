import 'package:material_ui/material_ui.dart';

/// Width above which the app switches to its desktop/tablet layout.
const double wideBreakpoint = 840;

bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= wideBreakpoint;

/// Keeps a screen at a readable width on large windows by centring it on a
/// tinted background. On phones it returns the child unchanged.
class WideFrame extends StatelessWidget {
  const WideFrame({super.key, required this.child, this.maxWidth = 960});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) {
          if (c.maxWidth <= maxWidth + 48) return child;
          final cs = Theme.of(context).colorScheme;
          return ColoredBox(
            color: cs.surfaceContainerLow,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.symmetric(vertical: BorderSide(color: cs.outlineVariant)),
                  ),
                  child: child,
                ),
              ),
            ),
          );
        },
      );
}
