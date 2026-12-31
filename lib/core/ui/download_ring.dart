import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// No percentage until the server supplies the file length.
class DownloadRing extends StatelessWidget {
  const DownloadRing({
    super.key,
    required this.progress,
    this.color = Colors.white,
    this.size = 36,
  });
  final double? progress;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fraction = progress?.clamp(0.0, 1.0);
    final label = fraction == null ? null : '${(fraction * 100).floor()}%';
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: label == null ? 'Идёт загрузка' : 'Загрузка $label',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: fraction == null && !still
                  ? CircularProgressIndicator(
                      color: color,
                      strokeWidth: 2,
                      strokeAlign: -1,
                      padding: const EdgeInsets.all(.5),
                      strokeCap: StrokeCap.round,
                      backgroundColor: color.withValues(alpha: .18),
                    )
                  : TweenAnimationBuilder<double>(
                      tween: Tween(end: fraction ?? 0),
                      duration: still || fraction == 1
                          ? Duration.zero
                          : const Duration(milliseconds: 100),
                      builder: (_, value, _) =>
                          CustomPaint(painter: _ArcPainter(color, value)),
                    ),
            ),
            if (label != null)
              SizedBox(
                width: size * .78,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: color,
                      fontSize: size * .28,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              )
            else
              Icon(Icons.stop_rounded, color: color, size: size * .48),
          ],
        ),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  const _ArcPainter(this.color, this.value);
  final Color color;
  final double value;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = (Offset.zero & size).deflate(1.5);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(bounds, paint..color = color.withValues(alpha: .18));
    if (value > 0) {
      canvas.drawArc(
        bounds,
        -math.pi / 2,
        math.pi * 2 * value,
        false,
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.color != color || old.value != value;
}
