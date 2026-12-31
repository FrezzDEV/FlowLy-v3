import 'dart:async';
import 'dart:convert';

import 'package:flowly/core/data/api/flowly_api_service.dart';
import 'package:flowly/features/player/models.dart';
import 'package:flowly/features/player/playback_diagnostics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const native = MethodChannel('flowly/playback_diagnostics');
  const track = PlayerTrack(
    title: 'Песня',
    artist: 'Artist',
    duration: Duration(minutes: 3),
    icon: Icons.music_note,
    color: Colors.white,
    videoId: 'abcdefghijk',
    previewUrl: 'https://secret.invalid',
    localAudioPath: '/private/file',
  );
  tearDown(() => messenger.setMockMethodCallHandler(native, null));

  test(
    'source error 0 preserves the HTTP cause and excludes raw details',
    () async {
      messenger.setMockMethodCallHandler(native, (call) async {
        expect(call.method, 'takeError');
        return {
          'exo_code': 2004,
          'exo_name': 'ERROR_CODE_IO_BAD_HTTP_STATUS',
          'http_status': 403,
          'reason': 'http',
          'url': 'https://secret.invalid',
        };
      });
      final log = PlaybackDiagnostics();
      final sent = <http.Request>[];
      await http.runWithClient(
        () async {
          for (var attempt = 0; attempt < 2; attempt++) {
            await log.report(
              track,
              'youtube_music',
              'open',
              PlayerException(
                0,
                'Source error https://example.invalid?token=secret',
                0,
              ),
            );
          }
        },
        () => MockClient((r) async {
          sent.add(r);
          return http.Response('', 204);
        }),
      );
      final request = sent.single;
      expect(
        request.url.toString(),
        '${FlowLyApiService.communityBase}/playback/errors',
      );
      expect(request.method, 'POST');
      expect(request.headers['Authorization'], isNull);
      expect(request.followRedirects, isFalse);
      final body = utf8.decode(request.bodyBytes);
      expect(body, isNot(matches(RegExp('secret|https|private|abcdefghijk'))));
      final data = jsonDecode(body);
      expect(data['title'], 'Песня');
      expect(data['provider'], 'youtube_music');
      expect(data['stage'], 'open');
      expect(data['player_code'], 0);
      expect(data['http_status'], 403);
      expect(data['exo_name'], 'ERROR_CODE_IO_BAD_HTTP_STATUS');
      expect(DateTime.parse(data['occurred_at']).isUtc, isTrue);
    },
  );

  test(
    'DNS has no invented status, transport failure is harmless, cancellations are ignored',
    () async {
      messenger.setMockMethodCallHandler(
        native,
        (_) async => {'reason': 'dns', 'exo_code': 2001},
      );
      final sent = <Map>[];
      final log = PlaybackDiagnostics();
      await http.runWithClient(
        () async {
          await log.report(
            track,
            'soundcloud',
            'play',
            PlayerException(0, 'Source error', 0),
          );
          await log.report(
            track,
            'soundcloud',
            'open',
            PlayerInterruptedException('cancel'),
          );
          await log.report(track, 'vk', 'refresh', TimeoutException('secret'));
        },
        () => MockClient((r) async {
          sent.add(jsonDecode(utf8.decode(r.bodyBytes)) as Map);
          throw http.ClientException('unreachable');
        }),
      );
      expect(sent.map((row) => row['reason']), ['dns', 'timeout']);
      expect(sent.first.containsKey('http_status'), isFalse);
    },
  );

  test('redacts suspicious metadata and limits bursts', () async {
    final log = PlaybackDiagnostics();
    final sent = <String>[];
    await http.runWithClient(
      () async {
        for (var n = 0; n < 20; n++) {
          final item = PlayerTrack(
            title: 'Song $n',
            artist: 'https://private.invalid',
            duration: track.duration,
            icon: track.icon,
            color: track.color,
          );
          await log.report(
            item,
            'bandcamp',
            'resolve',
            PlatformException(code: 'BAD', message: 'private'),
          );
        }
      },
      () => MockClient((r) async {
        sent.add(utf8.decode(r.bodyBytes));
        return http.Response('', 204);
      }),
    );
    expect(sent, hasLength(12));
    expect(sent.join(), isNot(contains('private')));
  });
}
