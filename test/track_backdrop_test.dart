import 'dart:ui' as ui;

import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/track_backdrop.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('samples two distinct cover colors and ignores transparency', (
    tester,
  ) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const red = Color(0xffff0000);
    const blue = Color(0xff0000ff);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 32, 64), Paint()..color = red);
    canvas.drawRect(const Rect.fromLTWH(32, 0, 16, 64), Paint()..color = blue);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(64, 64);
    picture.dispose();
    addTearDown(image.dispose);
    final colors = await tester.runAsync(() => sampleArtworkColors(image));
    expect(colors, (red, blue));
  });

  testWidgets(
    'cover fallback moves, stays readable and respects reduced motion',
    (tester) async {
      final key = GlobalKey();
      Widget scene(bool reduced) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: const SizedBox(
              width: 320,
              height: 56,
              child: TrackBackdrop(
                track: PlayerTrack(
                  title: 'Test',
                  artist: 'Artist',
                  color: Colors.white,
                  icon: Icons.music_note,
                  duration: Duration(minutes: 2),
                ),
              ),
            ),
          ),
        ),
      );
      Future<List<int>> frame() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final bytes = await tester.runAsync(() async {
          final image = await boundary.toImage();
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          image.dispose();
          return data!.buffer.asUint8List();
        });
        return [for (var i = 0; i < bytes!.length; i += 4) bytes[i]];
      }

      await tester.pumpWidget(scene(false));
      final first = await frame();
      expect(first.every((v) => v < 115), isTrue);
      await tester.pump(const Duration(seconds: 4));
      expect(await frame(), isNot(equals(first)));
      await tester.pumpWidget(scene(true));
      final still = await frame();
      await tester.pump(const Duration(seconds: 4));
      expect(await frame(), equals(still));
    },
  );
}
