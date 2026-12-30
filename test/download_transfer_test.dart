import 'audio_fixture.dart';
import 'dart:async';
import 'dart:io';
import 'package:drift/native.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Transfer extends http.BaseClient {
  final data = StreamController<List<int>>();
  final started = Completer<void>();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.host != 'local.invalid') {
      return http.StreamedResponse(const Stream.empty(), 404);
    }
    started.complete();
    return http.StreamedResponse(
      data.stream,
      200,
      contentLength: testContainer.length,
    );
  }

  @override
  void close() {
    data.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('cancellation removes partial data and cannot affect a retry', () async {
    final folder = await Directory.systemTemp.createTemp('flowly-test-');
    addTearDown(() => folder.delete(recursive: true));
    SharedPreferences.setMockInitialValues({});
    final db = LibraryStore(NativeDatabase.memory());
    LibraryStore.injected = db;
    await db.load();
    addTearDown(db.close);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.frezzdev.flowly/newpipe'),
      (call) async => {'url': 'https://local.invalid/bytes', 'format': 'm4a'},
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => folder.path,
    );
    final player = PlayerController.instance;
    const track = PlayerTrack(
      title: 'test',
      artist: 'test',
      videoId: 'abcdefghijk',
      color: Colors.white,
      icon: Icons.music_note,
      duration: Duration.zero,
    );
    final first = _Transfer(), second = _Transfer();
    final clients = [first, second];
    await http.runWithClient(() async {
      final result = expectLater(
        player.downloadTrack(track),
        throwsA(isA<DownloadCancelled>()),
      );
      expect(player.downloadProgressOf(track), isNull);
      await first.started.future.timeout(const Duration(seconds: 3));
      final progressed = Completer<void>();
      void check() {
        if (player.downloadProgressOf(track) == .25 && !progressed.isCompleted) {
          progressed.complete();
        }
      }

      player.downloadRevision.addListener(check);
      first.data.add(testContainer.sublist(0, 4));
      await progressed.future.timeout(const Duration(seconds: 3));
      player.downloadRevision.removeListener(check);
      final stop = player.pendingCancellation(track)!;
      stop();
      expect(player.isDownloadInProgress(track), isFalse);
      final retry = player.downloadTrack(track);
      await second.started.future.timeout(const Duration(seconds: 3));
      await result;
      stop();
      expect(player.isDownloadInProgress(track), isTrue);
      second.data.add(testContainer);
      await second.data.close();
      final file = File(await retry);
      expect(await file.readAsBytes(), testContainer);
      expect(player.hasDownload(track), isTrue);
      expect(player.pendingCancellation(track), isNull);
      expect(
        folder.listSync(recursive: true).where((e) => e.path.endsWith('.part')),
        isEmpty,
      );
    }, () => clients.isEmpty ? _Transfer() : clients.removeAt(0));
  });
}
