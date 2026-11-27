import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

const _sweep = math.pi * 1.5; // 270°
const _start = math.pi * 0.75; // opens at the bottom

/// Big temperature ring: a ticked 270° dial, a filled arc that eases between
/// one-second samples, a limit notch and a peak marker.
class RingGauge extends StatelessWidget {
  const RingGauge({
    super.key,
    required this.label,
    required this.value,
    required this.limit,
    this.peak,
    this.detail,
    this.min = 20,
    this.max = 105,
    this.size = 180,
  });

  final String label;
  final double? value;
  final double limit;
  final double? peak;
  final String? detail;
  final double min;
  final double max;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = Rig.heat(value, limit);
    final reading = value;
    return Semantics(
      label: '$label temperature',
      value: reading == null ? 'unavailable' : '${reading.round()} degrees',
      child: SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: reading ?? min),
          duration: const Duration(milliseconds: 750),
          curve: Curves.easeOutCubic,
          builder: (context, shown, _) => TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: color),
            duration: const Duration(milliseconds: 300),
            builder: (context, tint, _) => CustomPaint(
              painter: _RingPainter(
                fraction: reading == null ? 0 : ((shown - min) / (max - min)).clamp(0, 1),
                limit: ((limit - min) / (max - min)).clamp(0, 1),
                peak: peak == null ? null : ((peak! - min) / (max - min)).clamp(0, 1),
                color: tint ?? color,
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: Rig.label(Rig.dim).copyWith(fontSize: size * 0.065)),
                    SizedBox(height: size * 0.035),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          reading == null ? '--' : shown.round().toString(),
                          style: Rig.figure(size * 0.3, color: reading == null ? Rig.faint : Rig.ink),
                        ),
                        if (reading != null) Padding(
                          padding: EdgeInsets.only(top: size * 0.025, left: size * 0.01),
                          child: Text(
                            '°C',
                            style: Rig.figure(size * 0.085, color: tint ?? color, weight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    if (detail != null) ...[
                      SizedBox(height: size * 0.04),
                      Text(
                        detail!,
                        style: Rig.figure(size * 0.068, color: Rig.dim, weight: FontWeight.w600)
                            .copyWith(letterSpacing: 0),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.fraction, required this.limit, required this.peak, required this.color});
  final double fraction;
  final double limit;
  final double? peak;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final stroke = radius * 0.085;
    final ring = radius - stroke / 2 - radius * 0.1;
    final rect = Rect.fromCircle(center: center, radius: ring);

    // Tick bezel: 54 fine ticks, every 9th long.
    final tick = Paint()
      ..strokeCap = StrokeCap.butt
      ..strokeWidth = math.max(1, radius * 0.012);
    const ticks = 54;
    for (var i = 0; i <= ticks; i++) {
      final t = i / ticks;
      final angle = _start + _sweep * t;
      final major = i % 9 == 0;
      final outer = radius - radius * 0.005;
      final inner = outer - radius * (major ? 0.075 : 0.04);
      tick.color = t <= fraction ? color.withValues(alpha: major ? 0.9 : 0.55) : (major ? Rig.faint : Rig.rule);
      final dir = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(center + dir * inner, center + dir * outer, tick);
    }

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = Rig.track;
    canvas.drawArc(rect, _start, _sweep, false, track);

    if (fraction > 0.001) {
      final arc = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.save();
      // SweepGradient is defined from angle 0; rotate canvas so it starts at the opening.
      canvas.translate(center.dx, center.dy);
      canvas.rotate(_start);
      canvas.translate(-center.dx, -center.dy);
      arc.shader = SweepGradient(
        colors: [color.withValues(alpha: 0.3), color],
        stops: [0, math.max(fraction * 0.75, 0.01)],
      ).createShader(rect);
      canvas.drawArc(rect, 0, _sweep * fraction, false, arc);
      canvas.restore();

      // Bright head at the reading.
      final head = _start + _sweep * fraction;
      canvas.drawCircle(
        center + Offset(math.cos(head), math.sin(head)) * ring,
        stroke * 0.28,
        Paint()..color = Rig.carbon,
      );
    }

    // Limit notch across the track.
    final limitAngle = _start + _sweep * limit;
    final limitDir = Offset(math.cos(limitAngle), math.sin(limitAngle));
    canvas.drawLine(
      center + limitDir * (ring - stroke * 0.95),
      center + limitDir * (ring + stroke * 0.95),
      Paint()
        ..color = Rig.hot
        ..strokeWidth = math.max(2, radius * 0.022)
        ..strokeCap = StrokeCap.round,
    );

    // Session peak: a small hollow marker just inside the track.
    if (peak != null && peak! - fraction > 0.025) {
      final a = _start + _sweep * peak!;
      canvas.drawCircle(
        center + Offset(math.cos(a), math.sin(a)) * (ring - stroke * 1.25),
        radius * 0.022,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, radius * 0.012)
          ..color = Rig.dim,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.limit != limit || old.peak != peak || old.color != color;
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
/// right edge instead of popping in.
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
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('HISTORY · 2 MIN', style: Rig.label()),
            const Spacer(),
            _Legend(color: Rig.ink, text: 'CPU'),
            const SizedBox(width: 14),
            _Legend(color: Rig.volt, text: 'GPU'),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: widget.height,
          child: RepaintBoundary(
            child: CustomPaint(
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
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text});
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 14, height: 3, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
      const SizedBox(width: 6),
      Text(text, style: Rig.label(Rig.dim)),
    ],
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

  @override
  void paint(Canvas canvas, Size size) {
    const gutter = 30.0;
    final plot = Rect.fromLTWH(0, 4, size.width - gutter, size.height - 8);
    double y(double c) => plot.bottom - ((c.clamp(lo, hi) - lo) / (hi - lo)) * plot.height;

    final grid = Paint()
      ..color = Rig.rule
      ..strokeWidth = 1;
    final text = TextPainter(textDirection: TextDirection.ltr);
    for (final c in [40.0, 60.0, 80.0, 100.0]) {
      final yy = y(c);
      canvas.drawLine(Offset(plot.left, yy), Offset(plot.right, yy), grid);
      text.text = TextSpan(text: '${c.round()}°', style: Rig.figure(10, color: Rig.faint, weight: FontWeight.w600));
      text.layout();
      text.paint(canvas, Offset(plot.right + 6, yy - text.height / 2));
    }
    // 30-second vertical rules that scroll with the data.
    final shown = now.value.subtract(const Duration(milliseconds: 1100));
    final spanMs = window.inMilliseconds;
    double x(DateTime at) => plot.right - shown.difference(at).inMilliseconds / spanMs * plot.width;
    final epoch = shown.millisecondsSinceEpoch;
    for (var ms = epoch - epoch % 30000; ms > epoch - spanMs; ms -= 30000) {
      final xx = x(DateTime.fromMillisecondsSinceEpoch(ms));
      canvas.drawLine(Offset(xx, plot.top), Offset(xx, plot.bottom), grid..color = Rig.track);
    }
    grid.color = Rig.rule;

    void limitLine(double c, Color color) {
      final yy = y(c);
      final dash = Paint()
        ..color = color.withValues(alpha: 0.7)
        ..strokeWidth = 1.2;
      for (var xx = plot.left; xx < plot.right; xx += 9) {
        canvas.drawLine(Offset(xx, yy), Offset(math.min(xx + 4, plot.right), yy), dash);
      }
    }

    limitLine(gpuLimit, Rig.hot);
    if ((cpuLimit - gpuLimit).abs() > 0.5) limitLine(cpuLimit, Rig.hot.withValues(alpha: 0.6));

    canvas.save();
    canvas.clipRect(plot);
    void series(double? Function(HistoryPoint) pick, Color color, {bool fill = false}) {
      final path = Path();
      final area = Path();
      var open = false;
      double? firstX, lastX;
      for (final p in points) {
        final v = pick(p);
        final xx = x(p.at);
        if (v == null) {
          open = false;
          continue;
        }
        if (!open) {
          path.moveTo(xx, y(v));
          if (fill && firstX == null) {
            area.moveTo(xx, plot.bottom);
            firstX = xx;
          }
          if (fill) area.lineTo(xx, y(v));
          open = true;
        } else {
          path.lineTo(xx, y(v));
          if (fill) area.lineTo(xx, y(v));
        }
        lastX = xx;
      }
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
              colors: [color.withValues(alpha: 0.18), color.withValues(alpha: 0)],
            ).createShader(plot),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }

    series((p) => p.cpu, Rig.ink.withValues(alpha: 0.85));
    series((p) => p.gpu, Rig.volt, fill: true);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GraphPainter old) =>
      old.points != points || old.cpuLimit != cpuLimit || old.gpuLimit != gpuLimit;
}

/// Compact reading: label, big figure with unit, optional fill bar.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.unit = '',
    this.fraction,
    this.note,
    this.accent = Rig.volt,
    this.dense = false,
  });

  final String label;
  final String? value;
  final String unit;
  final double? fraction;
  final String? note;
  final Color accent;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final missing = value == null;
    return Semantics(
      label: label,
      value: missing ? 'unavailable' : '$value $unit',
      child: Container(
        padding: dense ? const EdgeInsets.fromLTRB(12, 10, 12, 10) : const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: Rig.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Rig.rule),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                // The label always wins; a note only takes leftover room.
                Text(label, style: Rig.label(), maxLines: 1),
                if (note != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      note!,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Rig.figure(11, color: Rig.faint, weight: FontWeight.w600).copyWith(letterSpacing: 0),
                    ),
                  ),
                ],
              ],
            ),
            SizedBox(height: dense ? 6 : 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(missing ? '--' : value!, style: Rig.figure(dense ? 24 : 28, color: missing ? Rig.faint : Rig.ink)),
                  if (!missing && unit.isNotEmpty) ...[
                    const SizedBox(width: 3),
                    Text(unit, style: Rig.figure(dense ? 12 : 13, color: Rig.dim, weight: FontWeight.w700).copyWith(letterSpacing: 0)),
                  ],
                ],
              ),
            ),
            SizedBox(height: dense ? 8 : 10),
            _Bar(fraction: fraction, color: accent),
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.color});
  final double? fraction;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 4,
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: (fraction ?? 0).clamp(0, 1)),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (context, f, _) => CustomPaint(
        size: const Size(double.infinity, 4),
        painter: _BarPainter(f, fraction == null ? Rig.track : color),
      ),
    ),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.f, this.color);
  final double f;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = Rig.track);
    if (f > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width * f, size.height), r),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.f != f || old.color != color;
}

