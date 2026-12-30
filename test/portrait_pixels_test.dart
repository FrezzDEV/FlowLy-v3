import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flowly/features/settings/glass_art.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'soft particles disperse smoothly and loop without moving the left edge',
    (tester) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(340, 800), devicePixelRatio: 2),
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: const SizedBox(
                width: 340,
                height: 216,
                child: ColoredBox(
                  color: Colors.black,
                  child: GlassArt(Glass.delete),
                ),
              ),
            ),
          ),
        ),
      );
      Future<Uint8List> frame(int ms) async {
        await tester.pump(Duration(milliseconds: ms));
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        return (await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          image.dispose();
          return bytes!.buffer.asUint8List();
        }))!;
      }

      await tester.pump();
      final first = await frame(40);
      final adjacent = await frame(34);
      final next = await frame(636);
      final end = await frame(3330);
      expect(listEquals(first, end), isTrue);
      var peaks = 0;
      var softEdges = 0;
      var shortDelta = 0;
      var longDelta = 0;
      var changed = 0;
      const stride = 680 * 4;
      for (int y = 1; y < 431; y++) {
        for (int x = 1; x < 679; x++) {
          final i = y * stride + 4 * x;
          if (x < 200 && first[i] != next[i]) {
            fail('The left edge moved at ($x, $y)');
          }
          if (x < 300) continue;
          shortDelta += (first[i] - adjacent[i]).abs();
          longDelta += (first[i] - next[i]).abs();
          if (x < 430 || first[i] < 36) continue;
          if (first[i] != next[i]) changed++;
          // Count local brightness maxima, including multi-pixel particles.
          if (first[i] > first[i + 4] &&
              first[i] > first[i - 4] &&
              first[i] > first[i - stride] &&
              first[i] > first[i + stride]) {
            peaks++;
            if (first[i + 4] > 10 ||
                first[i - 4] > 10 ||
                first[i - stride] > 10 ||
                first[i + stride] > 10) {
              softEdges++;
            }
          }
        }
      }
      expect(peaks, greaterThan(200));
      expect(softEdges, greaterThan(peaks ~/ 2));
      expect(changed, greaterThan(500));
      expect(shortDelta, greaterThan(0));
      expect(shortDelta, lessThan(longDelta));
    },
  );
}
