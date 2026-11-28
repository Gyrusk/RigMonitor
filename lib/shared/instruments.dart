import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// The hero reading: a very large, very light temperature numeral over a
/// hairline thermal scale with a limit tick and a session-peak tick.
class TempReadout extends StatelessWidget {
  const TempReadout({
    super.key,
    required this.label,
    required this.value,
    required this.limit,
    this.peak,
    this.size = 120,
    this.min = 20,
    this.max = 105,
  });

  final String label;
  final double? value;
  final double limit;
  final double? peak;

  /// Cap height driver: the numeral's font size.
  final double size;
  final double min;
  final double max;

  @override
  Widget build(BuildContext context) {
    final reading = value;
    final color = Rig.heat(reading, limit);
    final over = reading != null && reading >= limit;
    double frac(double v) => ((v - min) / (max - min)).clamp(0.0, 1.0);
    return Semantics(
      label: '$label temperature',
      value: reading == null ? 'unavailable' : '${reading.round()} degrees${over ? ', over the ${limit.round()} degree limit' : ''}',
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: reading ?? min),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        builder: (context, shown, _) => TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: color),
          duration: const Duration(milliseconds: 220),
          builder: (context, tint, _) {
            final c = tint ?? color;
            final numeralColor = reading == null ? Rig.faint : (c == Rig.accent ? Rig.ink : c);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(label, style: Rig.caption(Rig.mute, math.max(13, size * 0.12))),
                    if (over) ...[
                      const SizedBox(width: 10),
                      Text('over ${limit.round()}° limit', style: Rig.caption(Rig.hot, math.max(13, size * 0.12))),
                    ],
                  ],
                ),
                SizedBox(height: size * 0.06),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      reading == null ? '--' : shown.round().toString(),
                      style: Rig.figure(size, color: numeralColor, weight: FontWeight.w200),
                    ),
                    if (reading != null)
                      Padding(
                        padding: EdgeInsets.only(top: size * 0.06, left: size * 0.02),
                        child: Text('°', style: Rig.figure(size * 0.36, color: c, weight: FontWeight.w300)),
                      ),
                  ],
                ),
                SizedBox(height: size * 0.12),
                SizedBox(
                  height: 12,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _ScalePainter(
                      fraction: reading == null ? 0 : frac(shown),
                      limit: frac(limit),
                      peak: peak == null ? null : frac(peak!),
                      color: c,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ScalePainter extends CustomPainter {
  _ScalePainter({required this.fraction, required this.limit, required this.peak, required this.color});
  final double fraction;
  final double limit;
  final double? peak;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    final w = size.width;
    final track = Paint()
      ..color = Rig.line
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(1, mid), Offset(w - 1, mid), track);
    if (fraction > 0) {
      canvas.drawLine(
        Offset(1, mid),
        Offset(math.max(1, w * fraction), mid),
        Paint()
          ..color = color
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
    // Session peak: a short mute tick.
    if (peak != null && peak! - fraction > 0.01) {
      final x = w * peak!;
      canvas.drawLine(
        Offset(x, mid - 3),
        Offset(x, mid + 3),
        Paint()
          ..color = Rig.mute
          ..strokeWidth = 1.5,
      );
    }
    // Limit: a taller red tick, always visible.
    final lx = w * limit;
    canvas.drawLine(
      Offset(lx, 0),
      Offset(lx, size.height),
      Paint()
        ..color = Rig.hot
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_ScalePainter old) =>
      old.fraction != fraction || old.limit != limit || old.peak != peak || old.color != color;
}

/// One quiet line of a spec sheet: label left, figure right.
class SpecRow extends StatelessWidget {
  const SpecRow(this.label, this.value, {super.key, this.unit = '', this.size = 15, this.color = Rig.ink});
  final String label;
  final String? value;
  final String unit;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final missing = value == null;
    return Semantics(
      label: label,
      value: missing ? 'unavailable' : '$value $unit',
      excludeSemantics: true,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: size * 0.28),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(label, style: Rig.caption(Rig.mute, size * 0.87)),
            const Spacer(),
            Text(missing ? '–' : value!, style: Rig.figure(size, color: missing ? Rig.faint : color)),
            if (!missing && unit.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text(unit, style: Rig.caption(Rig.mute, size * 0.8)),
            ],
          ],
        ),
      ),
    );
  }
}

/// One reading for the rolling history, stamped with the phone's own clock.
class HistoryPoint {
  const HistoryPoint(this.at, this.cpu, this.gpu);
  final DateTime at;
  final double? cpu;
  final double? gpu;
}

