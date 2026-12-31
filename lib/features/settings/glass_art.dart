import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import '../../core/settings/playback_settings.dart';

part 'pixel_portrait.dart';

enum Glass {
  mail,
  lock,
  download,
  bell,
  globe,
  box,
  shield,
  link,
  cloud,
  file,
  history,
  heart,
  delete,
  sound,
  exclude,
}

/// Draw at device resolution. Only the illustration repaints, never the form.
class GlassArt extends StatefulWidget {
  const GlassArt(this.art, {super.key});
  final Glass art;
  @override
  State<GlassArt> createState() => _GlassArtState();
}

class _GlassArtState extends State<GlassArt>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );
  final settings = PlaybackSettings.instance;
  // Keep decorative work independent of 90/120 Hz device refresh rates.
  final _frame = ValueNotifier<double>(0);
  void _sample() {
    const frames = 8 * 30;
    _frame.value = (_phase.value * frames).floor() / frames;
  }

  bool still = false;
  @override
  void initState() {
    super.initState();
    _phase.addListener(_sample);
    settings.addListener(_motion);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    still = MediaQuery.disableAnimationsOf(context);
    _motion();
  }

  void _motion() {
    if (still || settings.reduceMotion || !settings.particles) {
      _phase.stop();
    } else if (!_phase.isAnimating) {
      _phase.repeat();
    }
  }

  @override
  void dispose() {
    settings.removeListener(_motion);
    _phase.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: min(420, MediaQuery.sizeOf(context).height * .5),
      ),
      child: AspectRatio(
        aspectRatio: 340 / 216,
        child: RepaintBoundary(
          child: widget.art == Glass.delete
              ? _PixelPortrait(_frame)
              : CustomPaint(
                  painter: _GlassPainter(widget.art, _frame),
                  willChange: true,
                ),
        ),
      ),
    ),
  );
}

const _turn = pi * 2;
Color _white(double opacity) =>
    Colors.white.withValues(alpha: opacity.clamp(0, 1));
Path _circle(double r, [double x = 0, double y = 0]) =>
    Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
Path _rect(double x, double y, double w, double h, double r) => Path()
  ..addRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
  );

class _GlassPainter extends CustomPainter {
  _GlassPainter(this.art, this.phase) : super(repaint: phase);
  final Glass art;
  final ValueListenable<double> phase;
  @override
  bool shouldRepaint(_GlassPainter old) => old.art != art || old.phase != phase;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.width / 340);
    _Scene(canvas, phase.value * _turn, art).paint();
    canvas.restore();
  }
}

class _Scene {
  _Scene(this.c, this.t, this.art);
  final Canvas c;
  final double t;
  final Glass art;

