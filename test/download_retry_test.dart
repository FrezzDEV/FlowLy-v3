import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'audio_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory root;
  late final PlayerController player;
  final ids = <String>[];
  final reports = <Map>[];
  const original = 'aaaaaaaaaaa';
  const alternate = 'bbbbbbbbbbb';
  PlayerTrack song(String title) => PlayerTrack(
    title: title,
    artist: 'Band',
    videoId: original,
    deezerId: title.hashCode,
    icon: Icons.music_note,
    color: Colors.white,
    duration: const Duration(minutes: 3),
  );

  setUpAll(() async {
    player = PlayerController.instance;
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('flowly-retry');
    final store = LibraryStore(NativeDatabase.memory());
    LibraryStore.injected = store;
    await store.load();
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => root.path,
    );
  });
  tearDownAll(() async {
    await LibraryStore.injected!.close();
    await root.delete(recursive: true);
  });

  Future<String> run(
    PlayerTrack track,
    Future<http.Response> Function(http.Request) body, {
    bool timeoutFirstLookup = false,
  }) {
    ids.clear();
    reports.clear();
    player.retryDelay = Duration.zero;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.frezzdev.flowly/newpipe'),
      (call) async {
        if (call.method == 'searchMusic') {
          return [
            {
              'videoId': alternate,
              'title': track.title,
              'uploader': 'Band',
              'duration': 180,
            },
          ];
        }
        if (call.method != 'resolveAudioStream') return null;
        final id = call.arguments['videoId'] as String;
        ids.add(id);
        if (timeoutFirstLookup && ids.length == 1) {
          throw PlatformException(code: 'NEWPIPE_TIMEOUT');
        }
        return {
          'url': 'https://media.invalid/$id/${ids.length}',
          'format': 'm4a',
        };
      },
    );
    return http.runWithClient(
      () => player.downloadTrack(track),
      () => MockClient((request) async {
        if (request.url.host == 'media.invalid') return body(request);
        if (request.url.path.endsWith('/playback/errors')) {
          reports.add(jsonDecode(utf8.decode(request.bodyBytes)) as Map);
          return http.Response('', 204);
        }
        return http.Response('', 404);
      }),
    );
  }

  test(
    'fresh URL recovers a temporary transfer failure without switching uploads',
    () async {
      final path = await run(
        song('Transient'),
        (r) async => r.url.path.endsWith('/1')
            ? http.Response('', 503)
            : http.Response.bytes(testContainer, 200),
      );
      expect(ids, [original, original]);
      expect(await File(path).readAsBytes(), testContainer);
      expect(reports.single['stage'], 'download');
      expect(reports.single['http_status'], 503);
    },
  );

  test(
    'a broken body selects another match and only publishes verified bytes',
    () async {
      final path = await run(
        song('Corrupt'),
        (r) async => r.url.path.contains(original)
            ? http.Response.bytes(List.filled(64, 0), 200)
            : http.Response.bytes(testContainer, 200),
      );
      expect(ids, [original, alternate]);
      expect(await File(path).readAsBytes(), testContainer);
      expect(reports.single['reason'], 'invalid_audio');
      expect(
        root.listSync(recursive: true).where((f) => f.path.endsWith('.part')),
        isEmpty,
      );
    },
  );

  test('resolver timeout retries the same ID before downloading', () async {
    final path = await run(
      song('Timeout'),
      (_) async => http.Response.bytes(testContainer, 200),
      timeoutFirstLookup: true,
    );
    expect(ids, [original, original]);
    expect(await File(path).readAsBytes(), testContainer);
    expect(reports.single['reason'], 'timeout');
  });

  test('rate limit does not trigger more requests', () async {
    await expectLater(
      run(song('Limited'), (_) async => http.Response('', 429)),
      throwsA(isA<HttpException>()),
    );
    expect(ids, [original]);
  });

  test('cancel during retry stops before the second URL lookup', () async {
    final track = song('Cancel');
    void cancel() {
      if (player.downloadStageOf(track) == 'Повторная попытка') {
        player.pendingCancellation(track)?.call();
      }
    }

    player.downloadRevision.addListener(cancel);
    addTearDown(() => player.downloadRevision.removeListener(cancel));
    await expectLater(
      run(track, (_) async => http.Response('', 503)),
      throwsA(isA<DownloadCancelled>()),
    );
    expect(ids, [original]);
    expect(player.hasDownload(track), isFalse);
  });
}
