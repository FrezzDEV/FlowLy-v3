import 'favorite_artists.dart';
import 'models.dart';
import 'radio_queue.dart';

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

  static Set<String> _tokens(String normalized) => normalized
      .split(' ')
      .where((token) => token.length > 1 && !_ignoredTokens.contains(token))
      .toSet();

  // Prepare each song once instead of doing regex work per candidate/seed pair.
  static final _features = Expando<_Features>();

  static _Features _prepare(PlayerTrack track) =>
      _features[track] ??= _Features(track);

  static double _overlap(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    var matches = 0;
    for (final word in a) {
      if (b.contains(word)) matches++;
    }
    return matches / (a.length + b.length - matches);
  }

  static List<PlayerTrack> recommend({
    required Iterable<PlayerTrack> history,
    required Iterable<PlayerTrack> favorites,
    required Iterable<PlayerTrack> candidates,
    Iterable<PlayerTrack> exclude = const [],
    Iterable<String> favoriteArtistNames = const <String>[],
    int limit = 24,
  }) {
    if (limit <= 0) return const [];
    final recent = history.toList(growable: false);
    final liked = favorites.toList(growable: false);
    final preferred = favoriteArtistNames
        .map(normalizeTrackText)
        .where((s) => s.isNotEmpty)
        .toSet();
    if (recent.isEmpty && liked.isEmpty && preferred.isEmpty) return const [];

    final seeds = [
      for (var i = 0; i < recent.length && i < 20; i++)
        (_prepare(recent[i]), 1 / (1 + i * .16)),
      for (final track in liked) (_prepare(track), 1.35),
    ];
    // Prefer an enriched copy even if a bare chart entry came first.
    final ordered = candidates.toList().asMap().entries.toList()
      ..sort((a, b) {
        final order = b.value.recommendationAffinity.compareTo(
          a.value.recommendationAffinity,
        );
        return order == 0 ? a.key.compareTo(b.key) : order;
      });
    final pool = uniqueTracks(
      ordered.map((entry) => entry.value),
      exclude: [...recent, ...liked, ...exclude],
    );
    final scored = <({PlayerTrack track, double score})>[];
    for (final candidate in pool) {
      final target = _prepare(candidate);
      var score = candidate.recommendationAffinity * 3.2;
      if (preferred.isNotEmpty &&
          artistCredits(candidate.artist).any(preferred.contains)) {
        score += 7;
      }
      var durationTieBreak = 0.0;
      for (final (source, weight) in seeds) {
        if (target.artist.isNotEmpty && target.artist == source.artist) {
          score += 5 * weight;
        }
        if (target.album.isNotEmpty &&
            target.album != 'single' &&
            source.album == target.album) {
          score += 2.2 * weight;
        }
        score += _overlap(target.artistWords, source.artistWords) * 2 * weight;
        score += _overlap(target.titleWords, source.titleWords) * 1.1 * weight;
        if (target.seconds > 0 && source.seconds > 0) {
          final delta = (target.seconds - source.seconds).abs();
          if (delta < 180) {
            final bonus = (1 - delta / 180) * .25 * weight;
            if (bonus > durationTieBreak) durationTieBreak = bonus;
          }
        }
      }
      if (score >= .35) {
        scored.add((track: candidate, score: score + durationTieBreak));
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
        final artist = _prepare(item.track).artist;
        final adjusted = item.score - (artistCounts[artist] ?? 0) * 1.15;
        if (adjusted > bestScore) {
          bestScore = adjusted;
          bestIndex = i;
        }
      }
      final selected = remaining.removeAt(bestIndex).track;
      result.add(selected);
      final artist = _prepare(selected).artist;
      artistCounts[artist] = (artistCounts[artist] ?? 0) + 1;
    }
    return List<PlayerTrack>.unmodifiable(result);
  }
}

class _Features {
  _Features(PlayerTrack track)
    : artist = normalizeTrackText(track.artist),
      album = normalizeTrackText(track.album),
      seconds = track.duration.inSeconds,
      titleWords = MusicRecommendationEngine._tokens(
        normalizeTrackText(track.title),
      );
  final String artist;
  final String album;
  final int seconds;
  final Set<String> titleWords;
  late final Set<String> artistWords = MusicRecommendationEngine._tokens(
    artist,
  );
}
