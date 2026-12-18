import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// The basic container of the app: a rounded panel with a hairline border
/// and a soft shadow in light mode. Use instead of Card for new screens.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.lg),
    this.onTap,
    this.color,
    this.gradient,
    this.radius,
    this.elevated = true,
    this.border = true,
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Gradient? gradient;
  final BorderRadius? radius;
  final bool elevated;
  final bool border;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final r = radius ?? Radii.card;
    final b = Theme.of(context).brightness;
    Widget content = Padding(padding: padding, child: child);
    if (onTap != null) {
      content = Material(
        type: MaterialType.transparency,
        child: InkWell(borderRadius: r, onTap: onTap, child: content),
      );
    }
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? context.panel) : null,
        gradient: gradient,
        borderRadius: r,
        border: border && gradient == null ? Border.all(color: context.line) : null,
        boxShadow: elevated ? Elevations.e1(b) : null,
      ),
      child: ClipRRect(borderRadius: r, child: content),
    );
  }
}

/// Big gradient card for the most important figure on a screen.
/// Draws subtle decorative circles for depth.
class HeroCard extends StatelessWidget {
  const HeroCard({
    super.key,
    required this.child,
    this.gradient = AppGradients.brand,
    this.padding = const EdgeInsets.all(Space.xl),
    this.onTap,
  });

  final Widget child;
  final Gradient gradient;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(Radii.xl);
    return Container(
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: r,
        boxShadow: Elevations.glow(AppColors.brand),
      ),
      child: ClipRRect(
        borderRadius: r,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: Stack(
              children: [
                Positioned.fill(child: CustomPaint(painter: _OrbsPainter())),
                Padding(
                  padding: padding,
                  child: DefaultTextStyle.merge(
                    style: const TextStyle(color: Colors.white),
                    child: IconTheme.merge(
                      data: const IconThemeData(color: Colors.white),
                      child: child,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OrbsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.white.withValues(alpha: 0.07);
    canvas.drawCircle(Offset(size.width * 0.92, size.height * 0.05), size.height * 0.75, p);
    p.color = Colors.white.withValues(alpha: 0.05);
    canvas.drawCircle(Offset(size.width * 0.72, size.height * 1.15), size.height * 0.6, p);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.09);
    canvas.drawCircle(Offset(size.width * 0.12, -size.height * 0.2), size.height * 0.7, ring);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Section heading with an optional action ("See all").
class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.action,
    this.onAction,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(Space.xs, Space.xl, Space.xs, Space.md),
  });

  final String title;
  final String? subtitle;
  final String? action;
  final VoidCallback? onAction;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(subtitle!, style: context.tt.bodySmall),
                    ),
                ],
              ),
            ),
            ?trailing,
            if (action != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(action!),
                  const SizedBox(width: 2),
                  const Icon(Icons.arrow_forward_rounded, size: 16),
                ]),
              ),
          ],
        ),
      );
}

/// Small rounded label, e.g. a status or a tag.
class Badge2 extends StatelessWidget {
  const Badge2(this.label, {super.key, required this.color, this.icon, this.solid = false});
  final String label;
  final Color color;
  final IconData? icon;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final fg = solid ? Colors.white : color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: solid ? color : color.withValues(alpha: context.isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: fg), const SizedBox(width: 4)],
          Text(label,
              style: TextStyle(
                  color: fg, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.2, height: 1.3)),
        ],
      ),
    );
  }
}

/// Rounded square icon with a tinted background.
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, {super.key, this.color, this.size = 40, this.filled = false});
  final IconData icon;
  final Color? color;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.cs.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: filled ? AppGradients.tint(c) : null,
        color: filled ? null : c.withValues(alpha: context.isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, color: filled ? Colors.white : c, size: size * 0.52),
    );
  }
}

