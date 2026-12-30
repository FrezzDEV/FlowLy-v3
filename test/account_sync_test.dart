import 'dart:async';
import 'dart:convert';
import 'package:drift/native.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flowly/core/firebase/flowly_firebase.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/features/auth/auth_screen.dart';
import 'package:flowly/features/auth/black_hole.dart';
import 'package:flowly/features/player/favorite_artists.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Auth extends Fake implements FirebaseAuth {
  @override
  User? currentUser;
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
}

class _User extends Fake implements User {
  _User(this.uid);
  @override
  final String uid;
  @override
  bool get isAnonymous => false;
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => uid;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  tearDown(() {
    FlowLyFirebase.testAuth = null;
  });
  testWidgets(
    'email login and registration fit a small phone and switch back',
    (tester) async {
      FlowLyFirebase.testAuth = _Auth();
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(home: AuthScreen(onAuthenticated: () {})),
      );
      await tester.tap(find.text('Войти'));
      await tester.pump();
      expect(find.byType(BlackHole), findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(2));
      await tester.tap(find.byTooltip('Показать пароль'));
      await tester.pump();
      expect(find.byTooltip('Скрыть пароль'), findsOneWidget);
      await tester.tap(find.byTooltip('Назад'));
      await tester.pump();
      await tester.tap(find.text('Создать аккаунт'));
      await tester.pump();
      expect(find.byType(TextFormField), findsNWidgets(3));
      expect(find.text('Зарегистрироваться'), findsOneWidget);
      await tester.ensureVisible(find.text('Зарегистрироваться'));
      await tester.tap(find.text('Зарегистрироваться'));
      await tester.pump();
      expect(find.text('Введите корректную почту'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  test('only explicit changes from this phone are submitted', () {
    const saved = {
      'favorites': {'d1': {}},
      'artists': ['A'],
      'recent': {},
    };
    expect(libraryChanges(saved, saved), isEmpty);
    expect(
      libraryChanges(saved, {
        'favorites': {},
        'artists': ['B'],
        'recent': {},
      }),
      {
        'removed': ['d1'],
        'artists': ['B'],
        'unfollowed': ['A'],
      },
    );
  });
  test('only new and replayed tracks move ahead of a saved history', () {
    Map<String, dynamic> snapshot(String order) => {
      'artists': <String>[],
      'favorites': <String, dynamic>{},
      'recent': {for (final key in order.split('')) key: {}},
    };
    final previous = snapshot('ABCD');
    expect(libraryChanges(previous, snapshot('ABC')), isEmpty);
    expect(libraryChanges(previous, snapshot('CABD'))['recent'], {'C': {}});
    expect((libraryChanges(previous, snapshot('XCAD'))['recent'] as Map).keys, [
      'X',
      'C',
    ]);
  });
  test(
    'a stale device retries a clear conflict without restoring old tracks',
    () async {
      final auth = _Auth()..currentUser = _User('device');
      FlowLyFirebase.testAuth = auth;
      final db = LibraryStore(NativeDatabase.memory());
      LibraryStore.injected = db;
      await db.load();
      addTearDown(db.close);
      Map<String, dynamic> snapshot(List<int> ids) => {
        'artists': [],
        'favorites': {},
        'recent': {
          for (final id in ids)
            'd$id': {'title': 'Song $id', 'artist': 'Test', 'deezerId': id},
        },
      };
      await db.setString(
        'library.cache.device',
        jsonEncode(snapshot([3, 1, 2])),
      );
      await db.setString('library.synced.device', jsonEncode(snapshot([1, 2])));
      final sync = AccountLibrary.instance;
      final complete = Completer<void>();
      void onSync() {
        if (sync.status.value == 'Библиотека синхронизирована' &&
            !complete.isCompleted) {
          complete.complete();
        }
      }

      sync.status.addListener(onSync);
      addTearDown(() => sync.status.removeListener(onSync));
      const header = 'x-flowly-recent-epoch';
      final epochs = <String?>[];
      final uploads = <List>[];
      await http.runWithClient(
        () async {
          await sync.start();
          await complete.future.timeout(const Duration(seconds: 5));
          expect(epochs, ['0', '1']);
          expect(uploads, [
            ['d3'],
            ['d3'],
          ]);
          expect(PlayerController.instance.recentlyPlayed.single.deezerId, 3);
          expect(
            jsonDecode(db.getString('library.synced.device')!)['recent_epoch'],
            1,
          );
          auth.currentUser = null;
          await sync.selectUser();
        },
        () => MockClient((request) async {
          if (!request.url.path.endsWith('/library/sync')) {
            return http.Response('', 404);
          }
          epochs.add(request.headers[header]);
          uploads.add(
            (jsonDecode(request.body)['recent'] as Map).keys.toList(),
          );
          if (epochs.length == 1) {
            return http.Response('', 409, headers: {header: '1'});
          }
          return http.Response(
            jsonEncode(snapshot([3])),
            200,
            headers: {header: '1'},
          );
        }),
      );
    },
  );
  test(
    'existing local library merges with cloud and stays isolated on logout',
    () async {
      final auth = _Auth()..currentUser = _User('alice');
      FlowLyFirebase.testAuth = auth;
      final db = LibraryStore(NativeDatabase.memory());
      LibraryStore.injected = db;
      await db.load();
      addTearDown(db.close);
      final player = PlayerController.instance;
      final loaded = <String>[];
      player.debugArtistLoader = (name) async {
        loaded.add(name);
        return ArtistCatalog(
          name: name,
          tracks: [],
          related: [],
          fetchedAt: DateTime.now(),
        );
      };
      addTearDown(() => player.debugArtistLoader = null);
      const track = PlayerTrack(
        title: 'Song',
        artist: 'Alice',
        deezerId: 123,
        icon: Icons.music_note,
        color: Colors.white,
        duration: Duration(seconds: 10),
        localAudioPath: '/private/file',
      );
      await http.runWithClient(() async {
        await player.addTrackToPlaylist(
          PlayerController.favoritesPlaylistId,
          track,
        );
        await player.setFavoriteArtists(['Alice']);
      }, () => MockClient((_) async => http.Response('', 404)));
      final sync = AccountLibrary.instance;
      final done = Completer<void>();
      sync.status.addListener(() {
        if (!done.isCompleted &&
            sync.status.value == 'Библиотека синхронизирована') {
          done.complete();
        }
      });
      Map? sent;
      final saved = Completer<void>();
      void checkSaved() {
        if (!saved.isCompleted &&
            sent?['artists']?.contains('Carol') == true &&
            sync.status.value == 'Библиотека синхронизирована') {
          saved.complete();
        }
      }

      sync.status.addListener(checkSaved);
      addTearDown(() => sync.status.removeListener(checkSaved));
      await http.runWithClient(
        () async {
          await sync.start();
          await done.future.timeout(const Duration(seconds: 5));
          expect(sent!['artists'], ['Alice']);
          expect(jsonEncode(sent), isNot(contains('/private')));
          expect(player.favoriteArtists, ['Alice', 'Bob']);
          expect(loaded, contains('Bob'));
          expect(
            player
                .playlistById(PlayerController.favoritesPlaylistId)!
                .tracks
                .length,
            2,
          );
          await expectLater(
            sync.clearAccountData('bob', deleteAccount: true),
            throwsFormatException,
          );
          expect(player.recentlyPlayed, isNotEmpty);
          await player.setFavoriteArtists([...player.favoriteArtists, 'Carol']);
          await sync.clearAccountData('alice', deleteAccount: false);
          await saved.future.timeout(const Duration(seconds: 4));
          expect(sent, {
            'artists': ['Carol'],
          });
          expect(player.recentlyPlayed, isEmpty);
          expect(player.favoriteArtists, ['Alice', 'Bob', 'Carol']);
          auth.currentUser = null;
          await sync.selectUser();
          expect(player.favoriteArtists, isEmpty);
          expect(
            player.playlistById(PlayerController.favoritesPlaylistId)!.tracks,
            isEmpty,
          );
        },
        () => MockClient((request) async {
          expect(request.method, 'POST');
          sent = jsonDecode(request.body);
          if (sent!['clear_recent'] == true) {
            return http.Response(
              '{"recent":{}}',
              200,
              headers: {'x-flowly-recent-epoch': '1'},
            );
          }
          if (sent!['artists']?.contains('Carol') == true) {
            expect(request.headers['x-flowly-recent-epoch'], '1');
            return http.Response(
              jsonEncode({
                'artists': ['Alice', 'Bob', 'Carol'],
                'favorites': {
                  'd123': {'title': 'Song', 'artist': 'Alice', 'deezerId': 123},
                  'd456': {'title': 'Second', 'artist': 'Bob', 'deezerId': 456},
                },
                'recent': {},
              }),
              200,
              headers: {'x-flowly-recent-epoch': '1'},
            );
          }
          return http.Response(
            jsonEncode({
              'artists': ['Alice', 'Bob'],
              'favorites': {
                'd123': sent!['favorites']['d123'],
                'd456': {'title': 'Second', 'artist': 'Bob', 'deezerId': 456},
              },
              'recent': {'d123': sent!['favorites']['d123']},
            }),
            200,
          );
        }),
      );
    },
  );
}
