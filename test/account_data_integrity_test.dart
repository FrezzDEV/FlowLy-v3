import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:drift/native.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flowly/core/firebase/flowly_firebase.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/profile/listening_stats.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AuthDouble extends Fake implements FirebaseAuth {
  @override
  User? currentUser;
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
}

class ExampleUser extends Fake implements User {
  ExampleUser(this.uid);
  @override
  final String uid;
  @override
  bool get isAnonymous => false;
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => uid;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late final PlayerController p;
  late final LibraryStore db;
  setUpAll(() async {
    p = PlayerController.instance;
    db = LibraryStore(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    LibraryStore.injected = db;
    await db.load();
    final folder = await Directory.systemTemp.createTemp('flowly-observation-');
    addTearDown(() => folder.delete(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => folder.path,
    );
  });
  tearDownAll(() => db.close());
  test('slow cover preserves playlist created during the fetch', () async {
    final loading = Completer<void>(), release = Completer<void>();
    await db.setString(
      'flowly.playlists.v1',
      jsonEncode([
        {
          'id': PlayerController.favoritesPlaylistId,
          'name': 'Favorites',
          'tracks': [
            {
              'title': 'Track',
              'artist': 'Solo',
              'deezerId': 101,
              'imageUrl': 'https://mock.invalid/art',
            },
          ],
        },
      ]),
    );
    await http.runWithClient(
      () async {
        await p.initialize();
        await loading.future.timeout(const Duration(seconds: 3));
        final created = await p.createPlaylist('After startup');
        expect(p.playlistById(created.id), isNotNull);
        expect(db.getString('flowly.playlists.v1'), contains(created.id));
        release.complete();
        for (
          int n = 0;
          n < 100 &&
              p
                      .playlistById(PlayerController.favoritesPlaylistId)!
                      .tracks
                      .single
                      .localArtworkPath ==
                  null;
          n++
        ) {
          await Future.delayed(const Duration(milliseconds: 10));
        }
        expect(
          p
              .playlistById(PlayerController.favoritesPlaylistId)!
              .tracks
              .single
              .localArtworkPath,
          isNotNull,
        );
        expect(p.playlistById(created.id), isNotNull);
        expect(db.getString('flowly.playlists.v1'), contains(created.id));
      },
      () => MockClient((r) async {
        if (r.url.host == 'mock.invalid') {
          if (!loading.isCompleted) loading.complete();
          await release.future;
          return http.Response.bytes([1, 2, 3], 200);
        }
        return http.Response('', 404);
      }),
    );
  });
  test(
    '51st subscription changes discovery sample but retains all follows',
    () async {
      final before = List.generate(50, (i) => 'Artist$i');
      await http.runWithClient(() async {
        await p.setFavoriteArtists(before);
        await p.setFavoriteArtists(['New', ...p.favoriteArtists]);
        final changes = libraryChanges(
          {'artists': before},
          {'artists': p.favoriteArtists, 'favorites': {}, 'recent': {}},
        );
        expect(p.favoriteArtists.length, 51);
        expect(p.discoveryArtists.length, 50);
        expect(changes, {
          'artists': ['New'],
        });
      }, () => MockClient((r) async => http.Response('', 404)));
    },
  );
  test(
    'search and listening data stay with A when switching to guest and B',
    () async {
      final auth = AuthDouble()..currentUser = ExampleUser('A');
      FlowLyFirebase.testAuth = auth;
      final sync = AccountLibrary.instance;
      await http.runWithClient(
        () async {
          await sync.start();
          await Future.delayed(const Duration(milliseconds: 150));
          await p.recordSearchQuery('Query of A');
          await ListeningStats.instance.recordPlay('Solo', 'Track of A');
          auth.currentUser = null;
          await sync.selectUser();
          expect(p.recentSearchQueries, isEmpty);
          expect(ListeningStats.instance.total.trackPlays, isEmpty);
          await p.recordSearchQuery('guest query');
          await ListeningStats.instance.recordPlay('Demo', 'Guest track');
          auth.currentUser = ExampleUser('B');
          await sync.selectUser();
          await Future.delayed(const Duration(milliseconds: 150));
          expect(sync.status.value, 'Библиотека синхронизирована');
          expect(p.recentSearchQueries, isEmpty);
          expect(ListeningStats.instance.total.trackPlays, isEmpty);
          await p.recordSearchQuery('B query');
          auth.currentUser = ExampleUser('A');
          await sync.selectUser();
          await Future.delayed(const Duration(milliseconds: 150));
          expect(p.recentSearchQueries, ['Query of A']);
          expect(ListeningStats.instance.total.trackPlays['Track of A'], 1);
        },
        () => MockClient(
          (r) async =>
              http.Response('{"artists":[],"favorites":{},"recent":{}}', 200),
        ),
      );
    },
  );
}
