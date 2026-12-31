import 'package:flowly/features/player/animated_music_player.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/track_backdrop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('mini and expanded backdrops show a static blurred cover', (
    tester,
  ) async {
    const track = PlayerTrack(
      title: 'Test',
      artist: 'Artist',
      color: Colors.blue,
      icon: Icons.music_note,
      duration: Duration(minutes: 2),
    );
    for (final height in [56.0, 600.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 320,
              height: height,
              child: TrackBackdrop(track: track, spanHeight: height),
            ),
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(ImageFiltered),
          matching: find.byType(AlbumCover),
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.transientCallbackCount, 0);
    }
  });
}