  void line(
    Path p,
    double width,
    double opacity, {
    double blur = 0,
    Shader? shader,
  }) {
    c.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = _white(opacity)
        ..shader = shader
        ..maskFilter = blur > 0
            ? MaskFilter.blur(BlurStyle.normal, blur)
            : null,
    );
  }

  // Moving specular bands follow the contour. The bevel stays inside the glass.
  void glass(Path p, {double bevel = 7, bool fill = true}) {
    final b = p.getBounds();
    final axis = Offset.fromDirection(
      -.83 + .55 * sin(t),
      max(b.width, b.height) * .72,
    );
    final sheen = ui.Gradient.linear(
      b.center - axis,
      b.center + axis,
      [.11, .98, .21, .08, .42, .97, .18, .64].map(_white).toList(),
      [0, .14, .28, .44, .67, .83, .94, 1],
    );
    line(p, bevel * .8, .16, blur: bevel * .8);
    if (fill) {
      c.drawPath(p, Paint()..color = const Color(0xf5070708));
      c.save();
      c.clipPath(p);
      c.drawPath(
        p,
        Paint()
          ..shader = ui.Gradient.linear(
            b.topLeft,
            b.bottomRight,
            [_white(.21), _white(.04), _white(0), _white(.1), _white(0)],
            [0, .24, .52, .86, 1],
          ),
      );
      line(p, bevel * 2, .28, blur: bevel * .52, shader: sheen);
      line(p, bevel, .42, blur: bevel * .2, shader: sheen);
      line(p, bevel * 1.7, .19, shader: sheen);
      c.restore();
    }
    line(p, 2.6, .64, blur: 1.4, shader: sheen);
    line(p, 1.1, 1, shader: sheen);
  }

  void etch(Path p, {double width = 2}) {
    line(p, width + 2, .32, blur: 3);
    line(p, width, .8);
    line(p, .6, .96);
  }

  void _wave() {
    final fade = ui.Gradient.linear(
      const Offset(-170, 0),
      const Offset(170, 0),
      [_white(0), _white(.8), _white(1), _white(.8), _white(0)],
      [0, .2, .5, .8, 1],
    );
    // Two moving crests alternately spread and gather the filaments.
    final swell = .5 + .5 * sin(3 * t);
    for (int i = 0; i < 26; i++) {
      final p = Path();
      final k = i * 2.4;
      final speed = 1 + i % 2;
      final lane = sin(k);
      double height(double x) {
        final envelope = .5 + .5 * cos(.022 * x - 3 * t);
        return sin(.024 * x - t * speed + lane * .38) * (16 + 9 * swell) +
            cos(.033 * x + 2 * t + k) * (6 + 9 * envelope) +
            lane * (4 + 10 * envelope) -
            .14 * x;
      }

      p.moveTo(-170, height(-170));
      for (double x = -166; x < 170; x += 4) {
        p.lineTo(x, height(x));
      }
      p.lineTo(170, height(170));
      if (i == 0) {
        line(p, 7 + 3 * swell, .44, blur: 5, shader: fade);
        line(p, 1.5, .95, shader: fade);
      } else {
        line(p, .72, .18 + .08 * sin(k + 2 * t), shader: fade);
      }

      // Follow the exact curve rather than moving a glow in a straight line.
      if (i % 5 != 0) continue;
      final u = (t / _turn * (2 + i % 3) + i * .135) % 1;
      final x = (i.isEven ? 1 : -1) * (340 * u - 170);
      final strength = sin(pi * u);
      final center = Offset(x, height(x));
      final radius = i == 0 ? 13.0 : 7.0;
      c.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            radius,
            [_white(strength), _white(.28 * strength), _white(0)],
            [0, .18, 1],
          ),
      );
      c.drawCircle(center, 1.25, Paint()..color = _white(strength));
    }
  }

  void paint() {
    if (art != Glass.sound && art != Glass.heart) {
      c.translate(0, 2.6 * sin(2 * t));
    }
    c.save();
    switch (art) {
      case Glass.mail:
        glass(_rect(-60, -35, 120, 70, 10));
        etch(
          Path()
            ..moveTo(-57, -30)
            ..lineTo(-6, 5)
            ..quadraticBezierTo(0, 10, 6, 5)
            ..lineTo(57, -30),
          width: 1.3,
        );
        line(
          Path()
            ..moveTo(-57, 30)
            ..lineTo(-17, -2)
            ..moveTo(57, 30)
            ..lineTo(17, -2),
          1,
          .3,
        );
      case Glass.lock:
        glass(
          Path()
            ..moveTo(-43, -8)
            ..lineTo(-43, -31)
            ..arcToPoint(
              const Offset(43, -31),
              radius: const Radius.circular(43),
            )
            ..lineTo(43, -8)
            ..lineTo(31, -8)
            ..lineTo(31, -31)
            ..arcToPoint(
              const Offset(-31, -31),
              radius: const Radius.circular(31),
              clockwise: false,
            )
            ..lineTo(-31, -8)
            ..close(),
          bevel: 4,
        );
        glass(_rect(-55, -13, 110, 86, 15), bevel: 10);
        keyhole(26);
      case Glass.download:
        c.scale(2.25);
        arrow(0);
      case Glass.bell:
        // The hanger is the pivot for the entire bell, including its clapper.
        c.translate(0, -62);
        c.rotate(.16 * sin(4 * t));
        c.translate(0, 62);
        glass(_circle(8, 0, -62), bevel: 3);
        glass(
          Path()
            ..moveTo(-55, 36)
            ..cubicTo(-19, 0, -54, -49, 0, -55)
            ..cubicTo(54, -49, 19, 0, 55, 36)
            ..quadraticBezierTo(0, 14, -55, 36)
            ..close(),
          bevel: 10,
        );
        glass(Path()..addOval(const Rect.fromLTRB(-55, 25, 55, 47)), bevel: 4);
        glass(_circle(12, -7 * sin(4 * t - .6), 48), bevel: 5);
        for (final side in [-1, 1]) {
          final beat = (4 * t / _turn + (side < 0 ? .5 : 0)) % 1;
          final ripple = Path()
            ..arcTo(
              Rect.fromCircle(center: Offset.zero, radius: 65 + 22 * beat),
              (side < 0 ? pi : 0) - .42,
              .84,
              true,
            );
          line(ripple, 1.6, .68 * sin(beat * pi));
        }
      case Glass.globe:
        globe();
      case Glass.box:
        glass(_rect(-65, -36, 130, 100, 9), bevel: 10);
        glass(
          Path()
            ..moveTo(-69, -43)
            ..lineTo(-54, -59)
            ..lineTo(54, -59)
            ..lineTo(69, -43)
            ..close(),
          bevel: 4,
        );
        glass(_rect(-70, -44, 140, 23, 4), bevel: 5);
        glass(_rect(-16, -28, 32, 14, 3), bevel: 3);
        etch(_rect(-16, 9, 32, 20, 3), width: 1.1);
        etch(_rect(-19, 2, 38, 7, 2), width: 1.1);
        etch(
          Path()
            ..moveTo(-5, 15)
            ..lineTo(5, 15),
        );
      case Glass.shield:
        glass(
          Path()
            ..moveTo(0, -81)
            ..quadraticBezierTo(34, -60, 68, -56)
            ..cubicTo(68, 26, 37, 59, 0, 80)
            ..cubicTo(-37, 59, -68, 26, -68, -56)
            ..close(),
          bevel: 12,
        );
        line(
          Path()
            ..moveTo(0, -80)
            ..lineTo(0, 79),
          1,
          .09,
        );
        keyhole(-5);
      case Glass.link:
        chain();
      case Glass.cloud:
        final cloud = Path()
          ..moveTo(-42, 35)
          ..cubicTo(-97, 35, -95, -28, -41, -29)
          ..cubicTo(-19, -86, 38, -63, 43, -24)
          ..cubicTo(90, -22, 91, 35, 46, 35)
          ..close();
        glass(cloud, bevel: 12);
      case Glass.file:
        c.rotate(.07 + .035 * sin(t));
        glass(
          Path()
            ..moveTo(-41, -74)
            ..lineTo(20, -74)
            ..lineTo(54, -40)
            ..lineTo(54, 60)
            ..quadraticBezierTo(54, 74, 41, 74)
            ..lineTo(-41, 74)
            ..quadraticBezierTo(-54, 74, -54, 60)
            ..lineTo(-54, -60)
            ..quadraticBezierTo(-54, -74, -41, -74)
            ..close(),
        );
        glass(
          Path()
            ..moveTo(20, -74)
            ..lineTo(20, -50)
            ..quadraticBezierTo(20, -40, 30, -40)
            ..lineTo(54, -40)
            ..close(),
          bevel: 5,
        );
        for (int i = 0; i < 3; i++) {
          glass(
            _rect(-36, -39 + i * 14.0, [45.0, 67.0, 36.0][i], 5, 2),
            bevel: 2,
          );
        }
        arrow(33);
      case Glass.heart:
        final heart = Path()
          ..moveTo(0, 69)
          ..cubicTo(-21, 48, -82, 8, -82, -28)
          ..cubicTo(-82, -72, -36, -87, 0, -45)
          ..cubicTo(36, -87, 82, -72, 82, -28)
          ..cubicTo(82, 8, 21, 48, 0, 69)
          ..close();
        glass(heart, bevel: 14);
        // Pulse the reflection without moving the contour.
        final pulse = .24 * pow((1 + cos(6 * t)) / 2, 4);
        line(heart, 1.6, pulse);
      case Glass.delete:
        // Rendered separately at physical pixel resolution.
        break;
      case Glass.history:
        glass(_circle(63));
        final hand = Offset.fromDirection(2 * t - pi / 2, 51);
        line(
          Path()
            ..moveTo(0, 0)
            ..lineTo(hand.dx, hand.dy),
          1,
          .76,
        );
        c.drawCircle(hand, 2.6, Paint()..color = Colors.white);
        etch(
          Path()
            ..moveTo(0, -40)
            ..lineTo(0, 0)
            ..lineTo(29, 14),
          width: 3,
        );

      case Glass.sound:
        playback();
      case Glass.exclude:
        _wave();
    }
    c.restore();
  }

  void keyhole(double y) {
    c.translate(0, y);
    glass(
      Path()
        ..moveTo(-5, 6)
        ..arcToPoint(
          const Offset(5, 6),
          radius: const Radius.circular(10),
          largeArc: true,
        )
        ..lineTo(7, 23)
        ..lineTo(-7, 23)
        ..close(),
      bevel: 2,
    );
  }

  void arrow(double y) {
    c.translate(0, y);
    etch(
      Path()
        ..moveTo(-22, 16)
        ..quadraticBezierTo(-22, 23, -17, 23)
        ..lineTo(17, 23)
        ..quadraticBezierTo(22, 23, 22, 16),
      width: 2.5,
    );
    c.translate(0, 4 * sin(4 * t));
    etch(
      Path()
        ..moveTo(0, -23)
        ..lineTo(0, 9)
        ..moveTo(-13, -4)
        ..lineTo(0, 9)
        ..lineTo(13, -4),
      width: 3,
    );
  }

  void chain() {
    c.rotate(-.67 + .06 * sin(2 * t));
    Path link(double x) => _rect(x - 66, -33, 132, 66, 33)
      ..fillType = PathFillType.evenOdd
      ..addPath(_rect(x - 50, -17, 100, 34, 17), Offset.zero);

    // The two openings overlap at the centre. Switch depth only in that
    // opening, well away from either crossing. Each rim is drawn once.
    final left = link(-43);
    final right = link(43);
    for (final upper in [true, false]) {
      c.save();
      c.clipRect(
        Rect.fromLTRB(-140, upper ? -64 : 0, 140, upper ? 0 : 64),
        doAntiAlias: false,
      );
      glass(upper ? right : left, bevel: 6);
      glass(upper ? left : right, bevel: 6);
      c.restore();
    }
  }

  // Three translucent panes fan out and close along the playback axis.
  // Keep the curved edges vector-sharp without blur or per-frame layers.
  static final _play = Path()
    ..moveTo(-54, -48)
    ..cubicTo(-54, -66, -42, -74, -25, -65)
    ..lineTo(59, -17)
    ..cubicTo(76, -7, 76, 7, 59, 17)
    ..lineTo(-25, 65)
    ..cubicTo(-42, 74, -54, 66, -54, 48)
    ..close();

  void playback() {
    final spread = 20 + 6 * sin(2 * t);
    for (var i = 2; i >= 0; i--) {
      c.save();
      c.translate(16 - i * spread, 0);
      final scale = 1 - i * .06;
      c.scale(scale);
      final light = sin(2 * t - i * .55);
      final axis = Offset(72, -45 + 20 * light);
      final intensity = 1 - .31 * i;
      final face = ui.Gradient.linear(
        -axis,
        axis,
        [
          for (final a in [.46, .08, .035, .18, .65]) _white(a * intensity),
        ],
        [0, .19, .46, .78, 1],
      );
      c.drawPath(_play, Paint()..color = const Color(0xca070709));
      c.drawPath(_play, Paint()..shader = face);
      final rim = ui.Gradient.linear(
        Offset(-62, -60 * light),
        Offset(58, 60 * light),
        [
          for (final a in [.9, .2, .95, .35, 1.0]) _white(a * intensity),
        ],
        [0, .21, .54, .74, 1],
      );
      line(_play, 1.1, 1, shader: rim);
      final centre = Offset(105 * light, 0);
      const slope = Offset(46, 24);
      final sheen = ui.Gradient.linear(
        centre - slope,
        centre + slope,
        [_white(0), _white(.22 * intensity), _white(0)],
        [0, .5, 1],
      );
      c.drawPath(_play, Paint()..shader = sheen);
      c.restore();
    }
  }

  void globe() {
    const radius = 88.0;
    glass(_circle(radius), bevel: 4);
    final specks = <Offset>[], bright = <Offset>[];
    final rotation = t + .35;
    final a = sin(rotation), b = cos(rotation);
    for (final point in _land) {
      final z = point.z * b + point.x * a;
      if (z <= 0) continue;
      final p = Offset((point.x * b - point.z * a) * radius, point.y * radius);
      (z < .38 || point.edge ? bright : specks).add(p);
    }
    c.drawPoints(
      ui.PointMode.points,
      specks,
      Paint()
        ..strokeWidth = 1.05
        ..color = _white(.34),
    );
    c.drawPoints(
      ui.PointMode.points,
      bright,
      Paint()
        ..strokeWidth = 1.14
        ..color = _white(.6),
    );
    c.drawCircle(
      Offset.zero,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          radius,
          [_white(0), _white(.03), _white(.23)],
          [.66, .94, 1],
        ),
    );
  }
}

