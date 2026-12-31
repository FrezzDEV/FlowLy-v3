import 'package:flutter/foundation.dart' show listEquals;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flowly/features/auth/black_hole.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('light travels across the entire disk in a seamless loop', (
    tester,
  ) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: const SizedBox.square(dimension: 360, child: BlackHole()),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await precacheImage(
        const AssetImage('assets/auth/black_hole.png'),
        key.currentContext!,
      );
    });

    Future<Uint8List> frame(int ms) async {
      await tester.pump(Duration(milliseconds: ms));
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes!.buffer.asUint8List();
      }))!;
    }

    final start = await frame(40);
    final moving = await frame(420);
    final end = await frame(15580);
    expect(listEquals(start, end), isTrue);

    // On a 125 Hz display the shared clock should only repaint at 60 Hz.
    final painter = tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(BlackHole),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter!;
    var repaints = 0;
    void count() => repaints++;
    painter.addListener(count);
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    painter.removeListener(count);
    expect(repaints, inInclusiveRange(11, 12));

    // Probe patches around the top, bottom, front, bends and outer wisps.
    for (final (x, y) in [
      (180, 90),
      (180, 270),
      (180, 212),
      (60, 200),
      (280, 150),
      (180, 45),
    ]) {
      var changed = 0;
      for (var row = y - 18; row < y + 18; row++) {
        for (var col = x - 18; col < x + 18; col++) {
          final index = 4 * (row * 360 + col);
          if ((start[index] - moving[index]).abs() > 2) changed++;
        }
      }
      expect(changed, greaterThan(10), reason: 'Static band near ($x, $y)');
    }
  });
}
