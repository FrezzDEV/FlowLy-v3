import 'dart:convert';

import 'package:flowly/core/data/providers/catalog_streams.dart';
import 'package:flowly/core/data/providers/common/stream_provider.dart';
import 'package:flowly/features/player/external_catalogs.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/radio_queue.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const track = TrackQuery(
  title: 'Song',
  artist: 'Band',
  duration: Duration(seconds: 191),
);
const channel = MethodChannel('com.frezzdev.flowly/newpipe');
const streams = CatalogStreams(owner: 'listener');

http.Response jsonResponse(Object data) => http.Response(jsonEncode(data), 200);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  for (final source in [Catalog.bandcamp, Catalog.soundcloud]) {
    test(
      '${source.name} resolves a fresh stream, verifies duration and supports HLS',
      () async {
        final id = source == Catalog.bandcamp ? 'band/track/song' : 'band/song';
        var duration = 191;
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.arguments['provider'], source.name);
          if (call.method == 'searchCatalog') {
            expect(call.arguments['query'], 'Band Song');
            return [
              {
                'title': 'Song',
                'artist': 'Band',
                'provider_id': id,
                'duration_sec': source == Catalog.bandcamp ? 0 : 191,
              },
            ];
          }
          expect(call.method, 'resolveCatalog');
          expect(call.arguments['id'], id);
          return {
            'url': 'https://cdn.invalid/music',
            'duration_sec': duration,
            'hls': true,
          };
        });
        final ids = await http.runWithClient(
          () => streams.find(source, track),
          () => MockClient((_) async => http.Response('', 404)),
        );
        expect(ids, ['${source.name}:$id']);
        expect((await streams.resolve(ids.first, track.duration)).hls, isTrue);
        duration = 30;
        await expectLater(
          streams.resolve(ids.first, track.duration),
          throwsA(same(noFullTrack)),
        );
      },
    );
  }

  test('access is isolated per listener', () async {
    await streams.saveToken(Catalog.vk, 'secret');
    expect(
      await const CatalogStreams(owner: 'other').token(Catalog.vk),
      isNull,
    );
  });

  test(
    'VK uses form auth, skips clips and sends only matching metadata to FlowLy',
    () async {
      await streams.saveToken(Catalog.vk, 'secret');
      final row = {
        'id': 10,
        'owner_id': -2,
        'title': 'Song',
        'artist': 'Band',
        'duration': 191,
        'url': 'https://cdn.invalid/song.mp3?private=1',
      };
      final seen = <String>[];
      await http.runWithClient(
        () async {
          expect(await streams.find(Catalog.vk, track), ['vk:-2_10']);
          final audio = await streams.resolve('vk:-2_10', track.duration);
          expect(audio.uri.path, '/song.mp3');
        },
        () => MockClient((request) async {
          seen.add(request.url.path);
          expect(request.url.toString(), isNot(contains('secret')));
          if (request.url.host == 'api.vk.com') {
            expect(request.bodyFields['access_token'], 'secret');
            if (request.url.path.endsWith('search')) {
              return jsonResponse({
                'response': {
                  'items': [
                    {...row, 'id': 11, 'stream_duration': 30},
                    row,
                  ],
                },
              });
            }
            expect(request.bodyFields['audios'], '-2_10');
            return jsonResponse({
              'response': [row],
            });
          }
          expect(request.body, isNot(contains('secret')));
          expect(request.body, isNot(contains('private')));
          expect(jsonDecode(request.body)['candidates'], hasLength(1));
          return jsonResponse({
            'provider': 'vk',
            'ids': ['-2_10', '43_99'],
          });
        }),
      );
      expect(seen, [
        '/method/audio.search',
        endsWith('/stream/match'),
        '/method/audio.getById',
      ]);
      await streams.saveToken(Catalog.vk, null);
      expect(await streams.token(Catalog.vk), isNull);
    },
  );

  test(
    'Yandex search uses device OAuth and no credentials reach the matcher',
    () async {
      await streams.saveToken(Catalog.yandex, 'private');
      final ids = await http.runWithClient(
        () => streams.find(Catalog.yandex, track),
        () => MockClient((request) async {
          if (request.url.host == 'api.music.yandex.net') {
            expect(request.headers['Authorization'], 'OAuth private');
            return jsonResponse({
              'result': {
                'tracks': {
                  'results': [
                    {
                      'id': '75',
                      'title': 'Song',
                      'artists': [
                        {'name': 'Band'},
                      ],
                      'durationMs': 191500,
                    },
                  ],
                },
              },
            });
          }
          expect(request.headers['Authorization'], isNull);
          expect(request.body, isNot(contains('private')));
          return jsonResponse({
            'provider': 'yandex',
            'ids': ['75'],
          });
        }),
      );
      expect(ids, ['yandex:75']);
    },
  );

  test(
    'Yandex never chooses preview or an untrusted download-info endpoint',
    () {
      const info = {
        'preview': false,
        'codec': 'mp3',
        'bitrateInKbps': 128,
        'downloadInfoUrl':
            'https://storage.mds.yandex.net/file-download-info/example',
      };
      final preview = {
        ...info,
        'preview': true,
        'bitrateInKbps': 320,
        'downloadInfoUrl': 'https://cdn.invalid/',
      };
      expect(
        CatalogStreams.selectYandexInfo([preview, info], 320),
        info['downloadInfoUrl'],
      );
      expect(
        () => CatalogStreams.selectYandexInfo([preview], 320),
        throwsA(same(noFullTrack)),
      );
      expect(
        () => CatalogStreams.selectYandexInfo([
          {...preview, 'preview': false},
        ], 320),
        throwsA(same(noFullTrack)),
      );
    },
  );

  test('missing or clipped decoder duration fails closed', () {
    expect(fullDuration(0, 191), isFalse);
    expect(fullDuration(30, 191), isFalse);
    expect(fullDuration(30, 33), isFalse);
    expect(fullDuration(30, 30), isTrue);
    expect(fullDuration(189, 191), isTrue);
  });

  test(
    'manual source selection restarts the same track and preserves its queue',
    () async {
      final player = PlayerController.instance;
      player.debugRadioSources = (_) => const RadioSources();
      var starts = 0;
      player.debugStartPlayback = (_) async {
        starts++;
        return null;
      };
      PlayerTrack song(int id) => PlayerTrack(
        title: 'Song $id',
        artist: 'Band',
        icon: Icons.music_note,
        color: Colors.white,
        duration: track.duration,
        deezerId: id,
      );
      await player.playTrack(song(1), queue: [song(1), song(2)]);
      await player.playFromCatalog(song(1), Catalog.bandcamp);
      expect(starts, 2);
      expect(player.queue.take(2).map((t) => t.deezerId), [1, 2]);
    },
  );

  testWidgets('source menu connects and disconnects the current profile', (
    tester,
  ) async {
    const item = PlayerTrack(
      title: 'Song',
      artist: 'Band',
      color: Colors.white,
      icon: Icons.music_note,
      duration: Duration(seconds: 191),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCatalogs(context, item),
              child: const Text('Sources'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Sources'));
    await tester.pumpAndSettle();
    for (final source in Catalog.values) {
      expect(find.text(source.label), findsOneWidget);
    }
    await tester.tap(find.byTooltip('Доступ к VK Музыка'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isTrue,
    );
    await tester.enterText(find.byType(TextField), 'example');
    await tester.pump();
    await tester.tap(find.text('Подключить'));
    await tester.pumpAndSettle();
    final service = PlayerController.instance.catalogs;
    expect(await service.token(Catalog.vk), 'example');
    await tester.tap(find.byTooltip('Доступ к VK Музыка'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отключить'));
    await tester.pumpAndSettle();
    expect(await service.token(Catalog.vk), isNull);
  });
}
