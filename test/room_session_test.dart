import 'dart:async';
import 'dart:convert';
import 'package:flowly/core/data/api/flowly_api_service.dart';
import 'package:flowly/features/rooms/room_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  test('estimated progress stops at the duration of the track', () {
    final state = RoomState.fromJson({
      'playing': true,
      'track': {'duration': 45},
      'position_ms': 44000,
      'age_ms': 5000,
    });
    expect(state.expectedPosition, const Duration(seconds: 45));
  });
  test('a full room explains why the listener cannot join', () async {
    await http.runWithClient(
      () async {
        await expectLater(
          RoomService.instance.join('ABC234'),
          throwsA(
            isA<FlowLyApiException>().having(
              (e) => e.message,
              'user message',
              contains('нет свободных мест'),
            ),
          ),
        );
        expect(RoomService.instance.isInRoom, isFalse);
      },
      () => MockClient((r) async {
        if (r.url.path.endsWith('anonymous')) {
          return http.Response('{"access_token":"fake"}', 200);
        }
        return http.Response('', 409);
      }),
    );
  });
  test('polling respects Retry-After and allows an explicit leave', () async {
    final rooms = RoomService.instance;
    final failed = Completer<void>();
    var polls = 0;
    void onRoomChanged() {
      if (rooms.message != null && !failed.isCompleted) failed.complete();
    }

    rooms.addListener(onRoomChanged);
    addTearDown(() => rooms.removeListener(onRoomChanged));
    await http.runWithClient(
      () async {
        await rooms.join('ABC234');
        await failed.future.timeout(const Duration(seconds: 3));
        await rooms.sync();
        expect(polls, 1);
        expect(rooms.state?.code, 'ABC234');
        await rooms.leave();
      },
      () => MockClient((r) async {
        if (r.url.path.endsWith('anonymous')) {
          return http.Response('{"access_token":"fake"}', 200);
        }
        if (r.method == 'GET') {
          polls++;
          return http.Response('', 429, headers: {'retry-after': '30'});
        }
        return http.Response('{"code":"ABC234"}', 200);
      }),
    );
  });
  test('old 404 cannot close a newly joined room', () async {
    final rooms = RoomService.instance;
    final wait = Completer<void>(), requested = Completer<void>();
    await http.runWithClient(
      () async {
        await rooms.join('ABC123');
        await requested.future.timeout(const Duration(seconds: 4));
        await rooms.leave();
        await rooms.join('DEF456');
        expect(rooms.state?.code, 'DEF456');
        wait.complete();
        await Future.delayed(const Duration(milliseconds: 100));
        expect(rooms.state?.code, 'DEF456');
        expect(rooms.message, isNull);
        await rooms.leave();
      },
      () => MockClient((r) async {
        final path = r.url.path;
        if (path.endsWith('anonymous')) {
          return http.Response('{"access_token":"fake"}', 200);
        }
        if (r.method == 'GET' && path.endsWith('ABC123')) {
          requested.complete();
          await wait.future;
          return http.Response('', 404);
        }
        return http.Response(
          jsonEncode({
            'code': path.contains('ABC123') ? 'ABC123' : 'DEF456',
            'is_host': false,
          }),
          200,
        );
      }),
    );
  });
}
