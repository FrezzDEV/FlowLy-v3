import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import '../../core/ui/download_ring.dart';

double _phase(double t, double a, double b) =>
    Curves.easeInOut.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

Paint _line(Color color, [double width = 2]) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

class FavoriteIcon extends StatelessWidget {
  const FavoriteIcon({super.key, required this.liked, required this.ink});

  final bool liked;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final target = liked ? 1.0 : 0.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: target),
      duration: still ? Duration.zero : const Duration(milliseconds: 280),
      builder: (_, t, _) => CustomPaint(
        size: const Size.square(26),
        painter: _Heart(ink, still ? target : t),
      ),
    );
  }
}

class _Heart extends CustomPainter {
  const _Heart(this.ink, this.t);
  final Color ink;
  final double t;

  // One contour for both states. Rapid taps reverse the same fill.
  static final _outline = Path()
    ..moveTo(13, 21.75)
    ..cubicTo(11.5, 20.6, 3, 14.8, 3, 9.5)
    ..cubicTo(3, 4.1, 9.4, 2.15, 13, 6.5)
    ..cubicTo(16.6, 2.15, 23, 4.1, 23, 9.5)
    ..cubicTo(23, 14.8, 14.5, 20.6, 13, 21.75)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final fill = _phase(t, 0, .64);
    final color = Color.lerp(ink, const Color(0xFFFF455E), fill)!;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(1 + .13 * math.pow(math.sin(t * math.pi), 2));
    canvas.translate(-13, -13);
    if (fill > 0) {
      canvas.drawPath(_outline, Paint()..color = color.withValues(alpha: fill));
    }
    canvas.drawPath(_outline, _line(color));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Heart old) => old.ink != ink || old.t != t;
}

enum DlState { idle, busy, done }

/// The previous state controls the transition only. No animation callback
/// changes download state, so a new transfer can interrupt deletion safely.
class PlayerDownloadIcon extends StatefulWidget {
  const PlayerDownloadIcon({
    super.key,
    required this.state,
    required this.ink,
    this.progress,
  });

  final DlState state;
  final Color ink;
  final double? progress;

  @override
  State<PlayerDownloadIcon> createState() => _PlayerDownloadIconState();
}

class _PlayerDownloadIconState extends State<PlayerDownloadIcon>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this, value: 1);
  late DlState _from = widget.state;
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) _motion.value = 1;
  }

  @override
  void didUpdateWidget(PlayerDownloadIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state == widget.state) return;
    _from = oldWidget.state;
    if (_still) {
      _motion.value = 1;
      return;
    }
    _motion.duration = Duration(
      milliseconds: switch (widget.state) {
        DlState.done => 320,
        DlState.idle when _from == DlState.done => 720,
        _ => 180,
      },
    );
    _motion.forward(from: 0);
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _motion,
    child: widget.state == DlState.busy
        ? DownloadRing(progress: widget.progress, color: widget.ink, size: 34)
        : null,
    builder: (_, child) {
      final t = _motion.value;
      if (child != null) {
        return Transform.scale(
          scale: .72 + .28 * Curves.easeOut.transform(t),
          child: child,
        );
      }
      return CustomPaint(
        size: const Size.square(34),
        painter: _DownloadMark(widget.ink, _from, widget.state, t),
      );
    },
  );
}

class _DownloadMark extends CustomPainter {
  const _DownloadMark(this.ink, this.from, this.to, this.t);
  final Color ink;
  final DlState from;
  final DlState to;
  final double t;