/// Two-minute rolling graph that scrolls continuously at the display rate.
/// It runs about one sample behind real time so new points slide in from the
/// right edge instead of popping in. Lines are labelled where they end.
class HistoryGraph extends StatefulWidget {
  const HistoryGraph({
    super.key,
    required this.points,
    required this.cpuLimit,
    required this.gpuLimit,
    this.window = const Duration(minutes: 2),
    this.height = 150,
  });

  final List<HistoryPoint> points;
  final double cpuLimit;
  final double gpuLimit;
  final Duration window;
  final double height;

  @override
  State<HistoryGraph> createState() => _HistoryGraphState();
}

class _HistoryGraphState extends State<HistoryGraph> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _now = ValueNotifier<DateTime>(DateTime.now());

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => _now.value = DateTime.now())..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _now.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Temperature history, last two minutes',
    child: SizedBox(
      height: widget.height,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _GraphPainter(
            now: _now,
            points: widget.points,
            window: widget.window,
            cpuLimit: widget.cpuLimit,
            gpuLimit: widget.gpuLimit,
          ),
        ),
      ),
    ),
  );
}

class _GraphPainter extends CustomPainter {
  _GraphPainter({
    required this.now,
    required this.points,
    required this.window,
    required this.cpuLimit,
    required this.gpuLimit,
  }) : super(repaint: now);

  final ValueNotifier<DateTime> now;
  final List<HistoryPoint> points;
  final Duration window;
  final double cpuLimit;
  final double gpuLimit;
  static const lo = 30.0;
  static const hi = 100.0;
  static const _cpuColor = Color(0xFFB9C0C9);

  @override
  void paint(Canvas canvas, Size size) {
    const gutter = 36.0;
    final plot = Rect.fromLTWH(0, 6, size.width - gutter, size.height - 12);
    double y(double c) => plot.bottom - ((c.clamp(lo, hi) - lo) / (hi - lo)) * plot.height;

    final grid = Paint()
      ..color = Rig.line
      ..strokeWidth = 1;
    final text = TextPainter(textDirection: TextDirection.ltr);
    for (final c in [50.0, 80.0]) {
      final yy = y(c);
      canvas.drawLine(Offset(plot.left, yy), Offset(plot.right, yy), grid);
      text.text = TextSpan(text: '${c.round()}°', style: Rig.figure(10, color: Rig.faint));
      text.layout();
      text.paint(canvas, Offset(plot.left, yy - text.height - 3));
    }

    final shown = now.value.subtract(const Duration(milliseconds: 1100));
    final spanMs = window.inMilliseconds;
    double x(DateTime at) => plot.right - shown.difference(at).inMilliseconds / spanMs * plot.width;

    void limitLine(double c) {
      final yy = y(c);
      final dash = Paint()
        ..color = Rig.hot.withValues(alpha: 0.45)
        ..strokeWidth = 1;
      for (var xx = plot.left; xx < plot.right; xx += 7) {
        canvas.drawLine(Offset(xx, yy), Offset(math.min(xx + 3, plot.right), yy), dash);
      }
    }

    limitLine(gpuLimit);
    if ((cpuLimit - gpuLimit).abs() > 0.5) limitLine(cpuLimit);

    double? series(double? Function(HistoryPoint) pick, Color color, {bool fill = false}) {
      final path = Path();
      final area = Path();
      var open = false;
      double? firstX, lastX, lastY;
      for (final p in points) {
        final v = pick(p);
        final xx = x(p.at);
        if (v == null) {
          open = false;
          continue;
        }
        final yy = y(v);
        if (!open) {
          path.moveTo(xx, yy);
          if (fill && firstX == null) {
            area.moveTo(xx, plot.bottom);
            firstX = xx;
          }
          open = true;
        } else {
          path.lineTo(xx, yy);
        }
        if (fill) area.lineTo(xx, yy);
        lastX = xx;
        lastY = yy;
      }
      canvas.save();
      canvas.clipRect(plot);
      if (fill && firstX != null && lastX != null) {
        area
          ..lineTo(lastX, plot.bottom)
          ..close();
        canvas.drawPath(
          area,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color.withValues(alpha: 0.14), color.withValues(alpha: 0)],
            ).createShader(plot),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
      canvas.restore();
      return lastY;
    }

    final cpuY = series((p) => p.cpu, _cpuColor);
    final gpuY = series((p) => p.gpu, Rig.accent, fill: true);

    // Direct labels at the right edge instead of a legend, nudged apart.
    var cy = cpuY, gy = gpuY;
    if (cy != null && gy != null && (cy - gy).abs() < 14) {
      final midY = (cy + gy) / 2;
      final up = cy < gy;
      cy = midY + (up ? -7 : 7);
      gy = midY + (up ? 7 : -7);
    }
    void tag(String s, double? at, Color color) {
      if (at == null) return;
      text.text = TextSpan(text: s, style: Rig.caption(color, 11));
      text.layout();
      text.paint(canvas, Offset(plot.right + 8, at - text.height / 2));
    }

    tag('CPU', cy, _cpuColor);
    tag('GPU', gy, Rig.accent);
  }

