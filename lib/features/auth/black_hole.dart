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

void _place(Canvas c, Size size) {
  c.translate(
    size.width * .5,
    size.height * (size.height < size.width ? .565 : .5),
  );
  c.rotate(-.295);
  c.scale(math.min(size.width * .228, size.height * .35));
}

// The rear disk follows the photon ring before flattening into the jets.
// Keeping the front plane almost straight avoids a second wave across the core.
double _edgeRise(double d) => 1 - math.exp(-math.max(0, d - 1.12) * 3);
Offset _orbitPoint(double x, double band, bool rear, double seed) {
  final d = x.abs();
  final r = 1.115 + band * .29;
  final edge = r * .86;
  final t = math.max(0.0, d - edge);
  final bend = d < edge
      ? math.sqrt(r * r - d * d)
      : r * .51 * math.exp(-3.31 * t / r - 5 * t * t);
  final flare = math.exp(-math.pow((d - 1.12) * 4, 2));
  final noise =
      math.sin(seed + x * 13) * .45 +
      math.sin(x * 31 + seed * 4) * .32 +
      math.sin(x * 59 - seed * 3) * .18 +
      math.sin(x * 112 + seed) * .1;
  final ripple =
      noise * (.004 + band.abs() * .012 + flare * .034) +
      math.sin(5 * x + seed) * (.012 + .095 * band.abs());
  final y = rear
      ? -bend - .035 + .205 * _edgeRise(d) + band * .11 * (1 - math.exp(-d * d))
      : .31 - .028 * x * x + band * (.14 + .045 * d);
  return Offset(x, y + ripple);
}

Path _arc(
  double from,
  double to,
  int steps,
  double band,
  bool rear,
  double seed,
) {
  final path = Path();
  for (var i = 0; i <= steps; i++) {
    final p = _orbitPoint(from + (to - from) * i / steps, band, rear, seed);
    if (i == 0) {
      path.moveTo(p.dx, p.dy);
    } else {
      path.lineTo(p.dx, p.dy);
    }
  }
  return path;
}

class _Sky extends CustomPainter {
  const _Sky();
  @override
  void paint(Canvas c, Size size) {
    final random = math.Random(81);
    final paint = Paint();
    for (var i = 0; i < 75; i++) {
      paint.color = Colors.white.withValues(
        alpha: .06 + random.nextDouble() * .38,
      );
      c.drawCircle(
        Offset(
          random.nextDouble() * size.width,
          random.nextDouble() * size.height,
        ),
        .18 + random.nextDouble() * .36,
        paint,
      );
    }
    c.save();
    _place(c, size);
    void glow(Offset center, double radius, double strength) {
      final bounds = Rect.fromCircle(center: center, radius: radius);
      c.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withValues(alpha: strength),
              Colors.white.withValues(alpha: strength * .22),
              Colors.transparent,
            ],
            stops: const [0, .42, 1],
          ).createShader(bounds),
      );
    }

    final halo = Rect.fromCircle(center: Offset.zero, radius: 1.7);
    c.drawCircle(
      Offset.zero,
      1.7,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Colors.transparent,
            Color(0x32FFFFFF),
            Color(0x10FFFFFF),
            Colors.transparent,
          ],
          stops: [.55, .615, .695, 1],
        ).createShader(halo),
    );
    final pen = Paint()..style = PaintingStyle.stroke;
    for (final rear in [true, false]) {
      if (!rear) {
        c.drawCircle(Offset.zero, 1, Paint()..color = Colors.black);
        for (var j = 0; j < 32; j++) {
          pen
            ..shader = const SweepGradient(
              colors: [
                Colors.transparent,
                Colors.white24,
                Colors.white,
                Colors.white24,
                Colors.transparent,
                Colors.transparent,
              ],
              stops: [0, .12, .25, .38, .50, 1],
            ).createShader(halo)
            ..color = Colors.white.withValues(alpha: .72 / (1 + j * 1.1))
            ..strokeWidth = .004;
          c.drawArc(
            Rect.fromCircle(center: Offset.zero, radius: 1.092 + .0016 * j),
            .12,
            2.9,
            false,
            pen,
          );
        }
        pen
          ..shader = null
          ..strokeWidth = .006
          ..color = Colors.white.withValues(alpha: .22);
        c.drawCircle(Offset.zero, 1, pen);
        glow(const Offset(.08, 1.09), .31, .16);
      }
      final base = _arc(-3, 3, 440, 0, rear, 0);
      for (var j = 1; j <= 15; j++) {
        pen
          ..color = Colors.white.withValues(alpha: rear ? .020 : .029)
          ..strokeWidth = j * .022;
        c.drawPath(base, pen);
      }
      for (var i = 0; i < 420; i++) {
        final u = random.nextDouble() * 2 - 1;
        final band = u * u * u * (rear && u < 0 ? 1.95 : 1);
        final seed = random.nextDouble() * _tau;
        final strength =
            (.009 + random.nextDouble() * .062) * (1 - .45 * u.abs());
        pen
          ..strokeWidth = .0015 + random.nextDouble() * .008
          ..color = Colors.white.withValues(alpha: strength);
        c.drawPath(_arc(-3, 3, 440, band, rear, seed), pen);
      }
      if (rear) {
        glow(const Offset(1.17, -.10), .66, .72);
        glow(const Offset(1.17, -.13), .29, .95);
        glow(const Offset(.83, -.76), .42, .44);
        glow(const Offset(-1.17, -.19), .24, .28);
      } else {
        glow(const Offset(.6, .29), .35, .25);
      }
    }
    c.restore();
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
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 110; i++) {
      final seed = i * 2.399963;
      final u = math.sin(seed * 7.3);
      final rear = i.isEven;
      final x =
          ((phase.value * (2 + i % 3) + seed) % 1 - .5) * 7 * (rear ? -1 : 1);
      final path = _arc(
        x,
        x + .12 + .48 * u.abs(),
        36,
        u * u * u * .78,
        rear,
        seed,
      );
      final intensity =
          (.1 + .34 * (.5 + .5 * math.cos(seed + x * 4))) * (1 - .66 * u.abs());
      pen
        ..color = Colors.white.withValues(alpha: intensity * .13)
        ..strokeWidth = .032;
      canvas.drawPath(path, pen);
      pen
        ..color = Colors.white.withValues(alpha: intensity)
        ..strokeWidth = .006;
      canvas.drawPath(path, pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Streams old) => phase != old.phase;
}
