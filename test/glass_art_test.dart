import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flowly/features/settings/glass_art.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('support heart keeps its contour still while the light changes', (
    tester,
  ) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(340, 800)),
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: const SizedBox(
              width: 340,
              height: 216,
              child: GlassArt(Glass.heart),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    Future<(int, int, int)> sample() async {
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final rgba = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        var top = image.height;
        var bottom = 0;
        var light = 0;
        for (var y = 0; y < image.height; y++) {
          for (var x = 0; x < image.width; x++) {
            final offset = (y * image.width + x) * 4;
            light += rgba.getUint8(offset);
            if (rgba.getUint8(offset + 3) < 230) continue;
            if (y < top) top = y;
            if (y > bottom) bottom = y;
          }
        }
        image.dispose();
        return (top, bottom, light);
      }))!;
    }

    final start = await sample();
    for (final seconds in [1, 2]) {
      await tester.pump(Duration(seconds: seconds));
      final other = await sample();
      expect(other.$1, closeTo(start.$1, 1));
      expect(other.$2, closeTo(start.$2, 1));
      expect(other.$3, isNot(start.$3));
    }
  });

  testWidgets(
    'decorative paint is capped on fast screens and respects reduced motion',
    (tester) async {
      Widget art({bool still = false}) => MediaQuery(
        data: MediaQueryData(
          size: const Size(360, 780),
          disableAnimations: still,
        ),
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: GlassArt(Glass.sound),
        ),
      );
      await tester.pumpWidget(art());
      final painter = tester
          .widget<CustomPaint>(find.byType(CustomPaint))
          .painter!;
      var frames = 0;
      void tick() => frames++;
      painter.addListener(tick);
      for (var n = 0; n < 125; n++) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(frames, inInclusiveRange(29, 30));
      await tester.pumpWidget(art(still: true));
      final stopped = frames;
      await tester.pump(const Duration(seconds: 1));
      expect(frames, stopped);
      await tester.pumpWidget(art());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(frames, greaterThan(stopped));
      painter.removeListener(tick);
    },
  );
}
