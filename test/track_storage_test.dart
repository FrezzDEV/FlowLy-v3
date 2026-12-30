import 'audio_fixture.dart';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/core/storage/track_storage.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.frezzdev.flowly/track-storage');
  const tree = 'content://files/tree/primary%3AMusic';
  const document = '$tree/document/primary%3AMusic%2Fnew.m4a';
  const chosen = {'uri': tree, 'label': 'Music'};
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'cancel keeps the last folder and resetting it preserves past document addresses',
    () async {
      var cancel = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'choose');
        return cancel ? null : chosen;
      });
      expect((await TrackFolder.current()).uri, isNull);
      await (await TrackFolder.choose())!.select();
      cancel = true;
      expect(await TrackFolder.choose(), isNull);
      expect((await TrackFolder.current()).uri, tree);
      await TrackFolder.internal.select();
      expect((await TrackFolder.current()).uri, isNull);
      expect(TrackFolder.isDocument(document), isTrue);
    },
  );

  test(
    'new downloads publish full bytes, keep the document URI and clean up after cancellation or failure',
    () async {
      final root = await Directory.systemTemp.createTemp('flowly-storage-');
      addTearDown(() => root.delete(recursive: true));
      final db = LibraryStore(NativeDatabase.memory());
      LibraryStore.injected = db;
      await db.load();
      addTearDown(db.close);
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => root.path,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.frezzdev.flowly/newpipe'),
        (_) async => {'url': 'https://local.invalid/bytes', 'format': 'm4a'},
      );
      final player = PlayerController.instance;
      const track = PlayerTrack(
        title: 'A/B',
        artist: 'Artist',
        videoId: 'abcdefghijk',
        color: Colors.white,
        icon: Icons.music_note,
        duration: Duration.zero,
      );
      var attempt = 0;
      var removals = 0;
      var readable = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'choose':
            return chosen;
          case 'save':
            expect(call.arguments['uri'], tree);
            expect(call.arguments['name'], 'Artist — A_B.m4a');
            expect(
              await File(call.arguments['source']).readAsBytes(),
              testContainer,
            );
            attempt++;
            if (attempt == 1) throw PlatformException(code: 'FOLDER');
            if (attempt == 2) player.pendingCancellation(track)!();
            return document;
          case 'remove':
            expect(call.arguments['uri'], document);
            removals++;
            return null;
          case 'readable':
            return readable;
          case 'size':
            expect(call.arguments['uri'], document);
            return testContainer.length;
        }
        fail('Unexpected storage request');
      });
      await (await TrackFolder.choose())!.select();
      await http.runWithClient(
        () async {
          await expectLater(
            player.downloadTrack(track),
            throwsA(isA<TrackFolderException>()),
          );
          expect(player.hasDownload(track), isFalse);
          await expectLater(
            player.downloadTrack(track),
            throwsA(isA<DownloadCancelled>()),
          );
          expect(removals, 1);
          expect(player.hasDownload(track), isFalse);
          expect(await player.downloadTrack(track), document);
          expect(player.savedTracks.single.localAudioPath, document);
          await TrackFolder.internal.select();
          expect(await player.downloadedBytes(), testContainer.length);
          readable = false;
          await player.refreshDownloadAvailability();
          expect(player.hasDownload(track), isFalse);
          expect(player.allDownloaded([track]), isFalse);
          readable = true;
          await player.refreshDownloadAvailability();
          expect(player.hasDownload(track), isTrue);
          expect(player.allDownloaded([track]), isTrue);
          await player.removeDownload(track);
          expect(removals, 2);
          expect(player.hasDownload(track), isFalse);
          expect(
            root
                .listSync(recursive: true)
                .where((e) => e.path.endsWith('.part')),
            isEmpty,
          );
        },
        () => MockClient(
          (r) async => r.url.host == 'local.invalid'
              ? http.Response.bytes(testContainer, 200)
              : http.Response('', 404),
        ),
      );
    },
  );
}
