import 'dart:async';
import 'dart:convert';
import 'package:drift/native.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flowly/core/firebase/flowly_firebase.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/features/auth/auth_screen.dart';
import 'package:flowly/features/auth/black_hole.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';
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
      const track = PlayerTrack(
        title: 'Song',
        artist: 'Alice',
        deezerId: 123,
        icon: Icons.music_note,
        color: Colors.white,
        duration: Duration(seconds: 10),
        localAudioPath: '/private/file',
      );
      await player.addTrackToPlaylist(
        PlayerController.favoritesPlaylistId,
        track,
      );
      await player.setFavoriteArtists(['Alice']);
      final sync = AccountLibrary.instance;
      final done = Completer<void>();
      sync.status.addListener(() {
        if (!done.isCompleted &&
            sync.status.value == 'Библиотека синхронизирована')
          done.complete();
      });
      Map? sent;
      await http.runWithClient(
        () async {
          await sync.start();
          await done.future.timeout(const Duration(seconds: 5));
          expect(sent!['artists'], ['Alice']);
          expect(jsonEncode(sent), isNot(contains('/private')));
          expect(player.favoriteArtists, ['Alice', 'Bob']);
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
          await sync.clearAccountData('alice', deleteAccount: false);
          expect(player.recentlyPlayed, isEmpty);
          expect(player.favoriteArtists, ['Alice', 'Bob']);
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
            return http.Response('{"recent":{}}', 200);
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
