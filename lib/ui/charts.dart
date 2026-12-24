import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// One labelled value on a chart.
class ChartPoint {
  const ChartPoint(this.label, this.value);
  final String label;
  final double value;
}

/// A slice of a donut chart.
class ChartSlice {
  const ChartSlice(this.label, this.value, this.color);
  final String label;
  final double value;
  final Color color;
}

String _compact(double v) {
  final a = v.abs();
  final s = v < 0 ? '-' : '';
  if (a >= 1e7) return '$s${(a / 1e7).toStringAsFixed(a >= 1e8 ? 0 : 1)}Cr';
  if (a >= 1e5) return '$s${(a / 1e5).toStringAsFixed(a >= 1e6 ? 0 : 1)}L';
  if (a >= 1e3) return '$s${(a / 1e3).toStringAsFixed(a >= 1e4 ? 0 : 1)}K';
  return '$s${a.toStringAsFixed(0)}';
}

/// Indian-style compact amount for chart axes: 1.2K, 3.4L, 1.1Cr.
String compactInr(double v) => '₹${_compact(v)}';

double _niceMax(double v) {
  if (v <= 0) return 1;
  final exp = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
  final f = v / exp;
  final nice = f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10;
  return nice * exp;
}

/// Smooth line chart with a gradient fill. Tap or hover to read a value.
class AreaChart extends StatefulWidget {
  const AreaChart({
    super.key,
    required this.points,
    this.color,
    this.height = 200,
    this.format = compactInr,
    this.showAxis = true,
  });

  final List<ChartPoint> points;
  final Color? color;
  final double height;
  final String Function(double) format;
  final bool showAxis;

  @override
  State<AreaChart> createState() => _AreaChartState();
}

class _AreaChartState extends State<AreaChart> {
  int? _hover;

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? context.cs.primary;
    final pts = widget.points;
    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(builder: (context, c) {
        final painter = _AreaPainter(
          points: pts,
          color: color,
          hover: _hover,
          grid: context.line,
          label: context.cs.onSurfaceVariant,
          panel: context.panel,
          format: widget.format,
          showAxis: widget.showAxis,
        );
        void pick(Offset p) {
          final i = painter.indexAt(p, c.biggest);
          if (i != _hover) setState(() => _hover = i);
        }

        return MouseRegion(
          onHover: (e) => pick(e.localPosition),
          onExit: (_) => setState(() => _hover = null),
          child: GestureDetector(
            onTapDown: (d) => pick(d.localPosition),
            onHorizontalDragUpdate: (d) => pick(d.localPosition),
            onHorizontalDragEnd: (_) => setState(() => _hover = null),
            child: CustomPaint(size: c.biggest, painter: painter),
          ),
        );
      }),
    );
  }
}

class _AreaPainter extends CustomPainter {
  _AreaPainter({
    required this.points,
    required this.color,
    required this.hover,
    required this.grid,
    required this.label,
    required this.panel,
    required this.format,
    required this.showAxis,
  });

  final List<ChartPoint> points;
  final Color color;
  final int? hover;
  final Color grid;
  final Color label;
  final Color panel;
  final String Function(double) format;
  final bool showAxis;

  static const _left = 44.0, _bottom = 24.0, _top = 12.0;

  Rect _plot(Size s) => showAxis
      ? Rect.fromLTRB(_left, _top, s.width - 8, s.height - _bottom)
      : Rect.fromLTRB(0, 4, s.width, s.height - 4);

