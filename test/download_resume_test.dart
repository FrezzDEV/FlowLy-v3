import 'dart:async';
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
  late PlayerController player;
  late PlayerTrack song;
  var number = 0;
  var lookups = 0;
  final data = [...testContainer, ...List.generate(9984, (i) => i % 251)];
  final requests = <http.BaseRequest>[];
  final progress = <int>[];
  const marker = '"version-one"';
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    player = PlayerController.instance;
    player.retryDelay = Duration.zero;
    final store = LibraryStore(NativeDatabase.memory());
    LibraryStore.injected = store;
    await store.load();
    root = await Directory.systemTemp.createTemp('flowly-resume');
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => root.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.frezzdev.flowly/newpipe'),
      (call) async {
        if (call.method != 'resolveAudioStream') return null;
        return {
          'url': 'https://fixture.invalid/file/${++lookups}?token=secret',
          'format': 'm4a',
        };
      },
    );
  });
  setUp(() {
    number++;
    requests.clear();
    progress.clear();
    lookups = 0;
    song = PlayerTrack(
      title: 'Test $number',
      artist: 'Test',
      videoId: 'abcdefghijk',
      deezerId: number,
      duration: Duration.zero,
      icon: Icons.music_note,
      color: Colors.white,
    );
  });
  tearDownAll(() async {
    await LibraryStore.injected!.close();
    await root.delete(recursive: true);
  });

  Future<String> run(http.StreamedResponse Function(int) respond) =>
      http.runWithClient(
        () => player.downloadTrack(song, onProgress: (n, _) => progress.add(n)),
        () => MockClient.streaming((request, body) async {
          if (request.url.host != 'fixture.invalid') {
            return http.StreamedResponse(const Stream.empty(), 204);
          }
          requests.add(request);
          return respond(requests.length);
        }),
      );
  http.StreamedResponse broken({bool tag = true, bool error = false}) =>
      http.StreamedResponse(
        () async* {
          yield data.sublist(0, 6000);
          if (error) throw http.ClientException('network interrupted');
        }(),
        200,
        contentLength: data.length,
        headers: {if (tag) 'etag': marker},
      );
  http.StreamedResponse tail({
    int from = 6000,
    String? tag = marker,
    bool changed = false,
  }) {
    final payload = data.sublist(from);
    if (changed) payload[10] ^= 1;
    return http.StreamedResponse(
      Stream.fromIterable([payload.sublist(0, 8), payload.sublist(8)]),
      206,
      contentLength: payload.length,
      headers: {
        'content-range': 'bytes $from-9999/10000',
        if (tag != null) 'etag': tag,
      },
    );
  }

  http.StreamedResponse full() => http.StreamedResponse(
    Stream.value(data),
    200,
    contentLength: data.length,
  );
  List<FileSystemEntity> leftovers() => root
      .listSync(recursive: true)
      .where((f) => f.path.contains('.part'))
      .toList();

  for (final error in [false, true]) {
    test(
      'resumes an interrupted body after ${error ? "a network error" : "early EOF"}',
      () async {
        final path = await run((n) => n == 1 ? broken(error: error) : tail());
        expect(requests, hasLength(2));
        expect(requests.last.url, isNot(requests.first.url));
        expect(requests.last.headers['range'], 'bytes=6000-');
        expect(requests.last.headers['if-range'], marker);
        expect(progress, [6000, 6008, 10000]);
        expect(await File(path).readAsBytes(), data);
        expect(leftovers(), isEmpty);
      },
    );
  }
  test('each interruption picks up at the latest completed byte', () async {
    final path = await run((n) {
      if (n == 1) return broken();
      if (n == 2) {
        return http.StreamedResponse(
          Stream.value(data.sublist(6000, 8000)),
          206,
          headers: {'content-range': 'bytes 6000-9999/10000', 'etag': marker},
          contentLength: 4000,
        );
      }
      return tail(from: 8000);
    });
    expect(requests.map((r) => r.headers['range']), [
      null,
      'bytes=6000-',
      'bytes=8000-',
    ]);
    expect(await File(path).readAsBytes(), data);
    expect(leftovers(), isEmpty);
  });
  test('range ignored with 200 replaces old bytes', () async {
    final path = await run((n) => n == 1 ? broken() : full());
    expect(requests.last.headers['range'], 'bytes=6000-');
    expect(await File(path).readAsBytes(), data);
    expect(leftovers(), isEmpty);
  });
  for (final reason in ['etag', 'offset', '416']) {
    test('rejects a mismatched range ($reason) before starting over', () async {
      final path = await run((n) {
        if (n == 1) return broken();
        if (n == 2) {
          return switch (reason) {
            'etag' => tail(tag: '"another"'),
            'offset' => tail(from: 6010),
            _ => http.StreamedResponse(const Stream.empty(), 416),
          };
        }
        return full();
      });
      expect(requests, hasLength(3));
      expect(requests.last.headers['range'], isNull);
      expect(await File(path).readAsBytes(), data);
    });
  }
  for (final changed in [false, true]) {
    test('without ETag verifies overlapping bytes, changed=$changed', () async {
      final path = await run(
        (n) => n == 1
            ? broken(tag: false)
            : n == 2
            ? tail(from: 1904, tag: null, changed: changed)
            : full(),
      );
      expect(requests[1].headers['range'], 'bytes=1904-');
      expect(requests, hasLength(changed ? 3 : 2));
      expect(await File(path).readAsBytes(), data);
    });
  }
  test(
    'a later download picks up a saved checkpoint without storing a URL',
    () async {
      await expectLater(
        run(
          (n) => n == 1
              ? broken()
              : http.StreamedResponse(const Stream.empty(), 429),
        ),
        throwsA(isA<HttpException>()),
      );
      expect(leftovers(), hasLength(2));
      final metadata =
          leftovers().singleWhere((f) => f.path.endsWith('.json')) as File;
      expect(await metadata.readAsString(), isNot(contains('secret')));
      final path = await run((n) => tail());
      expect(requests, hasLength(3));
      expect(requests.last.headers['range'], 'bytes=6000-');
      expect(await File(path).readAsBytes(), data);
      expect(leftovers(), isEmpty);
    },
  );
  test('a stale checkpoint is replaced after one day', () async {
    await expectLater(
      run(
        (n) => n == 1
            ? broken()
            : http.StreamedResponse(const Stream.empty(), 429),
      ),
      throwsA(isA<HttpException>()),
    );
    final part =
        leftovers().singleWhere((f) => f.path.endsWith('.part')) as File;
    await part.setLastModified(
      DateTime.now().subtract(const Duration(hours: 25)),
    );
    final path = await run((_) => full());
    expect(requests.last.headers['range'], isNull);
    expect(await File(path).readAsBytes(), data);
    expect(leftovers(), isEmpty);
  });
  test('explicit cancellation removes checkpoint and bytes', () async {
    void cancel() {
      if (player.downloadStageOf(song) == 'Докачивание') {
        player.pendingCancellation(song)?.call();
      }
    }

    player.downloadRevision.addListener(cancel);
    addTearDown(() => player.downloadRevision.removeListener(cancel));
    await expectLater(run((n) => broken()), throwsA(isA<DownloadCancelled>()));
    expect(requests, hasLength(1));
    expect(leftovers(), isEmpty);
  });
}
