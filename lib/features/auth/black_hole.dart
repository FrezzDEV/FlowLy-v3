import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// The disk and the lensed back of the disk share a single orbital phase.
class BlackHole extends StatefulWidget {
  const BlackHole({super.key});

  @override
  State<BlackHole> createState() => _BlackHoleState();
}

class _BlackHoleState extends State<BlackHole>
    with SingleTickerProviderStateMixin {
  late final AnimationController _orbit = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 16),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _orbit.stop();
    } else if (!_orbit.isAnimating) {
      _orbit.repeat();
    }
  }

  @override
  void dispose() {
    _orbit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // The source is square. Crop the empty sky on short forms without
      // stretching the horizon or clipping the lower photon ring.
      final side = math.min(box.maxWidth, box.maxHeight * 1.5);
      final centerY =
          box.maxHeight * (box.maxHeight < box.maxWidth ? .54 : .50);
      return Stack(
        alignment: Alignment.center,
        fit: StackFit.expand,
        children: [
          Positioned(
            left: (box.maxWidth - side) / 2,
            top: centerY - side * .527,
            width: side,
            height: side,
            child: Image.asset(
              'assets/auth/black_hole.png',
              excludeFromSemantics: true,
              frameBuilder: (_, image, frame, _) {
                if (frame == null) return const SizedBox.shrink();
                return Stack(
                  alignment: Alignment.center,
                  fit: StackFit.expand,
                  children: [
                    RepaintBoundary(child: image),
                    RepaintBoundary(
                      child: CustomPaint(painter: _Streams(_orbit)),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      );
    },
  );
}

/// Centerlines of the foreground and lensed rear bands in source pixels.
/// Only the light moves. Each trail completes an integer number of passes
/// before the 16-second loop repeats.
class _Streams extends CustomPainter {
  _Streams(this.phase) : super(repaint: phase);
  final Animation<double> phase;

  static final _front =
      (Path()
            ..moveTo(-250, 784)
            ..cubicTo(30, 883, 264, 855, 560, 785)
            ..cubicTo(920, 705, 1260, 545, 1504, 422))
          .computeMetrics()
          .first;

  static final _rear =
      (Path()
            ..moveTo(-250, 922)
            ..cubicTo(65, 706, 207, 773, 304, 557)
            ..cubicTo(425, 308, 731, 268, 881, 488)
            ..cubicTo(942, 573, 943, 613, 1150, 542)
            ..lineTo(1504, 427))
          .computeMetrics()
          .first;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 1254);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 64; i++) {
      final band = i.isEven ? _front : _rear;
      final seed = i * 2.399963;
      final speed = (i.isEven ? 1 : -1) * (2 + i % 3);
      final t = (seed + phase.value * speed) % 1;
      final end = band.length * t;
      final length = 60 + 105 * math.sin(seed).abs();
      if (end < length) continue;
      final trail = band.extractPath(end - length, end);
      final shift = 21 * math.sin(seed * 7.3);
      final strength = .14 + .10 * math.sin(seed + t * math.pi * 6);
      canvas.save();
      canvas.translate(0, shift);
      pen
        ..strokeWidth = 9
        ..color = Colors.white.withValues(alpha: strength * .24);
      canvas.drawPath(trail, pen);
      pen
        ..strokeWidth = 1.5
        ..color = Colors.white.withValues(alpha: strength);
      canvas.drawPath(trail, pen);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Streams old) => phase != old.phase;
}
