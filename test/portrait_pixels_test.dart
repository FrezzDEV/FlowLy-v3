import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flowly/features/settings/glass_art.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'the silhouette sheds isolated pixels, with the left contour stationary',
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
      final next = await frame(670);
      final end = await frame(3330);
      expect(listEquals(first, end), isTrue);
      var isolated = 0;
      var changed = 0;
      const stride = 680 * 4;
      for (int y = 1; y < 431; y++) {
        for (int x = 1; x < 679; x++) {
          final i = y * stride + 4 * x;
          if (x < 200 && first[i] != next[i])
            fail('The left edge moved at ($x, $y)');
          if (x < 440 || first[i] < 40) continue;
          if (first[i] != next[i]) changed++;
          if (first[i + 4] < 10 &&
              first[i - 4] < 10 &&
              first[i - stride] < 10 &&
              first[i + stride] < 10)
            isolated++;
        }
      }
      expect(isolated, greaterThan(200));
      expect(changed, greaterThan(200));
    },
  );
}
