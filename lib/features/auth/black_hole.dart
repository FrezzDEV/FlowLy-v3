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
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      alignment: Alignment.center,
      fit: StackFit.expand,
      children: [
        const RepaintBoundary(child: CustomPaint(painter: _Sky())),
        RepaintBoundary(child: CustomPaint(painter: _Streams(_orbit))),
      ],
    ),
  );
}

const _tau = math.pi * 2;

double _place(Canvas canvas, Size size) {
  final r = math.min(size.width * .235, size.height * .268);
  canvas.translate(size.width / 2, size.height * .52);
  canvas.rotate(-.235);
  canvas.scale(r);
  return r;
}

// The rear half is bent over the shadow. The near half crosses in front.
Offset _point(double a, double band) {
  final x = math.cos(a);
  final y = math.sin(a);
  final lens = math.exp(-x * x * 10);
  return Offset(
    x * (3.35 + band * .45),
    y > 0
        ? y * (.14 + band * .16 + .26 * lens)
        : y * (.12 + band * .1 + (.96 + band * .35) * lens),
  );
}

class _Sky extends CustomPainter {
  const _Sky();

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(361);
    final brush = Paint();
    for (var i = 0; i < 150; i++) {
      brush.color = Colors.white.withValues(alpha: .08 + rng.nextDouble() * .56);
      canvas.drawCircle(
        Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height),
        .17 + rng.nextDouble() * .47,
        brush,
      );
    }
    canvas.save();
    final radius = _place(canvas, size);
    if (radius <= 0) {
      canvas.restore();
      return;
    }
    canvas.drawCircle(Offset.zero, 1.85, Paint()
      ..shader = const RadialGradient(
        colors: [Colors.transparent, Color(0x443C3D42), Colors.transparent],
        stops: [.50, .56, 1],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: 1.85)));
    canvas.drawCircle(Offset.zero, 1, Paint()..color = Colors.black);
    brush.style = PaintingStyle.stroke;
    for (var i = 0; i < 43; i++) {
      brush
        ..strokeWidth = .003 + i * .00018
        ..color = Colors.white.withValues(alpha: .52 / (i + 1));
      canvas.drawCircle(Offset.zero, 1 + i * .0028, brush);
    }
    for (var i = 0; i < 155; i++) {
      final u = rng.nextDouble() * 2 - 1;
      final band = u * u * u;
      final phase = rng.nextDouble() * _tau;
      final path = Path();
      for (var j = 0; j <= 320; j++) {
        final a = j * _tau / 320;
        final p = _point(a, band + .036 * math.sin(phase + a * 17));
        final y = p.dy + (.004 + band.abs() * .024) * math.sin(a * 29 + phase);
        if (j == 0) {
          path.moveTo(p.dx, y);
        } else {
          path.lineTo(p.dx, y);
        }
      }
      brush
        ..strokeWidth = .003 + rng.nextDouble() * .012
        ..color = Colors.white.withValues(alpha: .024 + rng.nextDouble() * .095);
      canvas.drawPath(path, brush);
    }
    for (final a in [4.43, 5.01, 1.22]) {
      final center = _point(a, 0);
      final rect = Rect.fromCenter(center: center, width: .85, height: .5);
      canvas.drawOval(rect, Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: a == 5.01 ? .72 : .27),
            Colors.transparent,
          ],
        ).createShader(rect));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Sky oldDelegate) => false;
}

class _Streams extends CustomPainter {
  _Streams(this.phase) : super(repaint: phase);
  final Animation<double> phase;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    _place(canvas, size);
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path();
    for (var i = 0; i < 115; i++) {
      final seed = i * 2.39996;
      final u = math.sin(seed * 3.21);
      final band = u * u * u * .84;
      // Integer revolutions keep the loop continuous at phase 1.
      final angle = seed + phase.value * _tau * (i % 3 + 1);
      final bright = .5 + .5 * math.cos(angle - 5.1);
      final length = .055 + .31 * (.5 + .5 * math.cos(seed));
      path.reset();
      for (var j = 0; j <= 20; j++) {
        final a = angle - length * j / 20;
        final p = _point(a, band + .055 * math.sin(a * 14 + seed));
        if (j == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      final alpha = (.10 + .60 * bright) * (1 - band.abs() * .8);
      brush
        ..color = Colors.white.withValues(alpha: alpha * .12)
        ..strokeWidth = .038;
      canvas.drawPath(path, brush);
      brush
        ..color = Colors.white.withValues(alpha: alpha)
        ..strokeWidth = .004 + .006 * bright;
      canvas.drawPath(path, brush);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Streams oldDelegate) => phase != oldDelegate.phase;
}
