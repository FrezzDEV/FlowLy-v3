import 'dart:convert';
import 'package:flowly/features/library/community_playlists.dart';
import 'package:flowly/features/links/flow_link.dart';
import 'package:flowly/features/player/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('guests can read the feed but cannot send a publication', () async {
    var calls = 0;
    await http.runWithClient(
      () async {
        expect(await Community.request('GET', ''), isEmpty);
        await expectLater(
          Community.request('PUT', '/mine/123', payload: 'x'),
          throwsFormatException,
        );
        await expectLater(
          Community.request('DELETE', '/mine/123'),
          throwsFormatException,
        );
      },
      () => MockClient((r) async {
        calls++;
        expect(r.method, 'GET');
        expect(r.headers['Authorization'], isNull);
        return http.Response('[]', 200);
      }),
    );
    expect(calls, 1);
  });
  test(
    'community snapshot excludes private paths and preserves credit order',
    () async {
      const track = PlayerTrack(
        title: 'Song',
        artist: 'Artist, Guest',
        duration: Duration(seconds: 60),
        icon: Icons.music_note,
        color: Colors.white,
        deezerId: 123,
        localAudioPath: '/private/song',
      );
      final payload = Community.snapshot(
        MusicPlaylist(id: '1', name: 'Mix', tracks: [track]),
      );
      final data = await FlowLink(
        LinkKind.playlist,
        'shared',
        payload,
      ).unpack();
      expect(data.tracks.single.artist, 'Artist, Guest');
      expect(data.tracks.single.localAudioPath, isNull);
      expect(
        () => Community.snapshot(MusicPlaylist(id: '2', name: 'Empty')),
        throwsFormatException,
      );
    },
  );
  testWidgets('public feed presents playlists without a sign-in', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: CommunitySection())),
        );
        await tester.pumpAndSettle();
        expect(find.text('Mix'), findsOneWidget);
        expect(find.text('Треков — 3'), findsOneWidget);
        expect(find.byTooltip('Снять с публикации'), findsNothing);
      },
      () => MockClient(
        (r) async => http.Response(
          jsonEncode([
            {'id': 'abc', 'title': 'Mix', 'count': 3},
          ]),
          200,
        ),
      ),
    );
  });
}
