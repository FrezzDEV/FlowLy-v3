import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:yandex_music/yandex_music.dart' show YandexMusic;

import '../../../features/player/radio_queue.dart';
import '../../settings/playback_settings.dart';
import '../api/flowly_api_service.dart';
import 'common/stream_provider.dart';

enum Catalog {
  soundcloud('SoundCloud'),
  bandcamp('Bandcamp'),
  vk('VK Музыка'),
  yandex('Яндекс Музыка');

  const Catalog(this.label);
  final String label;
  bool get needsToken => this == vk || this == yandex;

  static Catalog? fromCandidate(String candidate) {
    for (final source in values) {
      if (candidate.startsWith('${source.name}:')) return source;
    }
    return null;
  }
}

class CatalogUnavailable implements Exception {
  const CatalogUnavailable(this.message, {this.statusCode});
  final int? statusCode;
  final String message;
  @override
  String toString() => message;
}

const noFullTrack = CatalogUnavailable('Полная версия трека недоступна');

/// Check both the provider metadata and the duration measured by the decoder.
/// A genuine 30-second recording is playable when the catalog confirms it.
bool fullDuration(int seconds, int expected) =>
    seconds > 0 &&
    (seconds != 30 || expected == 30) &&
    (expected <= 0 ? seconds > 30 : (seconds - expected).abs() <= 5);

typedef CatalogAudio = ({Uri uri, bool hls, int seconds});

class CatalogStreams {
  const CatalogStreams({required this.owner});
  final String owner;
  static const _storage = FlutterSecureStorage();
  static const _channel = MethodChannel('com.frezzdev.flowly/newpipe');
  static const _timeout = Duration(seconds: 12);

  Future<String?> token(Catalog source) =>
      _storage.read(key: 'flowly.catalog.${source.name}.owner.$owner');

  Future<void> saveToken(Catalog source, String? value) => _storage.write(
    key: 'flowly.catalog.${source.name}.owner.$owner',
    value: value?.trim(),
  );

  Future<String> _requireToken(Catalog source) async {
    final value = await token(source);
    if (value == null || value.isEmpty) {
      throw CatalogUnavailable('Подключите ${source.label} в настройках воспроизведения');
    }
    return value;
  }

  Future<List<String>> find(Catalog source, TrackQuery track) async {
    final query = '${primaryArtist(track.artist)} ${track.title}'.trim();
    final List<Map> rows;
    if (source == Catalog.vk) {
      final result = await _vk('search', {'q': query, 'count': '20'});
      rows = [
        for (final item in (result['items'] as List).whereType<Map>())
          if (_vkPlayable(item))
            {
              'provider_id': '${item['owner_id']}_${item['id']}',
              'artist': item['artist'],
              'title': item['title'],
              'duration_sec': item['duration'],
            },
      ];
    } else if (source == Catalog.yandex) {
      final request = http.Request(
        'GET',
        Uri.https('api.music.yandex.net', '/search', {
          'type': 'track',
          'text': query,
          'page': '0',
        }),
      );
      request.headers['Authorization'] = 'OAuth ${await _requireToken(source)}';
      final response = await _json(request);
      final results = response['result']?['tracks']?['results'] as List? ?? [];
      rows = [
        for (final item in results.whereType<Map>())
          if (item['available'] != false &&
              item['artists'] is List &&
              item['durationMs'] is num)
            {
              'provider_id': '${item['id']}',
              'artist': (item['artists'] as List)
                  .whereType<Map>()
                  .map((a) => a['name'])
                  .join(', '),
              'title': [
                item['title'],
                if (item['version'] != null) item['version'],
              ].join(' '),
              'duration_sec': (item['durationMs'] as num) ~/ 1000,
            },
      ];
    } else {
      final items = await _channel
          .invokeListMethod<dynamic>('searchCatalog', {
            'provider': source.name,
            'query': query,
          })
          .timeout(_timeout);
      rows = items?.whereType<Map>().toList() ?? [];
    }

    final candidates = <Map<String, Object>>[];
    for (final row in rows.take(20)) {
      final id = row['provider_id'];
      final title = row['title'];
      final artist = row['artist'];
      final seconds = row['duration_sec'];
      if (id is! String ||
          id.isEmpty ||
          title is! String ||
          artist is! String ||
          seconds is! int ||
          id.contains(':') ||
          id.contains('?')) {
        continue;
      }
      if (!(source == Catalog.bandcamp && seconds == 0) &&
          !fullDuration(seconds, track.duration.inSeconds)) {
        continue;
      }
      // Allowlist fields: never send the provider response, tokens or playable URLs.
      candidates.add({
        'provider_id': id,
        'title': title,
        'artist': artist,
        'duration_sec': seconds,
      });
    }
    if (candidates.isEmpty) return [];
    final ids = await _match(source, track, candidates);
    return ids.map((id) => '${source.name}:$id').toList();
  }