  @override
  bool shouldRepaint(_GraphPainter old) =>
      old.points != points || old.cpuLimit != cpuLimit || old.gpuLimit != gpuLimit;
}

/// Per-thread load as a row of hairline equaliser bars.
class CoreStrip extends StatelessWidget {
  const CoreStrip({super.key, required this.loads, this.height = 28});
  final List<double> loads;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (loads.isEmpty) return SizedBox(height: height);
    return Semantics(
      label: '${loads.length} CPU threads',
      value: 'busiest ${loads.reduce(math.max).round()} percent',
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        child: TweenAnimationBuilder<List<double>>(
          tween: _ListTween(end: [for (final l in loads) (l / 100).clamp(0.0, 1.0)]),
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          builder: (context, f, _) => CustomPaint(size: Size.infinite, painter: _CorePainter(f)),
        ),
      ),
    );
  }
}

class _ListTween extends Tween<List<double>> {
  _ListTween({required super.end});

  @override
  List<double> lerp(double t) {
    final b = end!;
    final a = begin ?? b;
    return [for (var i = 0; i < b.length; i++) (i < a.length ? a[i] : 0) + (b[i] - (i < a.length ? a[i] : 0)) * t];
  }
}

class _CorePainter extends CustomPainter {
  _CorePainter(this.f);
  final List<double> f;

  @override
  void paint(Canvas canvas, Size size) {
    if (f.isEmpty) return;
    const gap = 3.0;
    final w = (size.width - gap * (f.length - 1)) / f.length;
    final base = Paint()..color = Rig.line;
    final fill = Paint();
    for (var i = 0; i < f.length; i++) {
      final x = i * (w + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - 2, w, 2), const Radius.circular(1)),
        base,
      );
      final h = size.height * f[i];
      if (h > 1) {
        fill.color = f[i] > 0.9 ? Rig.warm : Rig.accent.withValues(alpha: 0.3 + 0.7 * f[i]);
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - h, w, h), const Radius.circular(1)),
          fill,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CorePainter old) => old.f != f;
}

/// Small status dot; pulses softly while waiting or live.
class LiveDot extends StatefulWidget {
  const LiveDot({super.key, required this.color, this.pulsing = true});
  final Color color;
  final bool pulsing;

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void initState() {
    super.initState();
    if (widget.pulsing) _controller.repeat();
  }

  @override
  void didUpdateWidget(LiveDot old) {
    super.didUpdateWidget(old);
    if (widget.pulsing && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.pulsing) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 14,
    child: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => CustomPaint(
        painter: _DotPainter(widget.pulsing ? _controller.value : 0, widget.color),
      ),
    ),
  );
}

class _DotPainter extends CustomPainter {
  _DotPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    if (t > 0) {
      canvas.drawCircle(
        c,
        3 + 4 * Curves.easeOut.transform(t),
        Paint()..color = color.withValues(alpha: (1 - t) * 0.35),
      );
    }
    canvas.drawCircle(c, 3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_DotPainter old) => old.t != t || old.color != color;
}

String formatRate(double? bytesPerSecond) {
  if (bytesPerSecond == null) return '–';
  final bits = bytesPerSecond * 8;
  if (bits >= 1e9) return '${(bits / 1e9).toStringAsFixed(1)} Gb/s';
  if (bits >= 1e6) return '${(bits / 1e6).toStringAsFixed(bits >= 1e8 ? 0 : 1)} Mb/s';
  if (bits >= 1e3) return '${(bits / 1e3).toStringAsFixed(0)} kb/s';
  return '${bits.toStringAsFixed(0)} b/s';
}

String formatGb(double? mb) => mb == null ? '–' : (mb / 1024).toStringAsFixed(1);
