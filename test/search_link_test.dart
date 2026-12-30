import 'dart:convert';

import 'package:flowly/core/data/deezer/deezer_service.dart';
import 'package:flowly/features/links/flow_link.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  test(
    'a transliterated fallback keeps its own query on subsequent pages',
    () async {
      final queries = <String>[];
      await http.runWithClient(
        () async {
          final catalog = DeezerService.instance;
          final first = await catalog.searchPage('Пример');
          expect(first.query, 'primer');
          final next = await catalog.searchPage(
            first.query,
            cursor: first.cursor,
          );
          expect(next.items.single.id, 2);
          expect(queries, ['Пример', 'primer', 'primer']);
        },
        () => MockClient((req) async {
          final query = req.url.queryParameters['q']!;
          queries.add(query);
          final second = req.url.queryParameters.containsKey('cursor');
          final found = query == 'primer';
          return http.Response(
            jsonEncode({
              'data': [
                if (found)
                  {
                    'id': second ? 2 : 1,
                    'title': 'Example',
                    'artist': {'name': 'Demo'},
                  },
              ],
              'has_more': found && !second,
              'next_cursor': found && !second ? '1:0' : null,
            }),
            200,
          );
        }),
      );
    },
  );
  test(
    'mixed search resumes a short page and shares a YouTube Music track',
    () async {
      final calls = <Uri>[];
      await http.runWithClient(
        () async {
          final catalog = DeezerService.instance;
          final first = await catalog.searchPage('Пример', limit: 2);
          expect(first.hasMore, isTrue);
          expect(first.cursor, '0:1');
          final track = PlayerController.instance.trackFromDeezer(
            first.items.single,
          );
          expect(track.videoId, 'fixture0001');
          final uri = FlowLink.track(track)!;
          expect(uri.path, '/track/shared');
          final restored = (await FlowLink.parse(uri)!.unpack()).tracks.single;
          expect(restored.deezerId, track.deezerId);
          expect(restored.videoId, track.videoId);
          expect(restored.title, '冬');

          final next = await catalog.searchPage(
            'Пример',
            limit: 2,
            cursor: first.cursor,
          );
          expect(calls, hasLength(2));
          expect(calls.last.queryParameters['q'], 'Пример');
          expect(calls.last.queryParameters['cursor'], first.cursor);
          expect(calls.last.queryParameters.containsKey('index'), isFalse);
          expect(next.hasMore, isFalse);
          expect(next.items.single.videoId, isNull);
          final direct = PlayerController.instance.trackFromDeezer(
            next.items.single,
          );
          expect(FlowLink.track(direct)!.path, '/track/321');
        },
        () => MockClient((req) async {
          calls.add(req.url);
          final first = calls.length == 1;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'data': [
                  {
                    'id': first ? 8100000000000000000 : 321,
                    'title': first ? '冬' : 'Example',
                    'artist': {'name': 'Demo'},
                    'videoId': first ? 'fixture0001' : 'bad-id',
                    'provider': first ? 'youtube_music' : 'deezer',
                  },
                ],
                'has_more': first,
                'next_cursor': first ? '0:1' : null,
              }),
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
    },
  );
}
