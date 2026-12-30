// Run only with --dart-define=FLOWLY_API_BASE_URL=https://mock.invalid
import 'dart:async';
import 'dart:convert';
import 'package:flowly/core/data/api/flowly_api_service.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/radio_queue.dart';
import 'package:flowly/features/player/stream_resolver.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

PlayerTrack track(int id) => PlayerTrack(
  title: 't$id',
  artist: 'a$id',
  icon: Icons.music_note,
  color: Colors.white,
  duration: const Duration(minutes: 3),
  deezerId: id,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final api = FlowLyApiService.instance;
  group(
    'configured API',
    () {
      late final PlayerController p;
      setUpAll(() {
        p = PlayerController.instance;
        expect(FlowLyApiService.baseUrl, 'https://mock.invalid');
        p.debugRadioSources = (_) => const RadioSources();
        p.retryDelay = Duration.zero;
      });
      test(
        'Previous without history leaves the current track and sends no skip',
        () async {
          final sent = <dynamic>[];
          p.debugStartPlayback = (_) async => null;
          await http.runWithClient(
            () async {
              await p.playTrack(track(1), queue: [track(1), track(2)]);
              p.previous(restart: false);
              await Future<void>.delayed(Duration.zero);
              expect(p.currentTrack.deezerId, 1);
              await api.flushEvents();
              expect(sent, isEmpty);
            },
            () => MockClient((r) async {
              if (r.url.path.endsWith('/anonymous')) {
                return http.Response('{"access_token":"test"}', 200);
              }
              if (r.url.path.endsWith('/events/batch')) {
                final data = jsonDecode(r.body)['events'] as List;
                sent.addAll(data);
                return http.Response(
                  jsonEncode({
                    'processed_event_ids': [data.first['event_id']],
                  }),
                  200,
                );
              }
              return http.Response('', 404);
            }),
          );
        },
      );
      test(
        'an event queued during a batch is sent without another trigger',
        () async {
          final started = Completer<void>(), release = Completer<void>();
          final sent = <int>[];
          await http.runWithClient(
            () async {
              final one = api.recordPlay(11);
              await started.future.timeout(const Duration(seconds: 3));
              final two = api.recordPlay(22);
              await Future.delayed(const Duration(milliseconds: 80));
              release.complete();
              await Future.wait([one, two]);
              expect(sent, [11, 22]);
              final prefs = await SharedPreferences.getInstance();
              expect(
                jsonDecode(prefs.getString('flowly.api.events.guest')!),
                isEmpty,
              );
              await api.flushEvents();
              expect(sent, [11, 22]);
            },
            () => MockClient((r) async {
              if (r.url.path.endsWith('/anonymous')) {
                return http.Response('{"access_token":"test"}', 200);
              }
              if (!r.url.path.endsWith('/events/batch')) {
                return http.Response('', 404);
              }
              final data = jsonDecode(r.body)['events'] as List;
              if (!started.isCompleted) started.complete();
              await release.future;
              for (final e in data) {
                sent.add(e['deezer_id'] as int);
              }
              return http.Response(
                jsonEncode({
                  'processed_event_ids': data
                      .map((e) => e['event_id'])
                      .toList(),
                }),
                200,
              );
            }),
          );
        },
      );
      test('temporary stream errors keep the next track selected', () async {
        await http.runWithClient(() async {
          String failure = '';
          try {
            await api.resolveYouTubeVideoId(102);
          } catch (e) {
            failure = e.toString();
          }
          expect(failure, 'FlowLy API HTTP 503');
          expect(isNetworkError(failure), isTrue);
          expect(isNetworkError('FlowLy API HTTP 502'), isTrue);
          expect(isNetworkError('FlowLy API HTTP 429'), isTrue);
          p.debugStartPlayback = (t) async =>
              t.deezerId == 102 ? failure : null;
          await p.playTrack(
            track(101),
            queue: [track(101), track(102), track(103), track(104)],
          );
          await p.handleTrackCompleted();
          expect(p.currentTrack.deezerId, 102);
        }, () => MockClient((r) async => http.Response('', 503)));
      });
      test('a rate limit delays stream lookup across tracks', () async {
        var calls = 0;
        await http.runWithClient(
          () async {
            for (final id in [80, 81]) {
              await expectLater(
                api.resolveYouTubeVideoId(id),
                throwsA(
                  isA<FlowLyApiException>()
                      .having((e) => e.statusCode, 'status code', 429)
                      .having(
                        (e) => e.retryAfter!.inSeconds,
                        'retry delay',
                        greaterThan(15),
                      ),
                ),
              );
            }
            expect(calls, 1);
          },
          () => MockClient((r) async {
            calls++;
            return http.Response('', 429, headers: {'retry-after': '30'});
          }),
        );
      });
    },
    skip: FlowLyApiService.baseUrl == 'https://mock.invalid'
        ? false
        : 'Run with --dart-define=FLOWLY_API_BASE_URL=https://mock.invalid',
  );
}
