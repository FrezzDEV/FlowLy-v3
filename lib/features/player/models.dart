import 'package:material_ui/material_ui.dart';

/// Controls FlowLy playback, the active queue, and the local music library.
class PlayerTrack {
  const PlayerTrack({
    required this.title,
    required this.artist,
    required this.color,
    required this.icon,
    required this.duration,
    this.album = 'Single',
    this.imageUrl,
    this.deezerId,
    this.videoId,
    this.previewUrl,
    this.deezerLink,
    this.artistImageUrl,
    this.deezerArtistId,
    this.deezerAlbumId,
    this.albumTrackCount,
    this.localAudioPath,
    this.localArtworkPath,
    this.recommendationAffinity = 0,
  });

  final String title;
  final String artist;
  final Color color;
  final IconData icon;
  final Duration duration;
  final String album;
  final String? imageUrl;
  final int? deezerId;

  /// The exact YouTube upload of a track imported from YouTube Music.
  final String? videoId;
  final String? previewUrl;
  final String? deezerLink;
  final String? artistImageUrl;
  final int? deezerArtistId;
  final int? deezerAlbumId;
  final int? albumTrackCount;
  final String? localAudioPath;
  final String? localArtworkPath;

  /// Relative similarity confidence assigned to a candidate source (0..1).
  final double recommendationAffinity;

  PlayerTrack copyWith({
    String? videoId,
    String? localAudioPath,
    bool clearLocalAudioPath = false,
    String? localArtworkPath,
    bool clearLocalArtworkPath = false,
  }) => PlayerTrack(
    title: title,
    artist: artist,
    color: color,
    icon: icon,
    duration: duration,
    album: album,
    imageUrl: imageUrl,
    deezerId: deezerId,
    videoId: videoId ?? this.videoId,
    previewUrl: previewUrl,
    deezerLink: deezerLink,
    artistImageUrl: artistImageUrl,
    deezerArtistId: deezerArtistId,
    deezerAlbumId: deezerAlbumId,
    albumTrackCount: albumTrackCount,
    localAudioPath: clearLocalAudioPath
        ? null
        : (localAudioPath ?? this.localAudioPath),
    localArtworkPath: clearLocalArtworkPath
        ? null
        : (localArtworkPath ?? this.localArtworkPath),
    recommendationAffinity: recommendationAffinity,
  );

  // Deezer preview URLs are metadata only. Playback duration always
  // reflects the complete catalog track, never the 30-second preview limit.
  Duration get playbackDuration => duration;
}

class MusicPlaylist {
  MusicPlaylist({
    required this.id,
    required this.name,
    Iterable<PlayerTrack> tracks = const <PlayerTrack>[],
    this.isSystem = false,
    this.coverPath,
    this.isBookmarked = false,
    this.author,
  }) : tracks = List<PlayerTrack>.unmodifiable(tracks);

  final String id;
  final String name;
  final List<PlayerTrack> tracks;
  final bool isSystem;
  final String? coverPath;
  final bool isBookmarked;
  final String? author;
  bool get published => id.startsWith('community_');

  MusicPlaylist copyWith({
    String? name,
    Iterable<PlayerTrack>? tracks,
    String? coverPath,
    bool clearCoverPath = false,
    bool? isBookmarked,
  }) => MusicPlaylist(
    id: id,
    name: name ?? this.name,
    tracks: tracks ?? this.tracks,
    isSystem: isSystem,
    coverPath: clearCoverPath ? null : (coverPath ?? this.coverPath),
    isBookmarked: isBookmarked ?? this.isBookmarked,
    author: author,
  );
}
