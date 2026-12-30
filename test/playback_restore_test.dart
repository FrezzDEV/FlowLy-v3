import 'dart:convert';
import 'package:drift/native.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'queue is restored paused at the correct point for the current owner',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = LibraryStore(NativeDatabase.memory());
      LibraryStore.injected = store;
      await store.load();
      await store.setString('library.active.uid', 'test');
      await store.setString(
        'playback.queue.owner.test',
        jsonEncode({
          'queue': [
            for (final i in [1, 2])
              {
                'title': 'Item $i',
                'artist': 'Band',
                'duration': 120,
                'deezerId': i,
              },
          ],
          'repeat': 'all',
        }),
      );
      await store.setString(
        'playback.cursor.owner.test',
        jsonEncode({'id': 'd1', 'ms': 30000}),
      );
      final player = PlayerController.instance;
      await player.initialize();
      expect(player.queue.map((t) => t.deezerId), [1, 2]);
      expect(player.currentTrack.deezerId, 1);
      expect(player.position.inSeconds, 30);
      expect(player.isPlaying, isFalse);
      expect(player.repeatMode, PlaybackRepeatMode.all);
      expect(player.progress, .25);
      player.seek(.5);
      expect(player.position.inSeconds, 60);
      await store.setString('flush', 'true');
      expect(
        jsonDecode(store.getString('playback.cursor.owner.test')!)['ms'],
        60000,
      );
      await store.close();
      LibraryStore.injected = null;
    },
  );
}
