import 'dart:math' as math;
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';

import '../../core/settings/playback_settings.dart';
import 'detail.dart';

/// A short, reversible response to a change, with no idle row tickers.
class ExclusionChoice extends StatelessWidget {
  const ExclusionChoice({
    super.key,
    required this.tag,
    required this.title,
    required this.selected,
    required this.onTap,
  });

  final String tag, title;
  final bool selected;
  final VoidCallback onTap;

  IconData get _icon => switch (tag) {
    'ai' => CupertinoIcons.sparkles,
    'slowed' => CupertinoIcons.tortoise,
    'speed_up' => CupertinoIcons.hare,
    'nightcore' => CupertinoIcons.moon,
    'remix' || 'mashup' => CupertinoIcons.shuffle,
    'cover' || 'live' => CupertinoIcons.mic,
    'parody' => CupertinoIcons.smiley,
    'instrumental' || 'acoustic' => CupertinoIcons.music_note,
    'reverb' => CupertinoIcons.speaker_3,
    _ => CupertinoIcons.waveform,
  };

  @override
  Widget build(BuildContext context) {
    final settings = PlaybackSettings.instance;
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        settings.reduceMotion ||
        !settings.particles;
    final target = selected ? 1.0 : 0.0;
    return Semantics(
      checked: selected,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: target, end: target),
        duration: still
            ? Duration.zero
            : Duration(
                milliseconds: switch (tag) {
                  'slowed' => 740,
                  'speed_up' => 320,
                  _ => 460,
                },
              ),
        builder: (context, progress, _) {
          final t = still ? target : progress;
          final peak = math.sin(math.pi * t);
          final swing = math.sin(2 * math.pi * t) * peak;
          final color = Color.lerp(Colors.white70, Colors.white, t)!;
          final (dx, dy, tilt, scale) = switch (tag) {
            'speed_up' => (5 * swing, -4 * peak, -.24 * swing, .1),
            'slowed' => (3 * swing, -peak, .1 * swing, .04),
            'ai' => (0.0, 0.0, .48 * swing, .32),
            'reverb' => (2 * swing, 0.0, 0.0, .2),
            'remix' || 'mashup' => (0.0, 0.0, .5 * swing, .12),
            _ => (0.0, -2 * peak, .28 * swing, .14),
          };
          final icon = _icon;
          return line(
            title,
            tap: onTap,
            leading: icon == CupertinoIcons.waveform
                ? CustomPaint(
                    size: const Size.square(21),
                    painter: _Bars(t, color),
                  )
                : Transform.translate(
                    offset: Offset(dx, dy),
                    child: Transform.rotate(
                      angle: tilt,
                      child: Transform.scale(
                        scale: 1 + scale * peak,
                        child: Icon(icon, size: 21, color: color),
                      ),
                    ),
                  ),
            end: SizedBox.square(
              dimension: 22,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (t < 1)
                    const Icon(
                      CupertinoIcons.circle,
                      size: 22,
                      color: Colors.white54,
                    ),
                  if (t > 0)
                    Transform.scale(
                      scale: Curves.easeOutBack.transform(t),
                      child: const Icon(
                        CupertinoIcons.check_mark_circled_solid,
                        size: 22,
                        color: Colors.white,
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Bars extends CustomPainter {
  const _Bars(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = color;
    final pulse = math.sin(math.pi * t);
    for (var i = -2; i <= 2; i++) {
      final x = size.width / 2 + i * 4;
      final base = 9 - i.abs() * 3;
      final beat = 6 + 3 * math.sin(6 * math.pi * t + i * 1.6);
      final height = base + (beat - base) * pulse;
      canvas.drawLine(
        Offset(x, size.height / 2 - height),
        Offset(x, size.height / 2 + height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Bars old) => old.t != t || old.color != color;
}