  int? indexAt(Offset p, Size s) {
    if (points.isEmpty) return null;
    final r = _plot(s);
    if (points.length == 1) return 0;
    final step = r.width / (points.length - 1);
    return ((p.dx - r.left) / step).round().clamp(0, points.length - 1);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final r = _plot(size);
    final maxV = _niceMax(points.map((p) => p.value).fold<double>(0, math.max));
    final step = points.length == 1 ? 0.0 : r.width / (points.length - 1);
    Offset at(int i) => Offset(
        r.left + step * i, r.bottom - (points[i].value.clamp(0, maxV) / maxV) * r.height);

    final tp = TextPainter(textDirection: TextDirection.ltr);
    void text(String s, Offset o, {TextAlign align = TextAlign.left, Color? c, double size = 10.5, FontWeight w = FontWeight.w500}) {
      tp.text = TextSpan(
          text: s, style: TextStyle(color: c ?? label, fontSize: size, fontWeight: w, fontFamily: 'Inter'));
      tp.layout();
      final dx = align == TextAlign.center ? o.dx - tp.width / 2 : align == TextAlign.right ? o.dx - tp.width : o.dx;
      tp.paint(canvas, Offset(dx, o.dy - tp.height / 2));
    }

    if (showAxis) {
      final g = Paint()
        ..color = grid
        ..strokeWidth = 1;
      for (var k = 0; k <= 4; k++) {
        final y = r.bottom - r.height * k / 4;
        _dash(canvas, Offset(r.left, y), Offset(r.right, y), g);
        text(format(maxV * k / 4), Offset(r.left - 8, y), align: TextAlign.right);
      }
      final every = (points.length / 6).ceil().clamp(1, 1000);
      for (var i = 0; i < points.length; i += every) {
        text(points[i].label, Offset(at(i).dx, size.height - _bottom / 2 + 2), align: TextAlign.center);
      }
    }

    // Smooth path (monotone-ish cubic)
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 0; i < points.length - 1; i++) {
      final p0 = at(i), p1 = at(i + 1);
      final mx = (p0.dx + p1.dx) / 2;
      path.cubicTo(mx, p0.dy, mx, p1.dy, p1.dx, p1.dy);
    }
    final fill = Path.from(path)
      ..lineTo(at(points.length - 1).dx, r.bottom)
      ..lineTo(at(0).dx, r.bottom)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.0)],
        ).createShader(r),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final last = points.length - 1;
    final hi = hover ?? last;
    final p = at(hi);
    if (hover != null) {
      canvas.drawLine(Offset(p.dx, r.top), Offset(p.dx, r.bottom),
          Paint()..color = color.withValues(alpha: 0.35)..strokeWidth = 1);
    }
    canvas.drawCircle(p, 7, Paint()..color = color.withValues(alpha: 0.2));
    canvas.drawCircle(p, 4.5, Paint()..color = panel);
    canvas.drawCircle(p, 3.2, Paint()..color = color);

    if (hover != null) {
      final s = '${points[hi].label}  ${format(points[hi].value)}';
      tp.text = TextSpan(
          text: s,
          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700, fontFamily: 'Inter'));
      tp.layout();
      final w = tp.width + 16, h = tp.height + 10;
      var x = (p.dx - w / 2).clamp(0.0, size.width - w);
      var y = p.dy - h - 12;
      if (y < 0) y = p.dy + 12;
      final rr = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), const Radius.circular(8));
      canvas.drawRRect(rr, Paint()..color = AppColors.ink.withValues(alpha: 0.92));
      tp.paint(canvas, Offset(x + 8, y + 5));
    }
  }

  void _dash(Canvas c, Offset a, Offset b, Paint p) {
    const d = 4.0, gap = 4.0;
    var x = a.dx;
    while (x < b.dx) {
      c.drawLine(Offset(x, a.dy), Offset(math.min(x + d, b.dx), a.dy), p);
      x += d + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _AreaPainter old) =>
      old.points != points || old.hover != hover || old.color != color || old.grid != grid;
}

/// Rounded vertical bars; optional second series drawn beside the first.
/// Values below zero hang from a zero line.
class BarChart extends StatelessWidget {
  const BarChart({
    super.key,
    required this.points,
    this.second,
    this.color,
    this.secondColor,
    this.height = 180,
    this.format = compactInr,
    this.highlightLast = true,
  });

  final List<ChartPoint> points;
  final List<ChartPoint>? second;
  final Color? color;
  final Color? secondColor;
  final double height;
  final String Function(double) format;
  final bool highlightLast;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: CustomPaint(
          size: Size.infinite,
          painter: _BarPainter(
            points: points,
            second: second,
            color: color ?? context.cs.primary,
            secondColor: secondColor ?? AppColors.accent,
            track: context.isDark ? AppColors.surfaceDark2 : const Color(0xFFF0F2F7),
            label: context.cs.onSurfaceVariant,
            format: format,
            highlightLast: highlightLast,
          ),
        ),
      );
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.points,
    required this.second,
    required this.color,
    required this.secondColor,
    required this.track,
    required this.label,
    required this.format,
    required this.highlightLast,
  });

  final List<ChartPoint> points;
  final List<ChartPoint>? second;
  final Color color, secondColor, track, label;
  final String Function(double) format;
  final bool highlightLast;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    const bottom = 22.0, top = 18.0;
    final h = size.height - bottom - top;
    final all = [...points.map((p) => p.value), ...?second?.map((p) => p.value)];
    final low = -all.fold<double>(0, math.min);
    final high = all.fold<double>(0, math.max);
    final maxV = high <= 0 && low > 0 ? 0.0 : _niceMax(high);
    final minV = low <= 0 ? 0.0 : _niceMax(low);
    // Height above the zero line; the rest is below it.
    final up = h * maxV / (maxV + minV);
    final zero = top + up;
    if (minV > 0) {
      canvas.drawLine(Offset(0, zero), Offset(size.width, zero), Paint()..color = label.withValues(alpha: 0.4));
    }
    final slot = size.width / points.length;
    final groups = second == null ? 1 : 2;
    final bw = math.min(28.0, slot * (groups == 1 ? 0.52 : 0.32));
    final tp = TextPainter(textDirection: TextDirection.ltr);
    var every = 1;
    for (var i = 0; i < points.length; i++) {
      final cx = slot * i + slot / 2;
      final isLast = highlightLast && i == points.length - 1;
      for (var g = 0; g < groups; g++) {
        final v = g == 0 ? points[i].value : second![i].value;
        final x = groups == 1 ? cx - bw / 2 : cx - bw - 2 + g * (bw + 4);
        final trackR = RRect.fromRectAndRadius(
            Rect.fromLTWH(x, top, bw, h), Radius.circular(bw / 2.6));
        if (groups == 1) canvas.drawRRect(trackR, Paint()..color = track);
        final bh = v == 0 ? 0.0 : math.max(4.0, v.abs() / (maxV + minV) * h);
        final rect = Rect.fromLTWH(x, v < 0 ? zero : zero - bh, bw, bh);
        final base = v < 0 && minV > 0 ? AppColors.negative : (g == 0 ? color : secondColor);
        final c = groups == 1 && !isLast ? base.withValues(alpha: 0.45) : base;
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(bw / 2.6)),
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [c, c.withValues(alpha: c.a * 0.75)],
            ).createShader(rect),
        );
        if (isLast && groups == 1 && v > 0) {
          tp.text = TextSpan(
              text: format(v),
              style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w800, fontFamily: 'Inter'));
          tp.layout();
          tp.paint(canvas, Offset(cx - tp.width / 2, math.max(0, zero - bh - tp.height - 3)));
        }
      }
      tp.text = TextSpan(
          text: points[i].label,
          style: TextStyle(
              color: isLast ? color : label,
              fontSize: 10.5,
              fontWeight: isLast ? FontWeight.w700 : FontWeight.w500,
              fontFamily: 'Inter'));
      tp.layout();
      if (i == 0) every = ((tp.width + 8) / slot).ceil().clamp(1, points.length);
      // On a narrow screen only some months are named, counted back from
      // the last one, so the names never run into each other.
      if ((points.length - 1 - i) % every != 0) continue;
      final x = (cx - tp.width / 2).clamp(0.0, math.max(0.0, size.width - tp.width)).toDouble();
      tp.paint(canvas, Offset(x, size.height - bottom + 6));
    }
  }

  @override
  bool shouldRepaint(covariant _BarPainter old) =>
      old.points != points || old.second != second || old.color != color || old.track != track;
}

