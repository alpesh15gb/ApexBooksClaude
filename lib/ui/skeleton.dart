import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import 'motion.dart';

/// Moving highlight over skeleton boxes while data loads.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});
  final Widget child;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void initState() {
    super.initState();
    if (FadeSlideIn.enabled) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = context.isDark ? AppColors.surfaceDark2 : const Color(0xFFE9ECF3);
    final hi = context.isDark ? AppColors.surfaceDark3 : const Color(0xFFF6F7FB);
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (_, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (r) {
          final t = _c.value * 2 - 0.5;
          return LinearGradient(
            colors: [base, hi, base],
            stops: [(t - 0.3).clamp(0, 1), t.clamp(0, 1), (t + 0.3).clamp(0, 1)],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ).createShader(r);
        },
        child: child,
      ),
    );
  }
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 14, this.radius = 6});
  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: context.isDark ? AppColors.surfaceDark2 : const Color(0xFFE9ECF3),
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}

/// Placeholder for a list of tiles.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 8, this.header = true});
  final int count;
  final bool header;

  @override
  Widget build(BuildContext context) => Shimmer(
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(Space.lg),
          children: [
            if (header) ...[
              const Row(children: [
                Expanded(child: SkeletonBox(height: 84, radius: Radii.lg)),
                SizedBox(width: Space.md),
                Expanded(child: SkeletonBox(height: 84, radius: Radii.lg)),
              ]),
              const SizedBox(height: Space.lg),
              const SkeletonBox(height: 44, radius: Radii.pill),
              const SizedBox(height: Space.lg),
            ],
            for (var i = 0; i < count; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(children: [
                  const SkeletonBox(width: 42, height: 42, radius: 12),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SkeletonBox(width: 120.0 + (i % 3) * 40),
                      const SizedBox(height: 8),
                      const SkeletonBox(width: 90, height: 10),
                    ]),
                  ),
                  const SkeletonBox(width: 70),
                ]),
              ),
          ],
        ),
      );
}

/// Placeholder shaped like a dashboard: hero, stat cards, chart.
class SkeletonDashboard extends StatelessWidget {
  const SkeletonDashboard({super.key});

  @override
  Widget build(BuildContext context) => Shimmer(
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(Space.lg),
          children: const [
            SkeletonBox(width: 180, height: 22),
            SizedBox(height: Space.lg),
            SkeletonBox(height: 170, radius: Radii.xl),
            SizedBox(height: Space.lg),
            Row(children: [
              Expanded(child: SkeletonBox(height: 96, radius: Radii.lg)),
              SizedBox(width: Space.md),
              Expanded(child: SkeletonBox(height: 96, radius: Radii.lg)),
            ]),
            SizedBox(height: Space.lg),
            SkeletonBox(height: 220, radius: Radii.lg),
          ],
        ),
      );
}
