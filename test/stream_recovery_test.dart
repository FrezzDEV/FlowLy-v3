import 'dart:async';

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
  const native = MethodChannel('com.frezzdev.flowly/newpipe');
  const audio = 'com.ryanheise.just_audio';
  const song = PlayerTrack(
    title: 'Song',
    artist: 'Band',
    videoId: 'abcdefghijk',
    duration: Duration(seconds: 191),
    icon: Icons.music_note,
    color: Colors.white,
  );
  late PlayerController player;
  late String events;
  final lookups = <String>[];
  final positions = <int>[];
  var plays = 0;
  var failures = 0;
  Completer<void>? barrier;
  Future<void> emit(int state, int us, {bool failed = false}) =>
      messenger.handlePlatformMessage(
        events,
        const StandardMethodCodec().encodeSuccessEnvelope({
          'processingState': state,
          'updateTime': DateTime.now().millisecondsSinceEpoch,
          'updatePosition': us,
          'bufferedPosition': us,
          'duration': 191000000,
          'currentIndex': 0,
          if (failed) 'errorCode': 0,
          if (failed) 'errorMessage': 'Source error',
        }),
        (_) {},
      );
  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 300; i++) {
      if (done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail(
      'timeout, lookups=$lookups plays=$plays positions=$positions error=${player.playbackError}',
    );
  }

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(native, (call) async {
      if (call.method == 'searchCatalog') {
        return [
          {
            'provider_id': 'band/song',
            'title': 'Song',
            'artist': 'Band',
            'duration_sec': 191,
          },
        ];
      }
      if (call.method != 'resolveCatalog' &&
          call.method != 'resolveAudioStream') {
        return null;
      }
      lookups.add(call.arguments['id'] ?? call.arguments['videoId']);
      if (barrier != null) await barrier!.future;
      if (failures > 0) {
        failures--;
        throw PlatformException(code: 'NEWPIPE_TIMEOUT');
      }
      return {
        'url': 'https://fixture.invalid/${lookups.length}',
        'duration_sec': 191,
        'format': 'm4a',
        'hls': true,
      };
    });
    messenger.setMockMethodCallHandler(const MethodChannel('$audio.methods'), (
      call,
    ) async {
      if (call.method == 'init') {
        final id = call.arguments['id'];
        events = '$audio.events.$id';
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
              positions.add(call.arguments['initialPosition'] ?? 0);
              await emit(3, positions.last);
              return {'duration': 191000000};
            }
            if (call.method == 'play') plays++;
            return {};
          },
        );
      }
      return {};
    });
    player = PlayerController.instance;
    player.retryDelay = Duration.zero;
    player.bufferingTimeout = const Duration(milliseconds: 70);
    player.debugRadioSources = (_) => const RadioSources();
  });
  Future<void> exercise(Future<void> Function() run, {Catalog? source}) =>
      http.runWithClient(() async {
        lookups.clear();
        positions.clear();
        plays = 0;
        failures = 0;
        barrier = null;
        await player.playFromCatalog(song, source);
        await until(() => plays == 1);
        try {
          await run();
        } finally {
          await player.pausePlayback();
        }
      }, () => MockClient((r) async => http.Response('', 404)));
  for (final source in [null, Catalog.soundcloud]) {
    test(
      'recovers $source at the same position after a failed refresh',
      () => exercise(() async {
        failures = 1;
        await emit(0, 47000000, failed: true);
        await until(() => plays == 2);
        expect(
          lookups,
          List.filled(3, source == null ? 'abcdefghijk' : 'band/song'),
        );
        expect(positions, [0, 47000000]);
        expect(player.playingCatalog, source);
        expect(player.playbackError, isNull);
      }, source: source),
    );
  }
  test(
    'long buffering refreshes the source without a player error',
    () => exercise(() async {
      await emit(2, 83000000);
      await until(() => plays == 2);
      expect(positions, [0, 83000000]);
    }),
  );
  test(
    'pause invalidates a pending refresh and retains the cursor',
    () => exercise(() async {
      barrier = Completer<void>();
      await emit(0, 17000000, failed: true);
      await until(() => lookups.length == 2);
      await player.pausePlayback();
      barrier!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(player.isPlaying, isFalse);
      expect(player.isRecoveringStream, isFalse);
      expect(player.position, const Duration(seconds: 17));
      expect(plays, 1);
    }),
  );
  test(
    'changing tracks invalidates a late refresh',
    () => exercise(() async {
      final old = barrier = Completer<void>();
      await emit(0, 49000000, failed: true);
      await until(() => lookups.length == 2);
      barrier = null;
      await player.playFromCatalog(song.copyWith(videoId: 'xyz12345678'), null);
      await until(() => plays == 2);
      old.complete();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(player.currentTrack.videoId, 'xyz12345678');
      expect(positions, [0, 0]);
      expect(plays, 2);
    }),
  );
  test(
    'persistent errors are bounded and preserve progress for manual retry',
    () => exercise(() async {
      failures = 10;
      await emit(0, 33000000, failed: true);
      await until(() => player.playbackError != null);
      expect(lookups, hasLength(6));
      expect(plays, 1);
      expect(player.position, const Duration(seconds: 33));
      expect(player.isRecoveringStream, isFalse);
    }),
  );
}
