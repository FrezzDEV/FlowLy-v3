import 'dart:convert';
import 'dart:io';
import 'package:drift/native.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/features/player/prefetch_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'startup removes stale cache only, playback owns the promoted file',
    () async {
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      final dir = await Directory('${root.path}/flowly-prefetch').create();
      final outside = await File('${root.path}/keep').create();
      await File('${dir.path}/old').create();
      await File('${dir.path}/old.part').create();
      final cache = PrefetchCache();
      await cache.clean(root);
      expect(await dir.list().isEmpty, isTrue);
      expect(await outside.exists(), isTrue);
      final song = await File('${dir.path}/song').create();
      await song.setLastModified(
        DateTime.now().subtract(const Duration(days: 1)),
      );
      await cache.put('x', song);
      expect(await cache.has('x'), isTrue);
      expect(cache.take('wrong'), isNull);
      await cache.playing(cache.take('x'));
      await cache.clean(root);
      expect(await song.exists(), isTrue);
      await cache.playing(null);
      expect(await song.exists(), isFalse);
    },
  );
  test(
    'unchanged track rows survive edits and reopen in playback order',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/db');
      final store = LibraryStore(NativeDatabase(file));
      await store.load();
      await store.setString('lists', '[]');
      const header = (group: '', id: 'p', position: 0, payload: '{"id":"p"}');
      const a = (group: 'p', id: 'a', position: 0, payload: '{"title":"Song"}');
      const b = (
        group: 'p',
        id: 'b',
        position: 1,
        payload: '{"title":"Track"}',
      );
      await store.saveTracks('lists', [header, a]);
      Future<int> changes() async =>
          (await store.customSelect('SELECT total_changes() AS n').getSingle())
              .read<int>('n');
      final before = await changes();
      await store.saveTracks('lists', [header, a, b]);
      await store.saveTracks('lists', [header, a, b]);
      expect(await changes() - before, 1);
      await store.close();
      final again = LibraryStore(NativeDatabase(file));
      await again.load();
      expect(
        jsonDecode(again.getString('lists')!).single['tracks'].last['title'],
        'Track',
      );
      await again.saveTracks('lists', [header]);
      expect(jsonDecode(again.getString('lists')!).single['tracks'], isEmpty);
      await again.close();
    },
  );
}
