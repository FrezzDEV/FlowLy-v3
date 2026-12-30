import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Listening of one calendar month, counted on the phone.
class MonthStats {
  MonthStats({
    this.seconds = 0,
    Map<String, int>? artists,
    Map<String, int>? tracks,
    Map<String, int>? genres,
    Map<String, int>? artistPlays,
    Map<String, int>? trackPlays,
    Map<String, int>? dayParts,
  }) : artists = artists ?? <String, int>{},
       tracks = tracks ?? <String, int>{},
       genres = genres ?? <String, int>{},
       artistPlays = artistPlays ?? {},
       trackPlays = trackPlays ?? {},
       dayParts = dayParts ?? <String, int>{};

  int seconds;

  /// Seconds listened by artist, track, genre and time of day.
  final Map<String, int> artists;
  final Map<String, int> tracks;
  final Map<String, int> genres;
  final Map<String, int> dayParts;

  final Map<String, int> artistPlays;
  final Map<String, int> trackPlays;

  void play(String artist, String track) {
    artistPlays[artist] = (artistPlays[artist] ?? 0) + 1;
    trackPlays[track] = (trackPlays[track] ?? 0) + 1;
  }

  void add({
    required int listened,
    required String artist,
    required String track,
    required Iterable<String> trackGenres,
    required int hour,
  }) {
    void count(Map<String, int> map, String key) {
      if (key.isNotEmpty) map[key] = (map[key] ?? 0) + listened;
    }

    seconds += listened;
    count(artists, artist);
    count(tracks, track);
    for (final genre in trackGenres) {
      count(genres, genre);
    }
    count(dayParts, dayPart(hour));
  }

  void merge(MonthStats other) {
    void sum(Map<String, int> into, Map<String, int> from) =>
        from.forEach((key, value) => into[key] = (into[key] ?? 0) + value);
    seconds += other.seconds;
    sum(artists, other.artists);
    sum(tracks, other.tracks);
    sum(artistPlays, other.artistPlays);
    sum(trackPlays, other.trackPlays);
    sum(genres, other.genres);
    sum(dayParts, other.dayParts);
  }

  Map<String, Object> toJson() => {
    'seconds': seconds,
    'artists': artists,
    'tracks': tracks,
    'trackPlays': trackPlays,
    'artistPlays': artistPlays,
    'genres': genres,
    'dayParts': dayParts,
  };

  static MonthStats fromJson(Map<dynamic, dynamic> json) {
    Map<String, int> counts(dynamic raw) => {
      if (raw is Map)
        for (final entry in raw.entries)
          if (entry.value is num) '${entry.key}': (entry.value as num).toInt(),
    };
    return MonthStats(
      seconds: (json['seconds'] as num?)?.toInt() ?? 0,
      artists: counts(json['artists']),
      tracks: counts(json['tracks']),
      artistPlays: counts(json['artistPlays']),
      trackPlays: counts(json['trackPlays']),
      genres: counts(json['genres']),
      dayParts: counts(json['dayParts']),
    );
  }
}

String dayPart(int hour) => hour < 6
    ? 'Ночью'
    : hour < 12
    ? 'Утром'
    : hour < 18
    ? 'Днём'
    : 'Вечером';

String monthKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}';

/// The biggest [limit] entries, biggest first.
List<MapEntry<String, int>> topOf(Map<String, int> map, [int limit = 5]) =>
    (map.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
        .take(limit)
        .toList();

class ListeningStats extends ChangeNotifier {
  ListeningStats._();
  static final instance = ListeningStats._();

  static const _legacyKey = 'flowly.stats.months.v1';
  String _key = '$_legacyKey.guest';
  int _generation = 0;
  bool _initialized = false;

  static String _keyFor(String? uid) =>
      uid == null || uid.isEmpty ? '$_legacyKey.guest' : '$_legacyKey.uid.$uid';

  Future<void> selectOwner(String? uid, {required String previousOwner}) async {
    final next = _keyFor(uid);
    if (_initialized && _key == next) return;
    if (_unsaved > 0) await save();
    if (!_initialized) {
      // Migrate once, to the profile recorded on disk before auth changed.
      try {
        final preferences = await SharedPreferences.getInstance();
        final old = _keyFor(previousOwner);
        final legacy = preferences.getString(_legacyKey);
        if (legacy != null && !preferences.containsKey(old)) {
          await preferences.setString(old, legacy);
        }
        if (legacy != null) await preferences.remove(_legacyKey);
      } catch (_) {
        // The current session can still use in-memory counters.
      }
      _initialized = true;
    }
    _generation++;
    _key = next;
    _months.clear();
    _restored = null;
    await load();
    notifyListeners();
  }

  Future<void> erase(String uid) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_keyFor(uid));
  }

  final Map<String, MonthStats> _months = {};
  Future<void>? _restored;
  int _unsaved = 0;

  Map<String, MonthStats> get months => Map.unmodifiable(_months);

  MonthStats get total {
    final total = MonthStats();
    _months.values.forEach(total.merge);
    return total;
  }

  Future<void> load() => _restored ??= _restore();

  Future<void> recordPlay(String artist, String track) async {
    final month = monthKey(DateTime.now());
    final generation = _generation;
    await load();
    if (generation != _generation) return;
    _months.putIfAbsent(month, MonthStats.new).play(artist, track);
    notifyListeners();
    await save();
  }

  Future<void> add({
    required int listened,
    required String artist,
    required String track,
    Iterable<String> genres = const [],
    DateTime? now,
  }) async {
    final generation = _generation;
    await load();
    if (generation != _generation) return;
    final time = now ?? DateTime.now();
    _months
        .putIfAbsent(monthKey(time), MonthStats.new)
        .add(
          listened: listened,
          artist: artist,
          track: track,
          trackGenres: genres,
          hour: time.hour,
        );
    notifyListeners();
    _unsaved += listened;
    if (_unsaved >= 15) await save();
  }

  Future<void> save() async {
    final generation = _generation;
    _unsaved = 0;
    try {
      final preferences = await SharedPreferences.getInstance();
      if (generation != _generation) return;
      await preferences.setString(
        _key,
        jsonEncode({
          for (final entry in _months.entries) entry.key: entry.value.toJson(),
        }),
      );
    } catch (_) {
      // Kept in memory until the next save.
    }
  }

  Future<void> _restore() async {
    final generation = _generation;
    try {
      final preferences = await SharedPreferences.getInstance();
      if (generation != _generation) return;
      final decoded = jsonDecode(preferences.getString(_key) ?? '{}');
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        if (entry.value is Map) {
          _months['${entry.key}'] = MonthStats.fromJson(entry.value as Map);
        }
      }
    } catch (_) {
      // Start counting again.
    }
  }
}
