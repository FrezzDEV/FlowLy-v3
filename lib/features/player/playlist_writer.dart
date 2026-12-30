part of 'player_controller.dart';

class _PlaylistWriter {
  _PlaylistWriter(this.serialize);
  final Map<String, Object?> Function(PlayerTrack) serialize;
  final _cache = Expando<String>();

  Iterable<TrackRow> tracks(String group, List<PlayerTrack> tracks) sync* {
    final occurrences = <String, int>{};
    for (final (position, track) in tracks.indexed) {
      final key = track.deezerId != null
          ? 'd${track.deezerId}'
          : track.videoId != null
          ? 'v${track.videoId}'
          : jsonEncode([track.artist, track.title]);
      final count = occurrences.update(key, (n) => n + 1, ifAbsent: () => 0);
      yield (
        group: group,
        id: '$key#$count',
        position: position,
        payload: _cache[track] ??= jsonEncode(serialize(track)),
      );
    }
  }

  Iterable<TrackRow> playlists(List<MusicPlaylist> playlists) sync* {
    for (final (position, p) in playlists.indexed) {
      yield (
        group: '',
        id: p.id,
        position: position,
        payload: jsonEncode({
          'id': p.id,
          'name': p.name,
          'isSystem': p.isSystem,
          'isBookmarked': p.isBookmarked,
          if (p.author != null) 'author': p.author,
          if (p.coverPath != null) 'coverPath': p.coverPath,
        }),
      );
      yield* tracks(p.id, p.tracks);
    }
  }
}
