part of 'glass_art.dart';

/// Render the glass silhouette once at the physical size of the widget.
class _Portrait extends CustomPainter {
  const _Portrait();
  static Path outline() => Path()
    ..moveTo(-100, 91)
    ..cubicTo(-97, 65, -91, 52, -63, 44)
    ..cubicTo(-34, 36, -24, 29, -23, 15)
    ..lineTo(-22, 5)
    ..quadraticBezierTo(-30, -4, -33, -19)
    ..cubicTo(-41, -23, -43, -42, -37, -42)
    ..cubicTo(-41, -71, -27, -89, 0, -89)
    ..cubicTo(27, -89, 41, -71, 37, -42)
    ..cubicTo(43, -42, 41, -23, 33, -19)
    ..quadraticBezierTo(30, -4, 22, 5)
    ..lineTo(23, 15)
    ..cubicTo(24, 29, 34, 36, 63, 44)
    ..cubicTo(91, 52, 97, 65, 100, 91);

  @override
  bool shouldRepaint(_Portrait old) => false;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.translate(size.width / 2, size.height / 2);
    c.scale(size.width / 340);
    c.translate(-20, 0);
    final outline = _Portrait.outline();
    final rim = ui.Gradient.linear(
      const Offset(-74, -40),
      const Offset(80, 6),
      [_white(.38), _white(1), _white(.5), _white(.58), _white(.22)],
      [0, .23, .51, .8, 1],
    );
    final s = _Scene(c, 0, Glass.delete);
    s.line(outline, 9, .35, blur: 7, shader: rim);
    c.drawPath(
      outline,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(-65, 0),
          const Offset(62, 0),
          const [
            Color(0xff101012),
            Color(0xff2a2a2c),
            Color(0xff070709),
            Colors.black,
          ],
          [0, .21, .47, 1],
        ),
    );
    c.save();
    c.clipPath(outline);
    // Thin reflected light on the skull, jaw, neck and collarbones.
    s.line(outline, 16, .39, blur: 5, shader: rim);
    s.line(outline, 6, .52, blur: 2, shader: rim);
    final jaw = Path()
      ..moveTo(-33, -19)
      ..cubicTo(-29, 1, -8, 17, 0, 17)
      ..quadraticBezierTo(12, 17, 26, 0);
    s.line(jaw, 9, .45, shader: rim, blur: 4);
    s.line(jaw, 1.1, .48, shader: rim);
    final collar = Path()
      ..moveTo(-86, 49)
      ..cubicTo(-41, 43, -19, 66, -4, 63)
      ..cubicTo(17, 63, 32, 45, 66, 48);
    s.line(collar, 7, .27, blur: 5, shader: rim);
    s.line(collar, 1, .3, shader: rim);
    c.restore();
    s.line(outline, 1.35, 1, shader: rim);
    s.line(outline, .55, .88, shader: rim);
    c.drawRect(
      const Rect.fromLTRB(-125, 68, 125, 108),
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, 68),
          const Offset(0, 91),
          const [Colors.transparent, Colors.black],
        ),
    );
    c.restore();
  }
}

class _PixelPortrait extends StatefulWidget {
  const _PixelPortrait(this.phase);
  final ValueListenable<double> phase;
  @override
  State<_PixelPortrait> createState() => _PixelPortraitState();
}

class _PixelPortraitState extends State<_PixelPortrait> {
  _PixelMap? _map;
  @override
  void dispose() {
    _map?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, box) {
      final ratio = MediaQuery.devicePixelRatioOf(ctx);
      final w = (box.maxWidth * ratio).round();
      final h = (box.maxHeight * ratio).round();
      if (w <= 0 || h <= 0) return const SizedBox.shrink();
      if (_map?.image.width != w || _map?.image.height != h) {
        _map?.dispose();
        _map = _PixelMap(w, h);
      }
      return CustomPaint(
        painter: _ScatterPainter(_map!, widget.phase),
        willChange: true,
      );
    },
  );
}

double _smooth(double progress) {
  final u = progress.clamp(0.0, 1.0);
  return u * u * (3 - 2 * u);
}

typedef _Fragment = ({
  double x,
  double y,
  double dx,
  double dy,
  double radius,
  double start,
  double speed,
  double opacity,
});

/// The silhouette and soft point texture are baked once at the display's
/// resolution. The only per-frame work is a batched set of particle transforms.
class _PixelMap {
  _PixelMap(int width, int height) {
    final scale = width / 340;
    final curve = _Portrait.outline().computeMetrics().first;
    final centre = curve.length / 2;
    final edge = curve.extractPath(centre - 12, curve.length);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const _Portrait().paint(canvas, Size(width.toDouble(), height.toDouble()));
    canvas.translate(150 * scale, height / 2);
    canvas.scale(scale);
    // Gradually dissolve the bright rim into dust. Do not darken the
    // undisturbed half of the portrait or leave a sharp line at the crown.
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
        ..shader = ui.Gradient.linear(
          const Offset(-12, 0),
          const Offset(28, 0),
          const [Colors.transparent, Colors.black],
        ),
    );
    final picture = recorder.endRecording();
    image = picture.toImageSync(width, height);
    picture.dispose();

