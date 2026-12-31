import 'dart:async';
import 'dart:convert';

import 'package:flowly/core/data/providers/catalog_streams.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/radio_queue.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const track = PlayerTrack(
    title: 'Song',
    artist: 'Band',
    videoId: 'abcdefghijk',
    duration: Duration(seconds: 191),
    icon: Icons.music_note,
    color: Colors.white,
  );

  test(
    'a mislabeled excerpt never starts, then the full HLS stream plays',
    () async {
      SharedPreferences.setMockInitialValues({});
      const native = MethodChannel('com.frezzdev.flowly/newpipe');
      const audio = 'com.ryanheise.just_audio';
      final reports = <Map>[];
      final loaded = <String>[];
      final started = <int>[];
      var startedFull = Completer<void>();
      final searches = <String>[];
      final resolved = <String>[];
      var seconds = 30;
      var youtubeLookups = 0;
      messenger.setMockMethodCallHandler(
        const MethodChannel('flowly/playback_diagnostics'),
        (_) async => {
          'http_status': 403,
          'exo_code': 2004,
          'exo_name': 'ERROR_CODE_IO_BAD_HTTP_STATUS',
        },
      );
      messenger.setMockMethodCallHandler(native, (call) async {
        if (call.method == 'resolveAudioStream') {
          youtubeLookups++;
          return {
            'url': 'https://test.invalid/youtube/$youtubeLookups?token=private',
            'format': 'm4a',
          };
        }
        if (call.method == 'searchCatalog') {
          final provider = call.arguments['provider'] as String;
          searches.add(provider);
          if (provider == 'bandcamp') {
            return [
              {
                'provider_id': 'band/track/song',
                'artist': 'Band',
                'title': 'Song',
                'duration_sec': 0,
              },
            ];
          }
          return [
            for (final slug in ['clip', 'song'])
              {
                'provider_id': 'band/$slug',
                'artist': 'Band',
                'title': 'Song',
                'duration_sec': 191,
              },
          ];
        }
        if (call.method == 'resolveCatalog') {
          final id = call.arguments['id'] as String;
          resolved.add(id);
          return {
            'url': 'https://test.invalid/$id',
            'duration_sec': 191,
            'hls': true,
          };
        }
        return null;
      });
      messenger.setMockMethodCallHandler(
        const MethodChannel('$audio.methods'),
        (call) async {
          if (call.method == 'init') {
            final id = call.arguments['id'];
            final events = '$audio.events.$id';
            messenger.setMockMethodCallHandler(
              MethodChannel(events),
              (_) async => null,
            );
            messenger.setMockMethodCallHandler(
              MethodChannel('$audio.data.$id'),
              (_) async => null,
            );
            messenger.setMockMethodCallHandler(
              MethodChannel('$audio.methods.$id'),
              (call) async {
                if (call.method == 'load') {
                  final child = call.arguments['audioSource']['children'][0];
                  if (child['uri'].contains('/youtube') && youtubeLookups < 4) {
                    throw PlatformException(code: '0', message: 'Source error');
                  }
                  loaded.add(child['type'] as String);
                  seconds = child['uri'].endsWith('/clip') ? 30 : 191;
                  final micros = Duration(seconds: seconds).inMicroseconds;
                  await messenger.handlePlatformMessage(
                    events,
                    const StandardMethodCodec().encodeSuccessEnvelope({
                      'processingState': 3,
                      'updateTime': DateTime.now().millisecondsSinceEpoch,
                      'updatePosition': 0,
                      'bufferedPosition': 0,
                      'duration': micros,
                      'currentIndex': 0,
                    }),
                    (_) {},
                  );
                  return {'duration': micros};
                }
                if (call.method == 'play') {
                  started.add(seconds);
                  if (seconds == 191) startedFull.complete();
                }
                return {};
              },
            );
          }
          return {};
        },
      );
      final player = PlayerController.instance;
      player.retryDelay = Duration.zero;
      player.debugRadioSources = (_) => const RadioSources();
      await http.runWithClient(
        () async {
          await player.playFromCatalog(track, Catalog.soundcloud);
          await startedFull.future.timeout(const Duration(seconds: 3));
          expect(resolved, ['band/clip', 'band/song']);
          expect(player.playbackError, isNull);
          expect(loaded, ['hls', 'hls']);
          expect(started, [191]);
          expect(player.playingCatalog, Catalog.soundcloud);
          await player.pausePlayback();
          expect(searches, ['soundcloud']);
          // Automatic mode tries the next service if the first returns a clip.
          startedFull = Completer<void>();
          await player.playFromCatalog(track, null);
          await startedFull.future.timeout(const Duration(seconds: 3));
          expect(searches, ['soundcloud', 'soundcloud', 'bandcamp']);
          expect(player.playingCatalog, Catalog.bandcamp);
          expect(youtubeLookups, 2);
          expect(started, [191, 191]);
          await player.pausePlayback();

          // A fresh link for the same upload succeeds without a manual skip.
          startedFull = Completer<void>();
          await player.playFromCatalog(track, null);
          await startedFull.future.timeout(const Duration(seconds: 3));
          expect(youtubeLookups, 4);
          expect(player.playingCatalog, isNull);
          expect(player.playbackError, isNull);
          expect(started, [191, 191, 191]);
          expect(searches, ['soundcloud', 'soundcloud', 'bandcamp']);
          await player.pausePlayback();
        },
        () => MockClient((r) async {
          if (r.url.path.endsWith('/playback/errors')) {
            reports.add(jsonDecode(utf8.decode(r.bodyBytes)) as Map);
            return http.Response('', 204);
          }
          return http.Response('', 404);
        }),
      );
      expect(reports.map((event) => event['provider']), [
        'soundcloud',
        'youtube_music',
      ]);
      expect(reports.first['reason'], 'duration_mismatch');
      expect(reports.last['stage'], 'open');
      expect(reports.last['http_status'], 403);
      expect(reports.last['player_code'], 0);
      expect(reports.toString(), isNot(contains('private')));
    },
  );
}
