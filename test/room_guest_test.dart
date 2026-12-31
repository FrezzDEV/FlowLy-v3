import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flowly/core/firebase/flowly_firebase.dart';
import 'package:flowly/features/rooms/room_service.dart';
import 'package:flowly/core/data/api/flowly_api_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends Fake implements FirebaseAuth {
  @override
  User? currentUser;
}

class _User extends Fake implements User {
  _User(this.displayName);
  @override
  final String? displayName;
  @override
  String get uid => 'test';
  @override
  List<UserInfo> get providerData => [];
  @override
  String get photoURL => 'https://lh3.googleusercontent.com/a/test';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('rooms use their own guest and refresh on an expired session', () async {
    SharedPreferences.setMockInitialValues({
      'flowly.api.device_id.v1': 'primary',
    });
    FlutterSecureStorage.setMockInitialValues({
      'flowly.api.device_secret.v1': 'primary',
    });
    var logins = 0;
    var joins = 0;
    String? device;
    await http.runWithClient(
      () async {
        final api = FlowLyApiService.instance;
        final state = await api.roomRequest('POST', '/ABC234/join', {
          'name': 'Гость',
        });
        expect(state['code'], 'ABC234');
        expect(api.isAuthenticated, isFalse);
      },
      () => MockClient((request) async {
        expect(request.url.origin, 'https://flowly-api-ibmc.onrender.com');
        if (request.url.path == '/api/v1/auth/anonymous') {
          expect(request.headers['Authorization'], isNull);
          final body = jsonDecode(request.body);
          device ??= body['device_id'];
          expect(body['device_id'], device);
          expect(device, hasLength(36));
          expect(body['device_secret'], hasLength(64));
          return http.Response('{"access_token":"guest-${++logins}"}', 200);
        }
        expect(request.url.path, '/api/v1/rooms/ABC234/join');
        expect(request.headers['Authorization'], 'Bearer guest-${++joins}');
        expect(jsonDecode(request.body), {'name': 'Гость'});
        return joins == 1
            ? http.Response('', 401)
            : http.Response('{"code":"ABC234"}', 200);
      }),
    );
    expect(logins, 2);
    expect(joins, 2);
  });

  test(
    'room creation and invites use the active profile, never a previous name or email',
    () async {
      SharedPreferences.setMockInitialValues({
        'flowly.room.name.v1': 'Previous user',
      });
      FlutterSecureStorage.setMockInitialValues({});
      final auth = _Auth();
      FlowLyFirebase.testAuth = auth;
      addTearDown(() => FlowLyFirebase.testAuth = null);
      final requests = <String>[];
      final rooms = RoomService.instance;
      await http.runWithClient(
        () async {
          auth.currentUser = _User('  Лера  ');
          await rooms.create();
          await rooms.leave();
          auth.currentUser = _User('Марк');
          await rooms.join(' abc234 ');
          await rooms.togglePlayback();
          await rooms.sync();
          expect(rooms.pausedHere, isTrue);
          await rooms.leave();
          expect(rooms.pausedHere, isFalse);
          auth.currentUser = _User('test@example.com');
          await rooms.create();
          await rooms.leave();
          auth.currentUser = null;
          await rooms.join('ABC234');
          await rooms.leave();
          auth.currentUser = _User('🎵' * 41);
          await rooms.join('ABC234');
          await rooms.leave();
        },
        () => MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/auth/anonymous')) {
            return http.Response('{"access_token":"guest"}', 200);
          }
          if (request.method == 'POST' && !path.endsWith('/leave')) {
            final data = jsonDecode(utf8.decode(request.bodyBytes));
            if (data['name'] == 'Лера') {
              expect(
                data['avatar'],
                'https://lh3.googleusercontent.com/a/test',
              );
            }
            requests.add('$path ${data['name']}');
          }
          return http.Response('{"code":"ABC234","is_host":false}', 200);
        }),
      );
      expect(requests, [
        '/api/v1/rooms Лера',
        '/api/v1/rooms/ABC234/join Марк',
        '/api/v1/rooms Слушатель',
        '/api/v1/rooms/ABC234/join Гость',
        '/api/v1/rooms/ABC234/join ${'🎵' * 40}',
      ]);
    },
  );
}
