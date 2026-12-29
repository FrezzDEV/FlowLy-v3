import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flowly/features/library/liquid_glass.dart';
import 'package:flowly/features/library/community_playlists.dart';
import 'package:flowly/features/links/flow_link.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/library/playlist_detail_screen.dart';
import 'package:flowly/features/library/publication_dialog.dart';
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
        expect(find.text('Alex'), findsOneWidget);
        expect(find.byIcon(Icons.more_vert), findsNothing);
        await tester.tap(find.text('Mix'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(PlaylistDetailScreen), findsOneWidget);
        expect(find.byTooltip('Изменить плейлист'), findsNothing);
        final save = find.byTooltip('Сохранить в закладки');
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pump();
        final controller = PlayerController.instance;
        expect(controller.playlistById('community_abc')?.author, 'Alex');
        await tester.tap(find.byTooltip('Убрать из закладок'));
        await tester.pump();
        expect(controller.playlistById('community_abc'), isNull);
      },
      () => MockClient(
        (r) async => http.Response(
          r.url.path.endsWith('/abc')
              ? jsonEncode({
                  'author': 'Alex',
                  'payload': Community.snapshot(
                    MusicPlaylist(
                      id: 'abc',
                      name: 'Mix',
                      tracks: [
                        const PlayerTrack(
                          title: 'Song',
                          artist: 'Artist',
                          duration: Duration(seconds: 60),
                          icon: Icons.music_note,
                          color: Colors.white,
                          deezerId: 123,
                        ),
                      ],
                    ),
                  ),
                })
              : jsonEncode([
                  {'id': 'abc', 'title': 'Mix', 'count': 3, 'author': 'Alex'},
                ]),
          200,
        ),
      ),
    );
  });

  testWidgets('publication samples the playlist through the lens shader', (
    tester,
  ) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: const ColoredBox(color: Colors.deepOrange),
        ),
      ),
    );
    await tester.runAsync(() async {
      await ui.FragmentProgram.fromAsset('shaders/publication.frag');
    });
    final context = key.currentContext!;
    final source = context.findRenderObject() as RenderRepaintBoundary;
    final answer = showDialog<bool>(
      context: context,
      builder: (_) =>
          PublicationDialog(source: source, title: 'Mix', author: 'Alex'),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(LiquidGlass),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
    await tester.drag(find.text('«Mix»'), const Offset(30, 20));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(await answer, isFalse);
  });

  testWidgets('glass dialog fits a narrow screen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 580));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PublicationDialog(title: 'Mix', author: 'Alex'),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsWidgets);
    expect(find.text('Опубликовать'), findsOneWidget);
    expect(find.text('Отмена'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