  static const _center = Offset(12, 12);
  static const _circle = RRect.fromLTRBXY(2, 2, 22, 22, 10, 10);
  static const _bin = RRect.fromLTRBXY(5.5, 8.5, 18.5, 21, 2.5, 2.5);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2 - 12, size.height / 2 - 12);
    final pen = _line(ink);
    if (to == DlState.done) {
      final startRadius = from == DlState.busy ? 15.5 : 9.0;
      canvas.drawCircle(
        _center,
        lerpDouble(startRadius, 10, _phase(t, 0, .6))!,
        pen,
      );
      _check(canvas, pen, _phase(t, .18, 1));
    } else if (from == DlState.done && t < 1) {
      _remove(canvas, pen);
    } else {
      _arrow(canvas, pen, _phase(t, 0, 1));
    }
    canvas.restore();
  }

  void _check(Canvas canvas, Paint pen, double progress) {
    if (progress <= 0) return;
    const a = Offset(7.5, 12);
    const b = Offset(10.65, 15.15);
    const c = Offset(16.9, 8.9);
    final path = Path()..moveTo(a.dx, a.dy);
    if (progress > 1 / 3) path.lineTo(b.dx, b.dy);
    final tip = progress <= 1 / 3
        ? Offset.lerp(a, b, progress * 3)!
        : Offset.lerp(b, c, (progress * 3 - 1) / 2)!;
    canvas.drawPath(path..lineTo(tip.dx, tip.dy), pen);
  }

  void _arrow(Canvas canvas, Paint pen, double progress) {
    canvas.drawLine(const Offset(4.5, 20), const Offset(19.5, 20), pen);
    if (progress <= 0) return;
    canvas.save();
    canvas.translate(12, 15 - 2.5 * (1 - progress));
    canvas.scale(progress);
    canvas.drawPath(
      Path()
        ..moveTo(0, -11.5)
        ..lineTo(0, 0)
        ..moveTo(-4.75, -4.75)
        ..lineTo(0, 0)
        ..lineTo(4.75, -4.75),
      pen,
    );
    canvas.restore();
  }

  void _remove(Canvas canvas, Paint pen) {
    // Retract the check before the can narrows. Its base becomes the tray.
    _check(canvas, pen, 1 - _phase(t, 0, .18));
    final form = _phase(t, .12, .38);
    final fold = _phase(t, .65, .86);
    if (fold < 1) {
      final body = RRect.lerp(_circle, _bin, form)!;
      canvas.drawRRect(
        RRect.lerp(
          body,
          const RRect.fromLTRBXY(4.5, 20, 19.5, 20, 0, 0),
          fold,
        )!,
        pen,
      );
    }
    final detail = _phase(t, .26, .42) * (1 - _phase(t, .61, .75));
    if (detail > 0) {
      final lines = _line(ink.withValues(alpha: detail), 1.65);
      for (final x in [10.0, 14.0]) {
        canvas.drawLine(
          Offset(x, 14.75 - 2.75 * detail),
          Offset(x, 14.75 + 2.75 * detail),
          lines,
        );
      }
      canvas.save();
      // Hinge stays within the view box, even at maximum lift.
      canvas.translate(20, 6);
      canvas.rotate(.19 * math.pow(math.sin(math.pi * _phase(t, .35, .65)), 2));
      canvas.translate(-8, 0);
      canvas.scale(detail, 1);
      canvas.translate(-12, -6);
      canvas.drawPath(
        Path()
          ..moveTo(4, 6)
          ..lineTo(20, 6)
          ..moveTo(9, 6)
          ..lineTo(9, 4.6)
          ..quadraticBezierTo(9, 3.5, 10.1, 3.5)
          ..lineTo(13.9, 3.5)
          ..quadraticBezierTo(15, 3.5, 15, 4.6)
          ..lineTo(15, 6),
        _line(ink.withValues(alpha: detail), 1.9),
      );
      canvas.restore();
    }
    if (fold == 1) _arrow(canvas, pen, _phase(t, .86, 1));
  }

  @override
  bool shouldRepaint(_DownloadMark old) =>
      old.ink != ink || old.from != from || old.to != to || old.t != t;
}

/// The first and last lines meet to form the lyrics close chevron.
class PlaylistLyricsIcon extends StatelessWidget {
  const PlaylistLyricsIcon({super.key, required this.progress});
  final double progress;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(24),
    painter: _PlaylistLines(progress),
  );
}

class _PlaylistLines extends CustomPainter {
  const _PlaylistLines(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2 - 12, size.height / 2 - 12);
    final pen = _line(Colors.white, 2 + .5 * t);
    final left = 3 + 6 * t;
    final right = 13 + 2 * t;
    final y = 6 + t;
    final gap = 4 * (1 - t);
    canvas.drawLine(Offset(left, y), Offset(right, 12 - gap * 1.5), pen);
    canvas.drawLine(
      Offset(left, 14 + 3 * t),
      Offset(11 + 4 * t, 12 + gap * .5),
      pen,
    );
    final collapse = 1 - _phase(t, 0, .65);
    if (collapse > 0) {
      pen.color = Colors.white.withValues(alpha: collapse);
      canvas.drawLine(
        Offset(left, 10 + 2 * t),
        Offset(left + 10 * collapse, 10 + 2 * t),
        pen,
      );
      canvas.save();
      canvas.translate(18, 15);
      canvas.scale(collapse);
      canvas.drawLine(const Offset(-3.5, 0), const Offset(3.5, 0), pen);
      canvas.drawLine(const Offset(0, -3.5), const Offset(0, 3.5), pen);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PlaylistLines old) => old.t != t;
}

/// Animate only the paint, keeping the trailing area of the queue row fixed.
class PlayingBarsIcon extends StatefulWidget {
  const PlayingBarsIcon({super.key, required this.isPlaying});
  final bool isPlaying;

  @override
  State<PlayingBarsIcon> createState() => _PlayingBarsIconState();
}

class _PlayingBarsIconState extends State<PlayingBarsIcon>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(PlayingBarsIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) _sync();
  }

  void _sync() {
    if (widget.isPlaying && !_still) {
      if (!_clock.isAnimating) _clock.repeat();
    } else {
      _clock.stop();
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    key: const ValueKey('queue_now_playing_bars'),
    child: CustomPaint(
      size: const Size(22, 24),
      painter: _Bars(_clock, widget.isPlaying && !_still),
    ),
  );

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }
}

class _Bars extends CustomPainter {
  _Bars(this.clock, this.playing) : super(repaint: clock);
  final Animation<double> clock;
  final bool playing;
  @override
  void paint(Canvas canvas, Size size) {
    final phase = clock.value * 2 * math.pi;
    final pen = _line(Colors.white, 3);
    for (var i = 0; i < 3; i++) {
      final height = playing
          ? 11 +
                4.5 * math.sin(phase * 2 + i * 2.1) +
                2.5 * math.sin(phase * 3 - i * 1.3)
          : const [8.0, 16.0, 11.0][i];
      final x = size.width / 2 + (i - 1) * 6;
      final half = (height - 3) / 2;
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_Bars old) => old.playing != playing || old.clock != clock;
}
