import 'favorite_artists.dart';
import 'models.dart';

/// In-app recommendation ranking. It requires no API key, remote ranking
/// service, or server-side user profile. External catalogs only expand candidates.
class MusicRecommendationEngine {
  static const Set<String> _ignoredTokens = {
    'feat',
    'ft',
    'official',
    'audio',
    'video',
    'lyrics',
    'remix',
    'artist',
    'version',
    'prod',
    'single',
    'album',
    'the',
    'and',
    'with',
  };

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-zа-яёіїєґ0-9]+', caseSensitive: false), ' ')
      .trim();

  static Set<String> _tokens(String value) => _normalize(value)
      .split(RegExp(r'\s+'))
      .where((token) => token.length > 1 && !_ignoredTokens.contains(token))
      .toSet();

  static double _overlap(String first, String second) {
    final a = _tokens(first);
    final b = _tokens(second);
    if (a.isEmpty || b.isEmpty) return 0;
    final intersection = a.intersection(b).length;
    final union = a.union(b).length;
    return union == 0 ? 0.0 : intersection / union;
  }

  // Use title + artist even when only one copy has a provider ID. This
  // prevents imported/local tracks from reappearing as "new" recommendations.
  static String _identity(PlayerTrack track) =>
      'text:${_normalize(track.title)}|${_normalize(track.artist)}';

  static List<PlayerTrack> recommend({
    required Iterable<PlayerTrack> history,
    required Iterable<PlayerTrack> favorites,
    required Iterable<PlayerTrack> candidates,
    Iterable<String> favoriteArtistNames = const <String>[],
    int limit = 24,
  }) {
    if (limit <= 0) return const <PlayerTrack>[];
    final historyList = history.toList(growable: false);
    final favoriteList = favorites.toList(growable: false);
    final preferredArtists = favoriteArtistNames
        .map(_normalize)
        .where((name) => name.isNotEmpty)
        .toSet();
    final heard = <String>{
      ...historyList.map(_identity),
      ...favoriteList.map(_identity),
    };
    final seeds = <({PlayerTrack track, double weight})>[];
    for (var i = 0; i < historyList.length && i < 20; i++) {
      seeds.add((track: historyList[i], weight: 1 / (1 + i * .16)));
    }
    for (final favorite in favoriteList) {
      seeds.add((track: favorite, weight: 1.35));
    }

    // No listening signal means there is no defensible personal recommendation.
    // Do not disguise a generic global chart as a personalized feed.
    if (seeds.isEmpty && preferredArtists.isEmpty) {
      return const <PlayerTrack>[];
    }

    final scored = <({PlayerTrack track, double score})>[];
    final seen = <String>{};
    for (final candidate in candidates) {
      final identity = _identity(candidate);
      if (!seen.add(identity) || heard.contains(identity)) continue;
      var score = candidate.recommendationAffinity * 3.2;
      if (preferredArtists.any(
        (preferred) => creditsArtist(candidate.artist, preferred),
      )) {
        score += 7.0;
      }
      for (final seed in seeds) {
        final source = seed.track;
        final weight = seed.weight;
        if (_normalize(candidate.artist) == _normalize(source.artist)) {
          score += 5.0 * weight;
        }
        // "Single" is the placeholder for a missing album, not a shared one.
        final album = _normalize(candidate.album);
        if (album.isNotEmpty &&
            album != 'single' &&
            album == _normalize(source.album)) {
          score += 2.2 * weight;
        }
        score += _overlap(candidate.artist, source.artist) * 2.0 * weight;
        score += _overlap(candidate.title, source.title) * 1.1 * weight;
        if (candidate.duration.inSeconds > 0 && source.duration.inSeconds > 0) {
          final delta =
              (candidate.duration.inSeconds - source.duration.inSeconds).abs();
          score +=
              (1 - (delta / 180).clamp(0.0, 1.0).toDouble()) * .25 * weight;
        }
      }
      // Duration is only a tie-breaker; it must not recommend unrelated
      // songs by itself. Require a meaningful artist, album, title, or
      // candidate-source similarity signal.
      if (score >= .35) {
        scored.add((track: candidate, score: score));
      }
    }

    // Re-rank for artist diversity without discarding strong seed affinity.
    final remaining = [...scored];
    final result = <PlayerTrack>[];
    final artistCounts = <String, int>{};
    while (remaining.isNotEmpty && result.length < limit) {
      var bestIndex = 0;
      var bestScore = double.negativeInfinity;
      for (var i = 0; i < remaining.length; i++) {
        final item = remaining[i];
        final artist = _normalize(item.track.artist);
        final adjusted = item.score - (artistCounts[artist] ?? 0) * 1.15;
        if (adjusted > bestScore) {
          bestScore = adjusted;
          bestIndex = i;
        }
      }
      final selected = remaining.removeAt(bestIndex).track;
      result.add(selected);
      final artist = _normalize(selected.artist);
      artistCounts[artist] = (artistCounts[artist] ?? 0) + 1;
    }
    return List<PlayerTrack>.unmodifiable(result);
  }
}
