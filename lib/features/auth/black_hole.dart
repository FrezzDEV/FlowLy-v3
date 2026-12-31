import '../../core/settings/playback_settings.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// Full-width artwork for the two settings headers. Let the disk run all
/// the way to the screen edges and fade only the top and bottom of the sky.
class BlackHoleBanner extends StatelessWidget {
  const BlackHoleBanner({super.key, this.caption});
  final Widget? caption;
  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.bottomLeft,
    children: [
      const AspectRatio(aspectRatio: 1.36, child: BlackHole()),
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: const [
                Colors.black,
                Colors.transparent,
                Colors.transparent,
                Colors.black,
              ],
              stops: [0, .12, caption == null ? .87 : .62, 1],
            ),
          ),
        ),
      ),
      if (caption != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: caption!,
        ),
    ],
  );
}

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

  // Share one clock for the disk, the ring and the falling dust. Avoid
  // rebuilding the filament mesh at the full refresh rate of 120 Hz phones.
  final _frame = ValueNotifier<double>(0);
  late final _streams = _Streams(_frame);

  void _sample() {
    const frames = 16 * 60;
    _frame.value = (_orbit.value * frames).floor() / frames;
  }

  bool _still = false;
  @override
  void initState() {
    super.initState();
    _orbit.addListener(_sample);
    PlaybackSettings.instance.addListener(_motionChanged);
  }

  void _motionChanged() {
    if (mounted) setState(_updateMotion);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  void _updateMotion() {
    _still =
        MediaQuery.disableAnimationsOf(context) ||
        !PlaybackSettings.instance.particles ||
        PlaybackSettings.instance.reduceMotion;
    if (_still) {
      _orbit.stop();
    } else if (!_orbit.isAnimating) {
      _orbit.repeat();
    }
  }

  @override
  void dispose() {
    PlaybackSettings.instance.removeListener(_motionChanged);
    _orbit.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final still = _still;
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
              color: still ? null : const Color(0xffadadad),
              colorBlendMode: BlendMode.modulate,
              frameBuilder: (_, image, frame, _) {
                if (frame == null || still) return image;
                return Stack(
                  alignment: Alignment.center,
                  fit: StackFit.expand,
                  children: [
                    // Keep only the diffuse halo beneath the moving filaments.
                    RepaintBoundary(
                      child: ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(
                          sigmaX: side / 740,
                          sigmaY: side / 740,
                        ),
                        child: image,
                      ),
                    ),
                    RepaintBoundary(child: CustomPaint(painter: _streams)),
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

/// Sample the visible orbits once, in a 720-unit square. The normal to each
/// orbit lets particles stay in their own lanes around the bends.
class _Orbit {
  _Orbit(Path curve) {
    final metric = curve.computeMetrics().first;
    length = metric.length.ceil();
    samples = Float32List((length + 1) * 4);
    for (var i = 0; i <= length; i++) {
      final t = metric.getTangentForOffset(i * metric.length / length)!;
      final k = i * 4;
      samples[k] = t.position.dx;
      samples[k + 1] = t.position.dy;
      samples[k + 2] = -t.vector.dy;
      samples[k + 3] = t.vector.dx;
    }
  }
  late final int length;
  late final Float32List samples;
}

class _Thread {
  _Thread(
    this.orbit,
    this.lane,
    this.width,
    this.alpha,
    this.cycles,
    this.offset,
    this.seed,
    this.extent,
    this.steps,
  );
  final _Orbit orbit;
  final double lane, width, alpha, offset, seed, extent;
  final int cycles, steps;
}

/// Each luminous filament is a tapered ribbon behind a moving particle.
/// Vertex alpha falls off from the bright spine to both transparent edges.
class _Streams extends CustomPainter {
  _Streams(this.phase) : super(repaint: phase) {
    final random = math.Random(42);
    var vertices = 0;
    void emit(
      Path path,
      int count,
      double spread,
      double brightness, {
      double speed = 1,
      double inward = 1,
    }) {
      final orbit = _Orbit(path);
      for (var i = 0; i < count; ++i) {
        final u = random.nextDouble() * 2 - 1;
        final lane = u * u.abs() * spread * (u < 0 ? inward : 1.0);
        final spark = i % 4 == 0;
        final diffuse = i % 5 == 1 && !spark;
        final extent = spark
            ? 5 + random.nextDouble() * 15
            : 36 + random.nextDouble() * (diffuse ? 156 : 100);
        final steps = (extent / 5).ceil() + 3;
        final width = diffuse
            ? 6.0 + random.nextDouble() * 11
            : 1.0 + random.nextDouble() * 1.6;
        final alpha =
            brightness *
            (1 - .72 * u.abs()) *
            (spark
                ? 1.13
                : diffuse
                ? .15
                : .74) *
            (.5 + random.nextDouble());
        final cycles =
            (16 * speed * (140 + 190 * random.nextDouble()) / orbit.length)
                .round();
        _threads.add(
          _Thread(
            orbit,
            lane,
            width,
            alpha,
            cycles,
            random.nextDouble(),
            random.nextDouble() * 2 * math.pi,
            extent,
            steps,
          ),
        );
        vertices += (steps + 1) * 3;
      }
    }

    // The near and far sides travel in opposite directions.
    emit(
      Path()
        ..moveTo(-50, 458)
        ..cubicTo(54, 512, 291, 468, 465, 407)
        ..cubicTo(571, 370, 676, 343, 778, 296),
      285,
      43,
      .75,
      inward: .68,
    );
    emit(
      Path()
        ..moveTo(775, 264)
        ..cubicTo(526, 383, 572, 307, 480, 242)
        ..cubicTo(372, 155, 224, 192, 170, 328)
        ..cubicTo(129, 426, 58, 401, -54, 478),
      285,
      54,
      .62,
      inward: .24,
    );
    // The narrow return arc below the shadow, and the left-hand fold.
    emit(
      Path()
        ..moveTo(220, 485)
        ..cubicTo(310, 606, 476, 568, 515, 415),
      80,
      9,
      .35,
      speed: .58,
    );
    emit(
      Path()
        ..moveTo(167, 337)
        ..cubicTo(120, 432, 47, 436, 251, 466),
      68,
      17,
      .48,
      speed: .7,
    );
    emit(
      Path()
        ..moveTo(-50, 601)
        ..cubicTo(161, 451, 399, 443, 775, 306),
      125,
      53,
      .25,
      speed: .83,
      inward: .15,
    );
    emit(
      Path()
        ..moveTo(618, 275)
        ..cubicTo(517, 188, 457, 89, 351, 112)
        ..cubicTo(232, 121, 175, 313, 79, 368),
      95,
      48,
      .15,
      speed: .67,
    );

    // A second stream curls into the bright right-hand caustic.
    emit(
      Path()
        ..moveTo(745, 245)
        ..cubicTo(591, 315, 562, 386, 508, 281)
        ..cubicTo(480, 232, 394, 179, 306, 207),
      92,
      28,
      .54,
      inward: .5,
    );
    _points = Float32List(vertices * 2);
    _colors = Int32List(vertices);
    assert(vertices <= 65536);
    _indices = Uint16List((vertices ~/ 3 - _threads.length) * 12);
    var vertex = 0;
    var index = 0;
    for (final f in _threads) {
      for (var j = 0; j < f.steps; j++) {
        for (final offset in const [0, 1, 3, 1, 4, 3, 1, 2, 4, 2, 5, 4]) {
          _indices[index++] = vertex + offset;
        }
        vertex += 3;
      }
      vertex += 3;
    }
  }

  final ValueNotifier<double> phase;
  final _threads = <_Thread>[];
  late final Float32List _points;
  late final Int32List _colors;
  late final Uint16List _indices;
  final _paint = Paint()..blendMode = BlendMode.plus;

  static const _turn = 2 * math.pi;
  final _dust = Paint()..strokeCap = StrokeCap.round;
  final _light = Paint()..blendMode = BlendMode.plus;
  final _rim = Paint()
    ..blendMode = BlendMode.plus
    ..style = PaintingStyle.stroke
    ..shader = ui.Gradient.sweep(
      Offset.zero,
      const [
        Color(0x00ffffff),
        Color(0xd0ffffff),
        Color(0x28ffffff),
        Color(0x00ffffff),
      ],
      const [0, .05, .36, 1],
      TileMode.clamp,
      0,
      1.25,
    );
  final _halo = ui.Gradient.radial(
    Offset.zero,
    1,
    const [
      Color(0xd0ffffff),
      Color(0x44ffffff),
      Color(0x0cffffff),
      Color(0x00ffffff),
    ],
    const [0, .12, .52, 1],
  );

  // Match the ellipse of the shadow in the 720-unit artwork. Dust spirals
  // faster as it approaches the photon ring and fades before crossing it.
  void _infall(Canvas canvas, double time) {
    canvas.save();
    canvas.translate(359, 382);
    canvas.scale(1, 1.035);
    for (var i = 0; i < 108; i++) {
      final u = (time * (2 + i % 3) + i * .618034) % 1;
      final r = 170 + (1 - u) * (235 + i % 9 * 10);
      final angle = i * 2.4 - u * (1.2 + 2.8 * u * u);
      final envelope = math.sin(math.pi * u);
      final size = i % 7 == 0 ? 2.4 : 1.3;
      final energy = envelope * (.45 + .24 * math.cos(12 * angle + i));
      final head = Offset.fromDirection(angle, r);
      final tail = Offset.fromDirection(angle + .003 + u * u * .046, r + 1.4);
      _dust
        ..strokeWidth = size
        ..color = Colors.white.withValues(alpha: energy);
      canvas.drawLine(tail, head, _dust);
    }

    // Stagger the short arcs. The slower outer rim catches a broad glow,
    // while the inner filaments briefly line up at the bright right fold.
    _light.shader = _halo;
    for (var i = 0; i < 5; i++) {
      final r = 163.0 + i * 3.4;
      final angle = i * 2.47 - _turn * time * (6 - i);
      final strength = .52 + .32 * math.cos(angle + .55);
      canvas.save();
      canvas.rotate(angle);
      _rim
        ..strokeWidth = i.isEven ? 1.8 : .85
        ..color = Colors.white.withValues(alpha: strength);
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: r),
        0,
        1.25,
        false,
        _rim,
      );
      canvas.translate(r, 0);
      canvas.scale(13 + i * 2.0, 32 + i * 6.0);
      _light.color = Colors.white.withValues(alpha: strength);
      canvas.drawCircle(Offset.zero, 1, _light);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final time = phase.value;
    final surge = _turn * time * 3;
    var k = 0;
    for (final f in _threads) {
      final orbit = f.orbit;
      final samples = orbit.samples;
      final t = (time * f.cycles + f.offset) % 1;
      // Travel an extra tail length so the last particle disappears before
      // wrapping. All speeds complete whole passes per animation period.
      final head = t * (orbit.length + f.extent);
      final angle = t * 2 * math.pi + f.seed;
      // A broad pulse travels along neighbouring lanes together, distinct
      // from the high-frequency glints of individual particles.
      final wave = .5 + .5 * math.cos(_turn * t - surge + f.lane * .018);
      final brightness =
          f.alpha * (.64 + .24 * math.sin(angle * 4) + .68 * wave * wave);
      final lane = f.lane + math.sin(angle * 3) * (1.5 + f.lane.abs() * .13);
      for (var j = 0; j <= f.steps; ++j) {
        final u = j / f.steps;
        final d = (head - u * f.extent).clamp(0.0, orbit.length - .001);
        final i = d.toInt();
        final a = d - i;
        final b = 1 - a;
        final index = i * 4;
        final nx = samples[index + 2] * b + samples[index + 6] * a;
        final ny = samples[index + 3] * b + samples[index + 7] * a;
        final shift =
            lane +
            math.min(1.0, f.extent / 60) *
                ((.9 + f.lane.abs() * .064) * math.sin(angle + u * 5) +
                    .31 * math.sin(3 * angle + 13 * u));
        final x = samples[index] * b + samples[index + 4] * a + nx * shift;
        final y = samples[index + 1] * b + samples[index + 5] * a + ny * shift;
        final fade = math.min(1.0, math.min(d, orbit.length - d) / 45);
        final taper = math.min(1.0, u * 8) * (1 - u);
        final radius = f.width * math.sqrt(taper);
        final alpha = (255 * brightness * taper * fade).round().clamp(0, 255);
        _colors[k + 1] = (alpha << 24) | 0xffffff;
        _points[2 * k] = x - nx * radius;
        _points[2 * k + 1] = y - ny * radius;
        _points[2 * k + 2] = x;
        _points[2 * k + 3] = y;
        _points[2 * k + 4] = x + nx * radius;
        _points[2 * k + 5] = y + ny * radius;
        k += 3;
      }
    }
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _points,
      colors: _colors,
      indices: _indices,
    );
    canvas.save();
    canvas.scale(size.width / 720);
    _infall(canvas, time);
    canvas.drawVertices(mesh, BlendMode.dst, _paint);
    canvas.restore();
    mesh.dispose();
  }

  @override
  bool shouldRepaint(_Streams old) => phase != old.phase;
}
