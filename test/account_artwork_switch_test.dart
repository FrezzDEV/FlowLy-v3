import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:drift/native.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flowly/core/firebase/flowly_firebase.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/features/player/player_controller.dart';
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
  test(
    'late artwork from A never replaces B’s favorites or triggers a sync',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final p = PlayerController.instance;
      final db = LibraryStore(NativeDatabase.memory());
      LibraryStore.injected = db;
      await db.load();
      addTearDown(db.close);
      final folder = await Directory.systemTemp.createTemp('flowly-switch-');
      addTearDown(() => folder.delete(recursive: true));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => folder.path,
          );
      final auth = AuthDouble()..currentUser = ExampleUser("A");
      FlowLyFirebase.testAuth = auth;
      final sync = AccountLibrary.instance;
      final item = {
        'title': 'A-song',
        'artist': 'Solo',
        'deezerId': 101,
        'imageUrl': 'https://mock.invalid/art',
      };
      await db.setString('library.active.uid', 'A');
      await db.setString(
        'flowly.playlists.v1',
        jsonEncode([
          {
            'id': PlayerController.favoritesPlaylistId,
            'name': 'Favorites',
            'tracks': [item],
          },
        ]),
      );
      final loading = Completer<void>(),
          release = Completer<void>(),
          sent = <Map>[];
      final bSong = {'title': 'B-song', 'artist': 'Two', 'deezerId': 202};
      await http.runWithClient(
        () async {
          await p.initialize();
          await loading.future.timeout(const Duration(seconds: 3));
          await sync.start();
          await Future.delayed(const Duration(milliseconds: 250));
          auth.currentUser = null;
          await sync.selectUser();
          auth.currentUser = ExampleUser('B');
          await sync.selectUser();
          await Future.delayed(const Duration(milliseconds: 200));
          expect(
            p
                .playlistById(PlayerController.favoritesPlaylistId)!
                .tracks
                .single
                .title,
            'B-song',
          );
          release.complete();
          await Future.delayed(const Duration(milliseconds: 650));
          expect(sent, isEmpty);
          expect(
            p
                .playlistById(PlayerController.favoritesPlaylistId)!
                .tracks
                .single
                .deezerId,
            202,
          );
          expect(
            db.getString('flowly.playlists.v1'),
            isNot(contains('A-song')),
          );
        },
        () => MockClient((req) async {
          if (req.url.host == 'mock.invalid') {
            if (!loading.isCompleted) loading.complete();
            await release.future;
            return http.Response.bytes([1, 2, 3], 200);
          }
          if (req.url.path.endsWith('/library/sync')) {
            final b = req.headers['Authorization'] == 'Bearer B';
            final data = jsonDecode(utf8.decode(req.bodyBytes)) as Map;
            if (b && data.isNotEmpty) sent.add(data);
            return http.Response(
              jsonEncode({
                'artists': [],
                'favorites': b ? {'d202': bSong} : {'d101': item},
                'recent': {},
              }),
              200,
            );
          }
          return http.Response('', 404);
        }),
      );
    },
  );
}
