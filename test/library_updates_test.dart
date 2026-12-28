import 'package:flowly/features/player/big_player_content.dart'
    show showDeleteDialog;
import 'package:flowly/core/ui/download_ring.dart';
import 'package:flowly/features/home/new_releases.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const channel = MethodChannel('com.frezzdev.flowly/newpipe');

  test('a YouTube Music playlist keeps its own metadata and uploads', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        'title': 'Из YT',
        'tracks': [
          {
            'videoId': 'abcdefghijk',
            'title': 'Song',
            'uploader': 'Singer - Topic',
            'duration': 201,
            'thumbnail': 'https://example.com/a.jpg',
          },
          {'videoId': '', 'title': 'Deleted video', 'uploader': ''},
        ],
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final controller = PlayerController.instance;
    final result = await controller.importPlaylist(
      'https://music.youtube.com/playlist?list=PLabcdefghij123',
    );
    expect(result.added, 1);
    expect(result.missing, isEmpty);
    final playlist = controller.playlists.firstWhere(
      (p) => p.name == result.name,
    );
    expect(playlist.isBookmarked, isTrue);
    final track = playlist.tracks.single;
    expect(track.videoId, 'abcdefghijk');
    expect(track.artist, 'Singer');
    expect(track.duration, const Duration(seconds: 201));
  });

  test('a YouTube mix is explained instead of failing silently', () async {
    await expectLater(
      PlayerController.instance.importPlaylist(
        'https://music.youtube.com/watch?v=abcdefghijk&list=RDabcdefghijk',
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('similar artists take turns and skip the followed', () {
    final similar = pickSimilar(
      [
        [
          {'id': 1, 'name': 'Followed'},
          {'id': 2, 'name': 'A'},
        ],
        [
          {'id': 3, 'name': 'B'},
          {'id': 2, 'name': 'A'},
        ],
      ],
      ['followed'],
      limit: 2,
    );
    expect(similar.map((artist) => artist.name), ['B', 'A']);
  });

  test(
    'progress follows bytes and reserves completion for a committed file',
    () {
      expect(transferFraction(24, null), isNull);
      expect(transferFraction(24, 0), isNull);
      expect(transferFraction(24, 96), .25);
      expect(transferFraction(96, 96), .99);
    },
  );
  testWidgets('unknown length and both responses to cancel confirmation', (
    tester,
  ) async {
    const track = PlayerTrack(
      title: 'Track',
      artist: 'Artist',
      album: '',
      color: Colors.black,
      icon: Icons.music_note,
      duration: Duration.zero,
    );
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => GestureDetector(
              onTap: () async {
                result = await showDeleteDialog(
                  ctx,
                  track,
                  disableAnimations: true,
                  cancelTransfer: true,
                );
              },
              child: const DownloadRing(progress: null),
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('%'), findsNothing);
    for (final answer in ['Нет', 'Да']) {
      await tester.tap(find.byType(DownloadRing));
      await tester.pump();
      expect(find.text('Отменить загрузку?'), findsOneWidget);
      await tester.tap(find.text(answer));
      await tester.pump();
      await tester.pump();
      expect(result, answer == 'Да');
    }
  });
  testWidgets('the download ring shows 0 to 100 percent', (tester) async {
    for (final (progress, label) in [
      (0.0, '0%'),
      (.42, '42%'),
      (1.0, '100%'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(home: DownloadRing(progress: progress)),
      );
      expect(find.text(label), findsOneWidget);
    }
  });
}