  Future<List<String>> _match(
    Catalog source,
    TrackQuery track,
    List<Map<String, Object>> rows,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse('${FlowLyApiService.communityBase}/stream/match'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'provider': source.name,
              'title': track.title,
              'artist': track.artist,
              'duration_sec': track.duration.inSeconds,
              'candidates': rows,
            }),
          )
          .timeout(const Duration(seconds: 3));
      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final known = rows.map((row) => row['provider_id']).toSet();
        if (data['provider'] == source.name && data['ids'] is List) {
          return (data['ids'] as List)
              .whereType<String>()
              .where(known.contains)
              .take(3)
              .toList();
        }
      }
    } on Object {
      // Older deployments and sleeping servers still allow on-device matching.
    }
    return [
      for (final row in rows)
        if (isSameRecording(
          title: row['title'] as String,
          artist: row['artist'] as String,
          duration: Duration(seconds: row['duration_sec'] as int),
          wantedTitle: track.title,
          wantedArtist: track.artist,
          wantedDuration: track.duration,
        ))
          row['provider_id'] as String,
    ].take(3).toList();
  }

  Future<Map> _json(http.Request request) async {
    request.followRedirects = false;
    final client = http.Client();
    try {
      final response = await client.send(request).timeout(_timeout);
      if (response.statusCode != 200) {
        throw CatalogUnavailable(
          noFullTrack.message,
          statusCode: response.statusCode,
        );
      }
      return jsonDecode(await response.stream.bytesToString().timeout(_timeout))
          as Map;
    } finally {
      client.close();
    }
  }

  Future<dynamic> _vk(String method, Map<String, String> params) async {
    final request = http.Request(
      'POST',
      Uri.https('api.vk.com', '/method/audio.$method'),
    );
    request.bodyFields = {
      ...params,
      'v': '5.199',
      'access_token': await _requireToken(Catalog.vk),
    };
    final data = await _json(request);
    if (data['error'] != null) {
      throw const CatalogUnavailable('Проверьте токен и доступ к VK Audio API');
    }
    return data['response'];
  }

  bool _vkPlayable(Map row) =>
      row['is_restricted'] != true &&
      row['is_restricted'] != 1 &&
      row['is_preview'] != true &&
      row['is_preview'] != 1 &&
      row['duration'] is int &&
      (row['stream_duration'] == null ||
          row['stream_duration'] == row['duration']);

  Future<String> _yandexLink(String id, int cap) async {
    if (!RegExp(r'^[0-9]+$').hasMatch(id)) throw noFullTrack;
    final music = YandexMusic(token: await _requireToken(Catalog.yandex));
    await music.init();
    final api = music.tracks.api;
    final data = await api.getTrackDownloadInfo(music.accountID, id);
    final info = selectYandexInfo(data['result'] as List, cap);
    return await api.getTrackDownloadLink(info) as String;
  }

  static String selectYandexInfo(List rows, int cap) {
    final options =
        rows
            .whereType<Map>()
            .where(
              (item) =>
                  item['preview'] == false &&
                  item['codec'] == 'mp3' &&
                  item['bitrateInKbps'] is int &&
                  item['downloadInfoUrl'] is String,
            )
            .toList()
          ..sort(
            (a, b) => (b['bitrateInKbps'] as int).compareTo(a['bitrateInKbps']),
          );
    if (options.isEmpty) throw noFullTrack;
    final choice = options.firstWhere(
      (e) => e['bitrateInKbps'] <= cap,
      orElse: () => options.last,
    );
    final uri = Uri.parse(choice['downloadInfoUrl'] as String);
    if (uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443 ||
        !['.yandex.net', '.yandex.ru', '.yandex.com'].any(uri.host.endsWith)) {
      throw noFullTrack;
    }
    return uri.toString();
  }

  Future<CatalogAudio> resolve(String candidate, Duration expected) async {
    final source = Catalog.fromCandidate(candidate);
    if (source == null) throw noFullTrack;
    final id = candidate.substring(source.name.length + 1);
    final quality = await PlaybackSettings.instance.streamQuality();
    var seconds = expected.inSeconds;
    var hls = false;
    final String url;
    if (source == Catalog.vk) {
      if (!RegExp(r'^-?[0-9]+_[0-9]+$').hasMatch(id)) throw noFullTrack;
      final response = await _vk('getById', {'audios': id});
      final items = response is List ? response : response['items'] as List;
      final item = items.whereType<Map>().firstWhere(
        (row) => '${row['owner_id']}_${row['id']}' == id && _vkPlayable(row),
        orElse: () => throw noFullTrack,
      );
      seconds = item['duration'] as int;
      url = item['url'] as String;
    } else if (source == Catalog.yandex) {
      final cap = switch (quality) {
        AudioQuality.low => 70,
        AudioQuality.medium => 128,
        AudioQuality.high => 320,
      };
      url = await _yandexLink(id, cap).timeout(_timeout);
    } else {
      final result = await _channel
          .invokeMapMethod<String, dynamic>('resolveCatalog', {
            'provider': source.name,
            'id': id,
            'quality': quality.name,
          })
          .timeout(const Duration(seconds: 25));
      seconds = result?['duration_sec'] as int? ?? 0;
      url = result?['url'] as String? ?? '';
      hls = result?['hls'] == true;
    }
    final uri = Uri.parse(url);
    if (uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        !fullDuration(seconds, expected.inSeconds)) {
      throw noFullTrack;
    }
    return (uri: uri, hls: hls || uri.path.endsWith('.m3u8'), seconds: seconds);
  }
}