/// A big amount with a smaller rupee sign and paise, e.g. "₹1,24,500.00".
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.formatted, {
    super.key,
    this.size = 28,
    this.color,
    this.weight = FontWeight.w800,
  });

  /// Already-formatted amount such as the output of inr().
  final String formatted;
  final double size;
  final Color? color;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    final c = color ?? DefaultTextStyle.of(context).style.color ?? context.cs.onSurface;
    var s = formatted;
    var sign = '';
    if (s.startsWith('-')) {
      sign = '-';
      s = s.substring(1);
    }
    String symbol = '';
    if (s.startsWith('₹')) {
      symbol = '₹';
      s = s.substring(1);
    }
    final dot = s.lastIndexOf('.');
    final whole = dot < 0 ? s : s.substring(0, dot);
    final frac = dot < 0 ? '' : s.substring(dot);
    final base = TextStyle(
      fontFamily: 'Inter',
      color: c,
      fontWeight: weight,
      fontFeatures: tabular,
      letterSpacing: -size * 0.03,
      height: 1.1,
    );
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '$sign$symbol', style: base.copyWith(fontSize: size * 0.68, fontWeight: FontWeight.w600)),
        TextSpan(text: whole, style: base.copyWith(fontSize: size)),
        if (frac.isNotEmpty)
          TextSpan(
              text: frac,
              style: base.copyWith(
                  fontSize: size * 0.55, fontWeight: FontWeight.w600, color: c.withValues(alpha: 0.7))),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Up / down change indicator, e.g. "+12.4%".
class DeltaChip extends StatelessWidget {
  const DeltaChip(this.percent, {super.key, this.onDark = false, this.goodWhenUp = true});
  final double? percent;
  final bool onDark;
  final bool goodWhenUp;

  @override
  Widget build(BuildContext context) {
    final p = percent;
    if (p == null || p.isNaN || p.isInfinite) return const SizedBox.shrink();
    final up = p >= 0;
    final good = up == goodWhenUp;
    final color = onDark ? Colors.white : (good ? AppColors.positive : AppColors.negative);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: onDark ? Colors.white.withValues(alpha: 0.18) : color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(up ? Icons.trending_up_rounded : Icons.trending_down_rounded, size: 13, color: color),
        const SizedBox(width: 3),
        Text('${up ? '+' : ''}${p.toStringAsFixed(p.abs() >= 100 ? 0 : 1)}%',
            style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// Primary call to action with the brand gradient.
class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.expand = false,
    this.height = 50,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final r = BorderRadius.circular(Radii.md);
    final child = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) Icon(icon, color: Colors.white, size: label.isEmpty ? 24 : 20),
        if (icon != null && label.isNotEmpty) const SizedBox(width: 8),
        if (label.isNotEmpty)
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15, fontFamily: 'Inter')),
          ),
      ],
    );
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      child: AnimatedOpacity(
      duration: Motion.fast,
      opacity: enabled ? 1 : 0.5,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          gradient: AppGradients.brand,
          borderRadius: r,
          boxShadow: enabled ? Elevations.glow(AppColors.brand) : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: r,
            onTap: onPressed,
            child: Padding(
                padding: EdgeInsets.symmetric(horizontal: label.isEmpty ? 0 : 22), child: child),
          ),
        ),
      ),
    ));
  }
}

/// Label / value row inside a panel, e.g. in a summary.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.emphasis = false, this.color, this.leading});
  final String label;
  final String value;
  final bool emphasis;
  final Color? color;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final vs = (emphasis ? context.tt.titleMedium : context.tt.bodyMedium)
        ?.copyWith(fontWeight: emphasis ? FontWeight.w800 : FontWeight.w600, color: color, fontFeatures: tabular);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        if (leading != null) ...[leading!, const SizedBox(width: 10)],
        Expanded(
          child: Text(label,
              style: emphasis
                  ? context.tt.titleSmall
                  : context.tt.bodyMedium?.copyWith(color: context.cs.onSurfaceVariant)),
        ),
        Text(value, style: vs),
      ]),
    );
  }
}
