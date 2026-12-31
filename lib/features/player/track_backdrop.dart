import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/metadata/track_metadata.dart';
import 'animated_music_player.dart' show AlbumCover;
import 'player_controller.dart';

/// Fallback when cover art is unavailable.
Color trackBackdropColor(PlayerTrack track) => Color.alphaBlend(
  track.color.withValues(alpha: .35),
  const Color(0xFF191919),
);

/// The animated cover gradient that fills the players and, when turned on, the
/// bottom bar. Put it into a [Stack] inside a clipping parent.
class TrackBackdrop extends StatelessWidget {
  const TrackBackdrop({
    super.key,
    required this.track,
    this.spanHeight,
    this.spanTop = 0,
  });

  final PlayerTrack track;

  /// When two boxes share one picture: the height they cover together, and
  /// how far below its top this box starts.
  final double? spanHeight;
  final double spanTop;

  @override
  Widget build(BuildContext context) {
    final picture = ListenableBuilder(
      listenable: TrackMetadataService.instance,
      builder: (context, _) {
        final source = AlbumCover.artworkFor(track);
        return FutureBuilder<_Palette?>(
          future: source == null ? null : _paletteFor(source),
          builder: (context, snapshot) {
            final fallback = trackBackdropColor(track);
            final colors = source == null ? null : snapshot.data;
            return _MovingGradient(
              colors: colors ?? (track.color, fallback),
              animate:
                  track.title.isNotEmpty &&
                  !MediaQuery.disableAnimationsOf(context),
            );
          },
        );
      },
    );
    return IgnorePointer(
      child: spanHeight == null
          ? picture
          : ClipRect(
              child: Stack(
                children: [
                  Positioned(
                    top: -spanTop,
                    left: 0,
                    right: 0,
                    height: spanHeight,
                    child: picture,
                  ),
                ],
              ),
            ),
    );
  }
}

typedef _Palette = (Color, Color);

// Both halves of a joined player share a single read of the decoded cover.
final _palettes = <ImageProvider, Future<_Palette?>>{};

Future<_Palette?> _paletteFor(ImageProvider source) {
  final cached = _palettes.remove(source);
  if (cached != null) return _palettes[source] = cached;
  if (_palettes.length >= 48) _palettes.remove(_palettes.keys.first);
  final result = Completer<_Palette?>();
  _palettes[source] = result.future;
  final stream = source.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  void failed(Object error, StackTrace? stack) {
    stream.removeListener(listener);
    if (_palettes[source] == result.future) _palettes.remove(source);
    result.complete(null);
  }

  listener = ImageStreamListener((info, _) async {
    stream.removeListener(listener);
    try {
      result.complete(await sampleArtworkColors(info.image));
    } catch (error, stack) {
      failed(error, stack);
    } finally {
      info.dispose();
    }
  }, onError: failed);
  stream.addListener(listener);
  return result.future;
}

// Read back just 64 pixels. Favor saturated patches and a distinct second hue.
@visibleForTesting
Future<(Color, Color)?> sampleArtworkColors(ui.Image image) async {
  const side = 8;
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    const Rect.fromLTWH(0, 0, 8, 8),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  final small = picture.toImageSync(side, side);
  picture.dispose();
  try {
    final data = await small.toByteData();
    if (data == null) return null;
    final samples = <Color>[];
    for (var i = 0; i < data.lengthInBytes; i += 4) {
      if (data.getUint8(i + 3) < 192) continue;
      samples.add(
        Color.fromARGB(
          255,
          data.getUint8(i),
          data.getUint8(i + 1),
          data.getUint8(i + 2),
        ),
      );
    }
    if (samples.isEmpty) return null;
    double chroma(Color c) =>
        math.max(c.r, math.max(c.g, c.b)) - math.min(c.r, math.min(c.g, c.b));
    Color best(double Function(Color) score) =>
        samples.reduce((a, b) => score(a) >= score(b) ? a : b);
    final first = best(chroma);
    final second = best(
      (c) =>
          chroma(c) +
          (c.r - first.r).abs() +
          (c.g - first.g).abs() +
          (c.b - first.b).abs(),
    );
    return (first, second);
  } finally {
    small.dispose();
  }
}

class _MovingGradient extends StatefulWidget {
  const _MovingGradient({required this.colors, required this.animate});
  final _Palette colors;
  final bool animate;

  @override
  State<_MovingGradient> createState() => _MovingGradientState();
}

class _MovingGradientState extends State<_MovingGradient>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );

  @override
  void initState() {
    super.initState();
    _updateMotion();
  }

  @override
  void didUpdateWidget(_MovingGradient oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) _updateMotion();
  }

  void _updateMotion() {
    if (widget.animate) {
      // Align the two surfaces when the joined navigation bar splits off.
      final time = SchedulerBinding.instance.currentFrameTimeStamp;
      final period = _motion.duration!.inMicroseconds;
      _motion.value = (time.inMicroseconds % period) / period;
      _motion.repeat();
    } else {
      _motion.stop();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (a, b) = widget.colors;
    const base = Color(0xff111217);
    final gradient = LinearGradient(
      colors: [
        Color.lerp(base, a, .38)!,
        Color.lerp(base, b, .27)!,
        Color.lerp(base, a, .10)!,
      ],
    );
    return RepaintBoundary(
      child: TweenAnimationBuilder<LinearGradient?>(
        tween: _GradientTween(end: gradient),
        duration: widget.animate
            ? const Duration(milliseconds: 650)
            : Duration.zero,
        curve: Curves.easeInOut,
        builder: (_, value, _) =>
            CustomPaint(painter: _CoverPainter(value!, _motion)),
      ),
    );
  }
}

class _GradientTween extends Tween<LinearGradient?> {
  _GradientTween({super.end});
  @override
  LinearGradient? lerp(double t) => LinearGradient.lerp(begin, end, t);
}

class _CoverPainter extends CustomPainter {
  _CoverPainter(this.gradient, this.motion) : super(repaint: motion);
  final LinearGradient gradient;
  final Animation<double> motion;

  @override
  void paint(Canvas canvas, Size size) {
    final phase = motion.value * 2 * math.pi;
    final rect = Offset.zero & size;
    final shader = LinearGradient(
      begin: Alignment(
        -1 + .65 * math.sin(phase),
        -.85 + .55 * math.cos(phase),
      ),
      end: Alignment(.85 + .55 * math.cos(phase), .85 + .60 * math.sin(phase)),
      colors: gradient.colors,
      stops: [0, .5 + .22 * math.sin(phase), 1],
    ).createShader(rect);
    canvas.drawRect(rect, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_CoverPainter oldDelegate) =>
      oldDelegate.gradient != gradient || oldDelegate.motion != motion;
}