/// Ring chart with an optional centre widget, plus a legend helper.
class DonutChart extends StatelessWidget {
  const DonutChart({
    super.key,
    required this.slices,
    this.size = 150,
    this.thickness = 18,
    this.center,
  });

  final List<ChartSlice> slices;
  final double size;
  final double thickness;
  final Widget? center;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: Stack(alignment: Alignment.center, children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Motion.slow,
            curve: Motion.curve,
            builder: (_, t, _) => CustomPaint(
              size: Size.square(size),
              painter: _DonutPainter(
                slices: slices,
                thickness: thickness,
                progress: t,
                track: context.isDark ? AppColors.surfaceDark2 : const Color(0xFFF0F2F7),
              ),
            ),
          ),
          ?center,
        ]),
      );
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({required this.slices, required this.thickness, required this.progress, required this.track});
  final List<ChartSlice> slices;
  final double thickness;
  final double progress;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset(thickness / 2, thickness / 2) &
        Size(size.width - thickness, size.height - thickness);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness
      ..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    final total = slices.fold<double>(0, (a, s) => a + math.max(0, s.value));
    if (total <= 0) return;
    var start = -math.pi / 2;
    const gap = 0.04;
    for (final s in slices) {
      if (s.value <= 0) continue;
      final sweep = (s.value / total) * math.pi * 2 * progress;
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness
        ..strokeCap = StrokeCap.round
        ..color = s.color;
      final g = slices.where((x) => x.value > 0).length > 1 ? gap : 0;
      if (sweep > g * 2) canvas.drawArc(rect, start + g, sweep - g * 2, false, p);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.progress != progress || old.slices != slices || old.track != track;
}

/// Legend row for a donut or bar series.
class ChartLegend extends StatelessWidget {
  const ChartLegend({super.key, required this.color, required this.label, this.value});
  final Color color;
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: context.tt.bodySmall?.copyWith(color: context.cs.onSurface))),
          if (value != null)
            Text(value!,
                style: context.tt.labelMedium?.copyWith(fontFeatures: tabular, fontWeight: FontWeight.w700)),
        ]),
      );
}

/// Tiny trend line without axes, for stat cards.
class Sparkline extends StatelessWidget {
  const Sparkline({super.key, required this.values, this.color, this.height = 36, this.width = 90});
  final List<double> values;
  final Color? color;
  final double height;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        height: height,
        child: AreaChart(
          points: [for (final v in values) ChartPoint('', v)],
          color: color,
          height: height,
          showAxis: false,
        ),
      );
}

/// Horizontal progress bar with rounded ends (used for ratios and limits).
class ProgressBar extends StatelessWidget {
  const ProgressBar({super.key, required this.value, this.color, this.height = 8});
  final double value;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: Stack(children: [
          Container(
              height: height,
              color: context.isDark ? AppColors.surfaceDark2 : const Color(0xFFEEF0F5)),
          TweenAnimationBuilder<double>(
            tween: Tween(end: value.clamp(0, 1)),
            duration: Motion.slow,
            curve: Motion.curve,
            builder: (_, v, _) => FractionallySizedBox(
              widthFactor: v,
              child: Container(
                height: height,
                decoration: BoxDecoration(
                  gradient: AppGradients.tint(color ?? context.cs.primary),
                  borderRadius: BorderRadius.circular(height),
                ),
              ),
            ),
          ),
        ]),
      );
}
