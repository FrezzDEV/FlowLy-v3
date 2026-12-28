import 'dart:convert';
import 'package:flowly/core/data/api/flowly_api_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
}