/// Per-core load as a row of slim equaliser bars.
class CoreStrip extends StatelessWidget {
  const CoreStrip({super.key, required this.loads, this.height = 44});
  final List<double> loads;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (loads.isEmpty) return const SizedBox.shrink();
    return Semantics(
      label: '${loads.length} CPU threads',
      value: 'busiest ${loads.reduce(math.max).round()} percent',
      child: SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < loads.length; i++) ...[
              if (i > 0) const SizedBox(width: 3),
              Expanded(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: (loads[i] / 100).clamp(0, 1)),
                  duration: const Duration(milliseconds: 600),
                  curve: Curves.easeOutCubic,
                  builder: (context, f, _) => CustomPaint(
                    size: Size.infinite,
                    painter: _CorePainter(f),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CorePainter extends CustomPainter {
  _CorePainter(this.f);
  final double f;

  @override
  void paint(Canvas canvas, Size size) {
    const r = Radius.circular(1.5);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = Rig.track);
    final h = math.max(2.0, size.height * f);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, size.height - h, size.width, h), r),
      Paint()..color = f > 0.9 ? Rig.warm : Rig.volt.withValues(alpha: 0.35 + 0.65 * f),
    );
  }

  @override
  bool shouldRepaint(_CorePainter old) => old.f != f;
}

/// Small pulsing status dot.
class LiveDot extends StatefulWidget {
  const LiveDot({super.key, required this.color, this.pulsing = true});
  final Color color;
  final bool pulsing;

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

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
    dimension: 18,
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
        3.5 + 5.5 * Curves.easeOut.transform(t),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = color.withValues(alpha: (1 - t) * 0.8),
      );
    }
    canvas.drawCircle(c, 3.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_DotPainter old) => old.t != t || old.color != color;
}

String formatRate(double? bytesPerSecond) {
  if (bytesPerSecond == null) return '--';
  final bits = bytesPerSecond * 8;
  if (bits >= 1e9) return '${(bits / 1e9).toStringAsFixed(1)} Gb/s';
  if (bits >= 1e6) return '${(bits / 1e6).toStringAsFixed(bits >= 1e8 ? 0 : 1)} Mb/s';
  if (bits >= 1e3) return '${(bits / 1e3).toStringAsFixed(0)} kb/s';
  return '${bits.toStringAsFixed(0)} b/s';
}

String formatGb(double? mb) => mb == null ? '--' : (mb / 1024).toStringAsFixed(1);
