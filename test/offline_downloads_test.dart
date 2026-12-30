import 'audio_fixture.dart';
import 'dart:async';
import 'dart:io';
import 'package:drift/native.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/radio_queue.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Transfer extends http.BaseClient {
  final data = StreamController<List<int>>();
  final started = Completer<void>();
  final int? length;
  final bool stall;
  final String? mime;
  Transfer({this.length = 16, this.stall = false, this.mime});
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.host != 'mock.invalid') {
      return http.StreamedResponse(const Stream.empty(), 404);
    }
    started.complete();
    if (stall) return Completer<http.StreamedResponse>().future;
    return http.StreamedResponse(
      data.stream,
      200,
      contentLength: length,
      headers: {if (mime != null) 'content-type': mime!},
    );
  }

  @override
  void close() {
    data.close();
  }

  Future<void> wait() => started.future.timeout(const Duration(seconds: 4));
  Future<void> finish([int bytes = 16]) async {
    data.add(testContainer.sublist(0, bytes));
    await data.close();
  }
}

PlayerTrack song(int n) => PlayerTrack(
  title: 'Fixture $n',
  artist: 'Demo',
  videoId: 'abcdefghij$n',
  deezerId: 800 + n,
  icon: Icons.music_note,
  color: Colors.white,
  duration: Duration.zero,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late final PlayerController p;
  late final LibraryStore db;
  late final Directory folder;
  setUpAll(() async {
    p = PlayerController.instance;
    db = LibraryStore(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    LibraryStore.injected = db;
    await db.load();
    folder = await Directory.systemTemp.createTemp('flowly-transfers-');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => folder.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.frezzdev.flowly/newpipe'),
      (call) async => {'url': 'https://mock.invalid/bytes', 'format': 'm4a'},
    );
  });
  tearDownAll(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  for (final stall in [true, false]) {
    test(
      'timeout waiting for ${stall ? "headers" : "bytes"} clears staging',
      () async {
        final client = Transfer(stall: stall);
        final track = song(0);
        // Only advance the transfer timer. Leave test timeouts and platform
        // channel calls untouched.
        await runZoned(
          () => http.runWithClient(
            () => expectLater(
              p.downloadTrack(track),
              throwsA(isA<TimeoutException>()),
            ),
            () => client,
          ),
          zoneSpecification: ZoneSpecification(
            createTimer: (self, parent, zone, duration, callback) =>
                parent.createTimer(
                  zone,
                  duration == const Duration(seconds: 30)
                      ? const Duration(milliseconds: 25)
                      : duration,
                  callback,
                ),
          ),
        );
        expect(p.hasDownload(track), isFalse);
        expect(p.isDownloadInProgress(track), isFalse);
        expect(
          folder
              .listSync(recursive: true)
              .where((e) => e.path.endsWith('.part')),
          isEmpty,
        );
      },
    );
  }

  test('a valid container marker cannot override a text response', () async {
    final client = Transfer(mime: 'text/html; charset=utf-8');
    await http.runWithClient(() async {
      final track = song(0);
      final result = expectLater(
        p.downloadTrack(track),
        throwsA(isA<FormatException>()),
      );
      await client.wait();
      client.data.add(testContainer);
      await result;
      expect(p.hasDownload(track), isFalse);
    }, () => client);
  });

  for (final bytes in [0, 3]) {
    test(
      'rejects a short body of $bytes bytes without a known length',
      () async {
        final client = Transfer(length: null);
        await http.runWithClient(() async {
          final track = song(0);
          final result = expectLater(
            p.downloadTrack(track),
            bytes == 0
                ? throwsA(isA<HttpException>())
                : throwsA(isA<FormatException>()),
          );
          await client.wait();
          await client.finish(bytes);
          await result;
          expect(p.hasDownload(track), isFalse);
        }, () => client);
      },
    );
  }

  test('batch awaits the same transfer and reports its failure', () async {
    final track = song(1), client = Transfer();
    await http.runWithClient(() async {
      final single = p.downloadTrack(track);
      await client.wait();
      final batch = p.downloadTracks([track], batchId: 'one');
      expect(p.batchProgressOf('one'), 0);
      expect(p.isDownloadInProgress(track), isTrue);
      final failed = expectLater(single, throwsA(isA<HttpException>()));
      await client.finish(3);
      await failed;
      expect(await batch, hasLength(1));
      expect(p.batchProgressOf('one'), isNull);
      expect(p.hasDownload(track), isFalse);
      expect(p.downloadProgressOf(track), isNull);
      expect(
        folder.listSync(recursive: true).where((x) => x.path.endsWith('.part')),
        isEmpty,
      );
    }, () => client);
  });

  test(
    'cancelling offline recommendations stops the transfer and publication',
    () async {
      final track = song(2), client = Transfer();
      await http.runWithClient(() async {
        PlayerController.catalog = [track];
        await p.setExcludedTags([]);
        final result = p.downloadRecommendations();
        await client.wait();
        p.cancelOfflineDownload();
        expect(p.isSavingOffline, isFalse);
        expect(p.isDownloadInProgress(track), isFalse);
        await result;
        expect(p.hasDownload(track), isFalse);
        expect(p.offlineStatus, contains('остановлена'));
      }, () => client);
    },
  );

  test(
    'cancel retry isolates the stale confirmation and reports transferred bytes',
    () async {
      final track = song(3), a = Transfer(), b = Transfer();
      await http.runWithClient(() async {
        final progress = Completer<void>();
        final single = p.downloadTrack(
          track,
          onProgress: (received, total) {
            if (!progress.isCompleted) progress.complete();
          },
        );
        await a.wait();
        a.data.add(testContainer.sublist(0, 8));
        await progress.future;
        expect(p.downloadProgressOf(track), .5);
        final cancel = p.pendingCancellation(track)!;
        final stopped = expectLater(single, throwsA(isA<DownloadCancelled>()));
        cancel();
        final retry = http.runWithClient(() => p.downloadTrack(track), () => b);
        await b.wait();
        cancel();
        await stopped;
        expect(p.isDownloadInProgress(track), isTrue);
        await b.finish();
        final path = await retry;
        expect(File(path).lengthSync(), 16);
        expect(p.downloadProgressOf(track), isNull);
        expect(p.hasDownload(track), isTrue);
      }, () => a);
    },
  );

  test('deleted file is not counted as downloaded', () async {
    final track = song(4), client = Transfer();
    await http.runWithClient(() async {
      final single = p.downloadTrack(track);
      await client.wait();
      await client.finish();
      final file = File(await single);
      expect(p.allDownloaded([track]), isTrue);
      await file.delete();
      expect(file.existsSync(), isFalse);
      expect(p.hasDownload(track), isFalse);
      expect(p.allDownloaded([track]), isFalse);
    }, () => client);
  });

  test(
    'a batch with unknown length does not display a fixed percentage',
    () async {
      final client = Transfer(length: null);
      await http.runWithClient(() async {
        final task = p.downloadTracks([song(11)], batchId: 'unknown');
        await client.wait();
        await Future<void>.delayed(Duration.zero);
        expect(p.downloadStageOf(song(11)), 'Скачивание');
        expect(p.isBatchInProgress('unknown'), isTrue);
        expect(p.batchProgressOf('unknown'), isNull);
        await client.finish();
        expect(await task, isEmpty);
        expect(p.isBatchInProgress('unknown'), isFalse);
      }, () => client);
    },
  );

  test('old offline job cannot complete a restarted one', () async {
    final a = Transfer(), b = Transfer(), first = song(5), second = song(6);
    PlayerController.catalog = [first];
    await p.setExcludedTags([]);
    final old = http.runWithClient(() => p.downloadRecommendations(), () => a);
    await a.wait();
    expect(p.isDownloadInProgress(first), isTrue);
    p.cancelOfflineDownload();
    PlayerController.catalog = [second];
    await p.setExcludedTags([]);
    final restarted = http.runWithClient(
      () => p.downloadRecommendations(),
      () => b,
    );
    await b.wait();
    expect(p.isSavingOffline, isTrue);
    expect(p.isDownloadInProgress(second), isTrue);
    await old;
    expect(p.isSavingOffline, isTrue);
    expect(p.offlineStatus, contains('остановить'));
    expect(p.isDownloadInProgress(second), isTrue);
    await b.finish();
    await restarted;
    expect(p.hasDownload(first), isFalse);
    expect(p.hasDownload(second), isTrue);
    expect(p.offlineStatus, contains('Скачано 1.'));
  });

  test('non-audio HTTP 200 body without length is rejected', () async {
    final track = song(7), client = Transfer(length: null);
    await http.runWithClient(() async {
      final single = p.downloadTrack(track);
      await client.wait();
      const errorPage = '<html>unavailable</html>';
      final failed = expectLater(single, throwsA(isA<FormatException>()));
      client.data.add(errorPage.codeUnits);
      await client.data.close();
      await failed;
      expect(p.hasDownload(track), isFalse);
    }, () => client);
  });

  test('single-song batch progress never decreases', () async {
    final track = song(8), client = Transfer();
    final progress = <double?>[];
    void observe() => progress.add(p.batchProgressOf('progress'));
    p.downloadRevision.addListener(observe);
    try {
      await http.runWithClient(() async {
        final work = p.downloadTracks([track], batchId: 'progress');
        await client.wait();
        await client.finish();
        expect(await work, isEmpty);
        expect(progress, containsAllInOrder([0.0, .99, 1.0, null]));
        expect(
          progress.whereType<double>(),
          orderedEquals(progress.whereType<double>().toList()..sort()),
        );
      }, () => client);
    } finally {
      p.downloadRevision.removeListener(observe);
    }
  });

  test(
    'removeAllDownloads waits for cancellation and stops pending items',
    () async {
      final track = song(9), client = Transfer();
      await http.runWithClient(() async {
        final single = p.downloadTrack(track);
        final cancelled = expectLater(
          single,
          throwsA(isA<DownloadCancelled>()),
        );
        await client.wait();
        final batch = p.downloadTracks([track, song(0)], batchId: 'clear');
        await p.removeAllDownloads();
        await cancelled;
        await batch;
        expect(p.isDownloadInProgress(track), isFalse);
        expect(p.savedTracks, isEmpty);
        expect(p.batchProgressOf('clear'), isNull);
        expect(
          folder
              .listSync(recursive: true)
              .where((e) => e.path.endsWith('.part')),
          isEmpty,
        );
      }, () => client);
    },
  );

  test(
    'temporary HTTP failure keeps the queue even with offline files',
    () async {
      final client = Transfer();
      final cached = song(12);
      await http.runWithClient(() async {
        final saved = p.downloadTrack(cached);
        await client.wait();
        await client.finish();
        await saved;
        expect(p.hasDownload(cached), isTrue);
        p.debugRadioSources = (_) => const RadioSources();
        try {
          final first = song(13), second = song(14);
          for (final code in [429, 503]) {
            p.debugStartPlayback = (track) async =>
                track == second ? 'FlowLy API HTTP $code' : null;
            await p.playTrack(first, queue: [first, second]);
            await p.handleTrackCompleted();
            expect(p.currentTrack, same(second));
          }
        } finally {
          p.debugStartPlayback = null;
          p.debugRadioSources = null;
        }
      }, () => client);
    },
  );
}