// Longitude and latitude in degrees. Sample once, then rotate the surface in 3D.
final _land = _continents();
List<({double x, double y, double z, bool edge})> _continents() {
  final map = Path()..fillType = PathFillType.nonZero;
  for (final ring in <List<double>>[
    [
      -17,
      15,
      -10,
      31,
      10,
      37,
      33,
      31,
      43,
      12,
      51,
      11,
      42,
      -2,
      39,
      -16,
      23,
      -35,
      14,
      -32,
      9,
      -17,
      9,
      3,
      -8,
      5,
    ],
    [
      -9,
      36,
      -9,
      44,
      0,
      44,
      -5,
      49,
      8,
      54,
      6,
      59,
      19,
      71,
      31,
      70,
      39,
      63,
      62,
      69,
      99,
      77,
      125,
      70,
      175,
      66,
      163,
      55,
      139,
      59,
      133,
      43,
      118,
      37,
      110,
      20,
      104,
      9,
      98,
      17,
      91,
      22,
      78,
      8,
      69,
      24,
      58,
      26,
      55,
      16,
      44,
      12,
      34,
      32,
      26,
      36,
      20,
      41,
      16,
      37,
      11,
      45,
      4,
      43,
      0,
      36,
    ],
    [
      112,
      -22,
      115,
      -35,
      132,
      -32,
      146,
      -39,
      154,
      -27,
      144,
      -11,
      138,
      -17,
      130,
      -12,
    ],
    [
      -168,
      65,
      -151,
      71,
      -115,
      69,
      -90,
      72,
      -83,
      61,
      -60,
      55,
      -52,
      48,
      -76,
      40,
      -81,
      25,
      -87,
      30,
      -99,
      24,
      -88,
      18,
      -80,
      8,
      -100,
      16,
      -116,
      31,
      -125,
      49,
      -148,
      60,
      -160,
      55,
    ],
    [
      -81,
      9,
      -66,
      12,
      -50,
      1,
      -34,
      -6,
      -44,
      -24,
      -54,
      -34,
      -67,
      -55,
      -74,
      -48,
      -71,
      -20,
      -81,
      -5,
    ],
    [-72, 78, -27, 84, -17, 75, -44, 59, -52, 68],
    [-8, 59, 0, 51, -6, 50],
    [44, -23, 49, -12, 50, -20, 46, -26],
    [97, 5, 106, -6, 125, -9, 108, -8],
    [109, 3, 118, 7, 119, -4, 110, -3],
    [131, 33, 143, 45, 141, 36],
    [132, -3, 151, -6, 146, -11],
  ]) {
    map.addPolygon([
      for (int i = 0; i < ring.length; i += 2) Offset(ring[i], ring[i + 1]),
    ], true);
  }
  final points = <({double x, double y, double z, bool edge})>[];
  for (double lat = -58; lat <= 84; lat += 1.42) {
    final y = -sin(lat * pi / 180), r = cos(lat * pi / 180);
    for (double lon = -180; lon < 180; lon += 1.42 / r) {
      if (!map.contains(Offset(lon, lat))) continue;
      final angle = lon * pi / 180;
      points.add((
        x: r * sin(angle),
        y: y,
        z: r * cos(angle),
        edge:
            !map.contains(Offset(lon + 2, lat)) ||
            !map.contains(Offset(lon, lat + 2)),
      ));
    }
  }
  return points;
}
