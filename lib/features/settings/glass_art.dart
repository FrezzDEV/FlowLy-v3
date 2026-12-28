import 'dart:math';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import '../../core/settings/playback_settings.dart';

enum Glass {
  mail,
  lock,
  download,
  bell,
  globe,
  box,
  shield,
  link,
  devices,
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
  bool still = false;
  @override
  void initState() {
    super.initState();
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
          child: CustomPaint(
            painter: _GlassPainter(widget.art, _phase),
            willChange: _phase.isAnimating,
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
  final Animation<double> phase;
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

  void light(Offset at, double radius, double opacity) {
    c.drawCircle(
      at,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
          at,
          radius,
          [_white(opacity), _white(opacity * .23), _white(0)],
          [0, .32, 1],
        ),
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
    final metrics = p.computeMetrics().first;
    for (final a in [0.0, .48]) {
      final pos = metrics.getTangentForOffset(
        metrics.length * ((t / _turn + a) % 1),
      );
      if (pos != null) light(pos.position, bevel * 2.1, .68);
    }
  }

  void etch(Path p, {double width = 2}) {
    line(p, width + 2, .32, blur: 3);
    line(p, width, .8);
    line(p, .6, .96);
  }

  // Split at the horizon so the far half passes behind the object.
  void orbit(bool front) {
    c.save();
    c.translate(0, 10);
    final tilt = switch (art) {
      Glass.box || Glass.devices => -.15,
      Glass.bell => -.05,
      Glass.lock || Glass.link => -.46,
      _ => -.34,
    };
    c.rotate(tilt + .05 * sin(t));
    final a = art == Glass.globe ? 134.0 : 125.0;
    final b = art == Glass.globe ? 30.0 : 35.0 + 4 * cos(t);
    final strength = front ? 1.0 : .45;
    final arc = Path()..addArc(Rect.fromLTRB(-a, -b, a, b), front ? 0 : pi, pi);
    line(arc, 5, .23 * strength, blur: 3);
    line(arc, .85, .57 * strength);
    final dots = <Offset>[], sparks = <Offset>[];
    for (int i = 0; i < 460; i++) {
      final angle = (i * 2.39996 + t * (1 + i % 2)) % _turn;
      if ((angle < pi) != front) continue;
      final scatter = sin(i * 18.17) * sin(i * .37) * (i % 3 == 0 ? 16 : 5);
      final point = Offset(
        (a + scatter) * cos(angle),
        (b + scatter) * sin(angle) + 1.4 * cos(i * 2.1 + t * 3),
      );
      (sin(4 * t + i * 42.3) > .7 ? sparks : dots).add(point);
    }
    c.drawPoints(
      ui.PointMode.points,
      dots,
      Paint()
        ..strokeWidth = .78
        ..color = _white(strength * .38),
    );
    c.drawPoints(
      ui.PointMode.points,
      sparks,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.32
        ..color = _white(strength * .92),
    );
    for (final h in [t * 2 + .6, t * 2 + pi + .6]) {
      final u = h % _turn;
      if ((u < pi) != front) continue;
      final at = Offset(a * cos(u), b * sin(u));
      light(at, 16, .74 * strength);
      light(at, 3, strength);
    }
    c.restore();
  }

  void ribbons({bool foreground = false}) {
    final fade = ui.Gradient.linear(
      const Offset(-170, 0),
      const Offset(170, 0),
      [_white(0), _white(.8), _white(1), _white(.8), _white(0)],
      [0, .2, .5, .8, 1],
    );
    for (int i = 0; i < (foreground ? 10 : 26); i++) {
      final p = Path();
      final k = i * 2.4;
      final speed = 1 + i % 2;
      for (double x = -170; x <= 170; x += 4) {
        final y =
            (foreground ? 31 : 14) +
            sin(.024 * x - t * speed + sin(k) * .38) * (foreground ? 9 : 19) +
            cos(.033 * x + 2 * t + k) * (foreground ? 3 : 9) +
            sin(k) * 7 -
            .14 * x;
        if (x == -170) {
          p.moveTo(x, y);
        } else {
          p.lineTo(x, y);
        }
      }
      if (i == 0) {
        line(p, 7, .29, blur: 5, shader: fade);
        line(p, 1.1, .72, shader: fade);
      } else {
        line(p, .66, .12, shader: fade);
      }
    }
  }

  void paint() {
    c.translate(0, 2.6 * sin(2 * t));
    final waves =
        art == Glass.mail ||
        art == Glass.download ||
        art == Glass.sound ||
        art == Glass.exclude;
    if (waves) {
      ribbons();
    } else if (art != Glass.delete) {
      orbit(false);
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
        glass(_circle(52), bevel: 5);
        arrow(0);
      case Glass.bell:
        c.rotate(.16 * sin(4 * t));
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
        glass(_circle(12, 7 * sin(4 * t + .8), 48), bevel: 5);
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
      case Glass.devices:
        devices();
      case Glass.cloud:
        final cloud = Path()
          ..moveTo(-42, 35)
          ..cubicTo(-97, 35, -95, -28, -41, -29)
          ..cubicTo(-19, -86, 38, -63, 43, -24)
          ..cubicTo(90, -22, 91, 35, 46, 35)
          ..close();
        glass(cloud, bevel: 12);
        c.clipPath(cloud);
        ribbons();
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
        final pulse = 1 + .055 * pow((1 + cos(6 * t)) / 2, 5);
        c.scale(pulse);
        glass(
          Path()
            ..moveTo(0, 69)
            ..cubicTo(-21, 48, -82, 8, -82, -28)
            ..cubicTo(-82, -72, -36, -87, 0, -45)
            ..cubicTo(36, -87, 82, -72, 82, -28)
            ..cubicTo(82, 8, 21, 48, 0, 69)
            ..close(),
          bevel: 14,
        );
      case Glass.delete:
        dissolve();
      case Glass.history:
        glass(_circle(63));
        etch(
          Path()
            ..moveTo(0, -40)
            ..lineTo(0, 0)
            ..lineTo(29, 14),
          width: 3,
        );
        c.rotate(t);
        light(const Offset(0, -58), 12, .9);
      case Glass.sound:
        for (int i = -7; i <= 7; i++) {
          final h = (9 - i.abs()) * (4 + 2.8 * sin(t * (3 + i % 3) + i));
          glass(_rect(i * 12.0 - 3, -h, 6, 2 * h, 3), bevel: 2);
        }
      case Glass.exclude:
        glass(_circle(53));
        etch(
          Path()
            ..moveTo(-26, 0)
            ..lineTo(26, 0),
          width: 4,
        );
    }
    c.restore();
    if (art == Glass.mail) ribbons(foreground: true);
    if (!waves && art != Glass.delete) orbit(true);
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
    void link(double x) {
      final p = _rect(x - 66, -33, 132, 66, 33)
        ..fillType = PathFillType.evenOdd
        ..addPath(_rect(x - 49, -16, 98, 32, 16), Offset.zero);
      glass(p, bevel: 6);
    }

    link(-51);
    link(51);
    c.clipRect(const Rect.fromLTRB(-21, -37, 21, 0));
    link(-51);
  }

  void devices() {
    void screen(double x, double y, double w, double h, double radius) {
      c.save();
      c.translate(x, y);
      glass(_rect(-w / 2, -h / 2, w, h, 9), bevel: 4);
      final moon = Offset(3 * sin(t), 0);
      c.drawCircle(
        moon,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(
            moon + Offset(radius * .4, -radius * .4),
            radius * 1.55,
            [_white(.92), _white(.5), _white(.04)],
            [0, .52, 1],
          ),
      );
      for (int i = 0; i < 180; i++) {
        final angle = i * 2.4 + t;
        final r = radius * .89 * sqrt(i / 180);
        c.drawCircle(
          moon + Offset.fromDirection(angle, r),
          radius * (.06 + .04 * sin(i * 9)),
          Paint()..color = Colors.black.withValues(alpha: .18),
        );
      }
      light(moon, radius * 1.5, .2);
      c.restore();
    }

    c.rotate(.04 * sin(t));
    screen(19, -1, 138, 120, 24);
    screen(-58, 20, 56, 110, 14);
    light(const Offset(-58, -30), 2, .8);
  }

  void dissolve() {
    final p = Path()
      ..moveTo(-106, 85)
      ..cubicTo(-98, 24, -28, 54, -35, -10)
      ..cubicTo(-71, -59, -30, -94, 0, -85)
      ..cubicTo(41, -77, 40, -38, 12, -9)
      ..cubicTo(5, 54, 80, 20, 87, 85);
    final fade = ui.Gradient.linear(
      const Offset(-62, 0),
      const Offset(53, 0),
      [_white(.95), _white(.55), _white(0)],
      [0, .55, 1],
    );
    line(p, 14, .3, blur: 8, shader: fade);
    line(p, 4, .5, blur: 2, shader: fade);
    line(p, 1, .98, shader: fade);
    final dots = <Offset>[], fine = <Offset>[];
    for (int i = 0; i < 2500; i++) {
      final f = (t / _turn * (1 + i % 2) + i * .61803399) % 1;
      final y = sin(i * 39.63) * 67 + 9 * sin(i * .27);
      final x = 11 * sin(y * .075 + t) + 132 * pow(f, 1.8) - 9;
      final point = Offset(
        x + sin(i * 13.2) * 12,
        y +
            11 * sin(y * .079 + t + x * .018) -
            x * .36 +
            sin(i * 5.17) * (7 + 18 * f) +
            5 * sin(t * 3 + x * .09 + y * .2),
      );
      if (point.dy.abs() > 96 || f > .65 + .34 * sin(i * 7)) continue;
      (i % 6 == 0 ? dots : fine).add(point);
    }
    c.drawPoints(
      ui.PointMode.points,
      dots,
      Paint()
        ..strokeWidth = 1.14
        ..color = _white(.54),
    );
    c.drawPoints(
      ui.PointMode.points,
      fine,
      Paint()
        ..strokeWidth = .68
        ..color = _white(.35),
    );
    for (int i = 0; i < 12; i++) {
      light(Offset(10 * sin(t + i), 60 * cos(i * 2.4)), 23, .14);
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