    final stamp = ui.PictureRecorder();
    const origin = Offset(8, 8);
    Canvas(stamp).drawCircle(
      origin,
      8,
      Paint()
        ..shader = ui.Gradient.radial(
          origin,
          8,
          [Colors.white, _white(.92), _white(.27), _white(.05), _white(0)],
          [0, .23, .46, .72, 1],
        ),
    );
    final sprite = stamp.endRecording();
    dot = sprite.toImageSync(16, 16);
    sprite.dispose();

    final random = Random(84);
    double rand() => random.nextDouble();
    final count = (5500 * scale).round().clamp(5500, 14500);
    // Avoid a native path lookup per particle during first layout.
    final samples = ((centre + 10) * scale * 2).ceil();
    final rim = List.generate(
      samples,
      (i) => curve
          .getTangentForOffset(centre - 10 + (centre + 10) * i / samples)!
          .position,
    );
    for (int n = 0; n < count; n++) {
      final p = rim[(rand() * samples).floor()];
      final strength = _smooth((p.dx + 10) / 39) * _smooth((89 - p.dy) / 32);
      if (strength < .01) continue;
      final fine = rand() < .76;
      final spread = rand();
      // Loose wisps from the temple, jaw and collarbone travel further.
      // Each particle keeps its own direction for its entire lifetime.
      final band = min(
        (p.dy + 48).abs(),
        min((p.dy - 4).abs(), (p.dy - 47).abs()),
      );
      final plume = _smooth(1 - band / 24);
      final distance =
          (10 + spread * spread * (fine ? 100 : 76)) * (1 + plume * .67);
      final drift = (rand() + rand() - 1.52) * (.54 - plume * .16);
      // Sample a band across the edge, not a single row of emitters.
      final depth = rand() * rand() * 28;
      final radius = (fine ? .52 + rand() * .48 : .95 + rand() * .75) * scale;
      particles.add((
        x: (150 + p.dx - depth + rand() * 2) * scale,
        y: height / 2 + (p.dy + (rand() - .5) * (4 + depth)) * scale,
        dx: distance * scale,
        dy: drift * distance * scale,
        radius: radius,
        start: rand(),
        speed: rand() < .18 ? 2.0 : 1.0,
        opacity:
            strength *
            _smooth(1 - depth / 28) *
            (.19 + rand() * .78) *
            (.7 + .3 * plume),
      ));
    }
    rects = Float32List(4 * particles.length);
    transforms = Float32List(4 * particles.length);
    colors = Int32List(particles.length);
    for (int i = 0; i < rects.length; i += 4) {
      rects[i + 2] = rects[i + 3] = 16;
    }
  }

  late final ui.Image image, dot;
  final particles = <_Fragment>[];
  late final Float32List rects, transforms;
  late final Int32List colors;
  void dispose() {
    image.dispose();
    dot.dispose();
  }
}

class _ScatterPainter extends CustomPainter {
  _ScatterPainter(this.map, this.phase) : super(repaint: phase);
  final _PixelMap map;
  final ValueListenable<double> phase;

  @override
  bool shouldRepaint(_ScatterPainter old) =>
      old.map != map || old.phase != phase;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / map.image.width, size.height / map.image.height);
    canvas.drawImage(map.image, Offset.zero, Paint());
    final time = phase.value * 2;
    for (int n = 0; n < map.particles.length; n++) {
      final p = map.particles[n];
      final f = (time * p.speed + p.start) % 1;
      final lift = _smooth(f / .15);
      final fade = _smooth((1 - f) / .58);
      final travel = f * (.49 + .51 * _smooth(f));
      final radius = p.radius * (1 - f * .2);
      final i = 4 * n;
      map.transforms[i] = radius / 8;
      map.transforms[i + 2] = p.x + p.dx * travel - radius;
      final y = p.y + p.dy * travel;
      map.transforms[i + 3] = y - radius;
      final sky = _smooth(y / (map.image.height * .12));
      map.colors[n] =
          ((255 * lift * fade * sky * p.opacity).round() << 24) | 0xffffff;
    }
    canvas.drawRawAtlas(
      map.dot,
      map.transforms,
      map.rects,
      map.colors,
      BlendMode.modulate,
      null,
      Paint()..filterQuality = FilterQuality.low,
    );
    canvas.restore();
  }
}
