import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// The playlist is stationary behind the modal. Keep the source and its
/// blurred copy on the GPU only for this dialog, including on Skia devices.
class LiquidGlass extends StatefulWidget {
  const LiquidGlass({super.key, required this.source, required this.child});
  final RenderRepaintBoundary? source;
  final Widget child;

  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends State<LiquidGlass> {
  ui.Image? _source, _frost;
  ui.FragmentShader? _shader;
  Offset _origin = Offset.zero;
  Offset _light = _rest;
  static const _rest = Offset(-.74, -1);
  static final _program = ui.FragmentProgram.fromAsset(
    'shaders/publication.frag',
  );

  @override
  void initState() {
    super.initState();
    if (widget.source != null) _capture();
  }

  Future<void> _capture() async {
    try {
      final program = await _program;
      final layer = widget.source!;
      if (!mounted || !layer.attached || !layer.hasSize) return;
      _origin = layer.localToGlobal(Offset.zero);
      final image = _source = layer.toImageSync();
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImage(
        image,
        Offset.zero,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: 8,
            sigmaY: 8,
            tileMode: TileMode.clamp,
          ),
      );
      final picture = recorder.endRecording();
      final frost = _frost = picture.toImageSync(image.width, image.height);
      picture.dispose();
      _shader = program.fragmentShader()
        ..setImageSampler(0, image, filterQuality: FilterQuality.low)
        ..setImageSampler(1, frost, filterQuality: FilterQuality.low);
      setState(() {});
    } catch (_) {
      // A surface can disappear during navigation. Keep the frosted fallback.
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    _source?.dispose();
    _frost?.dispose();
    super.dispose();
  }

  void _reset(PointerEvent _) => setState(() => _light = _rest);
  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final shader = _shader;
    return ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerCancel: _reset,
        onPointerUp: _reset,
        onPointerMove: still
            ? null
            : (e) {
                final s = context.size!;
                setState(
                  () => _light = Offset(
                    (2 * e.localPosition.dx / s.width - 1).clamp(-1, 1),
                    (2 * e.localPosition.dy / s.height - 1).clamp(-1, 1),
                  ),
                );
              },
        child: shader == null
            ? BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xa5121319),
                    border: Border.all(color: Colors.white30),
                    borderRadius: BorderRadius.circular(32),
                  ),
                  child: widget.child,
                ),
              )
            : TweenAnimationBuilder<Offset>(
                tween: Tween(end: still ? _rest : _light),
                duration: still
                    ? Duration.zero
                    : const Duration(milliseconds: 230),
                curve: Curves.easeOut,
                builder: (ctx, light, child) => CustomPaint(
                  painter: _Refraction(shader, light, _origin, _source!, ctx),
                  child: child,
                ),
                child: widget.child,
              ),
      ),
    );
  }
}

class _Refraction extends CustomPainter {
  const _Refraction(
    this.shader,
    this.light,
    this.origin,
    this.image,
    this.context,
  );
  final ui.FragmentShader shader;
  final Offset light, origin;
  final ui.Image image;
  final BuildContext context;
  @override
  void paint(Canvas canvas, Size size) {
    final box = context.findRenderObject()! as RenderBox;
    final p = box.localToGlobal(Offset.zero) - origin;
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, p.dx)
      ..setFloat(3, p.dy)
      ..setFloat(4, image.width.toDouble())
      ..setFloat(5, image.height.toDouble())
      ..setFloat(6, light.dx)
      ..setFloat(7, light.dy);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_Refraction old) =>
      old.shader != shader || old.light != light;
}
