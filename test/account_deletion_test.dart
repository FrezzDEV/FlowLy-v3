import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flowly/core/data/api/flowly_api_service.dart';
import 'package:flowly/core/firebase/flowly_firebase.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends Fake implements FirebaseAuth {
  @override
  User? currentUser;
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
}

class _User extends Fake implements User {
  _User(this.onDelete);
  final void Function() onDelete;
  @override
  String get uid => 'test-user';
  @override
  bool get isAnonymous => false;
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async =>
      'local-user-token';
  @override
  Future<void> delete() async => onDelete();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'account cleanup retries in order and waits for every server before Firebase',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final auth = _Auth();
      FlowLyFirebase.testAuth = auth;
      final db = LibraryStore(NativeDatabase.memory());
      LibraryStore.injected = db;
      await db.load();
      addTearDown(db.close);
      addTearDown(() => FlowLyFirebase.testAuth = null);
      final log = <String>[];
      final withV2 = FlowLyApiService.instance.isConfigured;
      final user = _User(() {
        log.add('firebase');
        auth.currentUser = null;
      });
      auth.currentUser = user;
      final library = AccountLibrary.instance;
      final ready = Completer<void>();
      void onSync() {
        if (library.status.value == 'Библиотека синхронизирована' &&
            !ready.isCompleted) {
          ready.complete();
        }
      }

      library.status.addListener(onSync);
      addTearDown(() => library.status.removeListener(onSync));
      var fail = withV2 ? 'v2' : 'v1';
      Future<void> erase() =>
          library.clearAccountData(user.uid, deleteAccount: true);
      await http.runWithClient(
        () async {
          await library.start();
          await ready.future.timeout(const Duration(seconds: 4));
          if (withV2) {
            await expectLater(erase(), throwsFormatException);
            expect(log, ['v2']);
            fail = 'v1';
            log.clear();
          }
          await expectLater(erase(), throwsFormatException);
          expect(log, [if (withV2) 'v2', 'v1']);
          expect(auth.currentUser, same(user));
          log.clear();
          fail = '';
          await erase();
          expect(log, [if (withV2) 'v2', 'v1', 'firebase']);
          expect(auth.currentUser, isNull);
          expect(db.getString('library.cache.test-user'), '{}');
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/library/sync')) {
            return http.Response(
              '{"artists":[],"favorites":{},"recent":{}}',
              200,
            );
          }
          expect(request.method, 'DELETE');
          if (request.url.path == '/api/v2/auth/firebase') {
            expect(jsonDecode(request.body), {'id_token': 'local-user-token'});
            log.add('v2');
          } else {
            expect(
              request.url.path,
              withV2
                  ? '/api/v2/me/library/account-data'
                  : '/api/v1/me/library/account-data',
            );
            expect(request.headers['Authorization'], 'Bearer local-user-token');
            log.add('v1');
          }
          return http.Response('', fail == log.last ? 503 : 204);
        }),
      );
    },
  );
}
