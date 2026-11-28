import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// The app mark set small beside its name.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Rig Monitor',
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(dimension: size, child: const CustomPaint(painter: MarkPainter())),
        SizedBox(width: size * 0.45),
        Text('Rig Monitor', style: Rig.figure(size * 0.68, weight: FontWeight.w600).copyWith(letterSpacing: 0)),
      ],
    ),
  );
}

/// Same drawing as the launcher icon (tool/make_icons.ps1): an open dial
/// whose coolant arc stops a little past half.
class MarkPainter extends CustomPainter {
  const MarkPainter();

  static const start = math.pi * 0.75;
  static const sweep = math.pi * 1.5;
  static const filled = 0.62;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final stroke = r * 0.24;
    // Dropped slightly so the open dial looks centred, as in the icon.
    final c = size.center(Offset.zero) + Offset(0, r * 0.1);
    final rect = Rect.fromCircle(center: c, radius: r - stroke / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, start, sweep, false, p..color = const Color(0xFF2A3038));
    canvas.drawArc(rect, start, sweep * filled, false, p..color = Rig.accent);
  }

  @override
  bool shouldRepaint(MarkPainter old) => false;
}
