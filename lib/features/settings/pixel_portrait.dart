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
    s.light(const Offset(-32, -68), 28, .35);
    c.restore();
    s.line(outline, 1.35, 1, shader: rim);
    s.line(outline, .55, .88, shader: rim);
    s.light(const Offset(-59, 43), 17, .55);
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
    _map?.image.dispose();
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
        _map?.image.dispose();
        _map = _PixelMap(w, h);
      }
      return CustomPaint(
        painter: _ScatterPainter(_map!, widget.phase),
        willChange: true,
      );
    },
  );
}

/// Each source rectangle names one distinct pixel inside the right edge of
/// the silhouette. Its original colour is sampled directly from the texture.
class _PixelMap {
  _PixelMap(int width, int height) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final size = Size(width.toDouble(), height.toDouble());
    const _Portrait().paint(canvas, size);
    final picture = recorder.endRecording();
    image = picture.toImageSync(width, height);
    picture.dispose();

    final scale = width / 340;
    final outline = _Portrait.outline();
    final curve = outline.computeMetrics().first;
    final random = Random(84);
    final taken = <int>{};
    for (double d = curve.length / 2; d < curve.length; d += 1 / scale) {
      final tangent = curve.getTangentForOffset(d)!;
      final normal = Offset(-tangent.vector.dy, tangent.vector.dx);
      for (int j = 0; j < 12; j++) {
        final distance = random.nextDouble();
        final point =
            tangent.position + normal * (.5 / scale + distance * distance * 12);
        final x = ((point.dx + 150) * scale).floor();
        final y = (point.dy * scale + height / 2).floor();
        if (!outline.contains(
              Offset((x + .5) / scale - 150, (y + .5 - height / 2) / scale),
            ) ||
            !taken.add(y * width + x))
          continue;
        final dx = (20 + random.nextDouble() * 110) * scale;
        final dy = (random.nextDouble() - .62) * dx * .72;
        pixels.add((x: x, y: y, dx: dx, dy: dy, start: random.nextDouble()));
      }
    }
    rects = Float32List(4 * pixels.length);
    transforms = Float32List(4 * pixels.length);
    colors = Int32List(pixels.length);
    holes = Float32List(2 * pixels.length);
  }

  late final ui.Image image;
  final pixels = <({int x, int y, double dx, double dy, double start})>[];
  late final Float32List rects, transforms, holes;
  late final Int32List colors;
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
    final image = map.image;
    canvas.save();
    canvas.scale(size.width / image.width, size.height / image.height);
    final paint = Paint()
      ..isAntiAlias = false
      ..filterQuality = FilterQuality.none;
    canvas.drawImage(image, Offset.zero, paint);
    int count = 0;
    final time = phase.value * 2;
    for (final pixel in map.pixels) {
      final age = (time + pixel.start) % 1;
      // Leave each pixel at home between flights. Movement is linear and
      // independent for each fragment, with no sinusoidal displacement.
      if (age >= .66) continue;
      final f = age / .66;
      final x = pixel.x + (pixel.dx * f).round();
      final y = pixel.y + (pixel.dy * f).round();
      if (x == pixel.x && y == pixel.y) continue;
      final i = count * 4;
      map.holes[2 * count] = pixel.x + .5;
      map.holes[2 * count + 1] = pixel.y + .5;
      map.rects[i] = pixel.x.toDouble();
      map.rects[i + 1] = pixel.y.toDouble();
      map.rects[i + 2] = pixel.x + 1.0;
      map.rects[i + 3] = pixel.y + 1.0;
      map.transforms[i] = 1;
      map.transforms[i + 2] = x.toDouble();
      map.transforms[i + 3] = y.toDouble();
      final alpha = (255 * min(1.0, (1 - f) * 2)).round();
      map.colors[count] = (alpha << 24) | 0xffffff;
      count++;
    }
    if (count > 0) {
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(map.holes, 0, 2 * count),
        Paint()
          ..isAntiAlias = false
          ..color = Colors.black
          ..strokeCap = StrokeCap.square
          ..strokeWidth = 1,
      );
      canvas.drawRawAtlas(
        image,
        Float32List.sublistView(map.transforms, 0, 4 * count),
        Float32List.sublistView(map.rects, 0, 4 * count),
        Int32List.sublistView(map.colors, 0, count),
        BlendMode.modulate,
        null,
        paint,
      );
    }
    canvas.restore();
  }
}
