part of 'player_controller.dart';

extension _PlaylistStorage on PlayerController {
  Future<void> _cacheExistingLibraryArtwork() async {
    await _cacheLibraryArtwork({
      for (final playlist in _playlists)
        if (playlist.id == PlayerController.favoritesPlaylistId ||
            playlist.id == PlayerController.downloadsPlaylistId ||
            playlist.id == PlayerController.offlinePlaylistId)
          playlist.id: playlist.tracks,
    });
  }

  // An artwork fetch can outlive edits, logout, or even a playlist deletion.
  // Patch only the exact track objects still present in the same session.
  Future<void> _cacheLibraryArtwork(Map<String, List<PlayerTrack>> jobs) async {
    final generation = AccountLibrary.instance._generation;
    var changed = false;
    for (final job in jobs.entries) {
      final paths = Map<PlayerTrack, String>.identity();
      for (final track in job.value) {
        final cached = await _cacheTrackArtwork(track);
        if (generation != AccountLibrary.instance._generation) return;
        final path = cached.localArtworkPath;
        if (path != null && path != track.localArtworkPath) paths[track] = path;
      }
      if (paths.isEmpty) continue;
      final current = playlistById(job.key);
      if (current == null || !current.tracks.any(paths.containsKey)) continue;
      _playlists = [
        for (final playlist in _playlists)
          if (identical(playlist, current))
            playlist.copyWith(
              tracks: [
                for (final track in playlist.tracks)
                  if (paths[track] case final path?)
                    track.copyWith(localArtworkPath: path)
                  else
                    track,
              ],
            )
          else
            playlist,
      ];
      changed = true;
    }
    if (changed) {
      await _persistPlaylists(sync: false);
      _libraryChanged();
    }
  }

  void _ensureSystemPlaylists() {
    // These two collections are always app-local. Never resolve them through Deezer.
    final favoritesIndex = _playlists.indexWhere(
      (playlist) => playlist.id == PlayerController.favoritesPlaylistId,
    );
    if (favoritesIndex < 0) {
      _playlists.insert(
        0,
        MusicPlaylist(
          id: PlayerController.favoritesPlaylistId,
          name: 'Избранное',
          isSystem: true,
        ),
      );
    } else {
      final existing = _playlists[favoritesIndex];
      _playlists[favoritesIndex] = MusicPlaylist(
        id: PlayerController.favoritesPlaylistId,
        name: 'Избранное',
        tracks: existing.tracks,
        isSystem: true,
      );
    }

    final downloadsIndex = _playlists.indexWhere(
      (playlist) => playlist.id == PlayerController.downloadsPlaylistId,
    );
    if (downloadsIndex < 0) {
      final index = _playlists.indexWhere(
        (playlist) => playlist.id == PlayerController.favoritesPlaylistId,
      );
      _playlists.insert(
        index + 1,
        MusicPlaylist(
          id: PlayerController.downloadsPlaylistId,
          name: 'Скачанные',
          isSystem: true,
        ),
      );
    } else {
      final existing = _playlists[downloadsIndex];
      _playlists[downloadsIndex] = MusicPlaylist(
        id: PlayerController.downloadsPlaylistId,
        name: 'Скачанные',
        tracks: existing.tracks,
        isSystem: true,
      );
    }

    if (playlistById(PlayerController.offlinePlaylistId) == null) {
      final after = _playlists.indexWhere(
        (p) => p.id == PlayerController.downloadsPlaylistId,
      );
      _playlists.insert(
        after + 1,
        MusicPlaylist(
          id: PlayerController.offlinePlaylistId,
          name: PlayerController._offlineName,
          isSystem: true,
        ),
      );
    }
  }

  Future<void> _persistPlaylists({
    LibraryStore? preferences,
    bool sync = true,
  }) async {
    if (sync) AccountLibrary.instance.save();
    try {
      final store = preferences ?? await LibraryStore.getInstance();
      await store.saveTracks(
        PlayerController._playlistStorageKey,
        _writer.playlists(_playlists),
      );
    } catch (_) {
      // In-memory operations still work if a platform store is unavailable.
    }
  }

  Future<YoutubePlaylist> _fetchYoutubePlaylist(String id) async {
    if (id.startsWith('RD')) {
      throw const FormatException(
        'Это микс YouTube Music, он у каждого свой и по ссылке не открывается. '
        'Сохраните его в обычный плейлист и вставьте ссылку на него.',
      );
    }
    try {
      return await NewPipeStreamService.instance.fetchPlaylist(id);
    } catch (_) {
      throw const FormatException(
        'Не удалось загрузить список треков YouTube Music. Попробуйте ещё раз позже.',
      );
    }
  }

  PlayerTrack? _fromYoutube(YoutubeItem item) {
    if (item.videoId.isEmpty || item.title.isEmpty) return null;
    final entry = youtubeEntry(item.title, item.uploader);
    return PlayerTrack(
      title: entry.title,
      artist: entry.artist.isEmpty ? 'YouTube Music' : entry.artist,
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(seconds: item.duration),
      imageUrl: item.thumbnail.isEmpty ? null : item.thumbnail,
      videoId: item.videoId,
    );
  }

  Future<PlayerTrack?> _findImported(ImportEntry entry) async {
    final query =
        '${entry.artist.split(RegExp(r'[,;]')).first} - ${entry.title}';
    bool matches(PlayerTrack track) =>
        isSameSong(entry, track.title, track.artist);

    try {
      final rows = await DeezerService.instance.searchTracks(query, limit: 10);
      for (final track in rows.map(_fromDeezer)) {
        if (matches(track)) return track;
      }
    } catch (_) {
      // Try the FlowLy search below.
    }
    if (!FlowLyApiService.instance.isConfigured) return null;
    try {
      final rows = await FlowLyApiService.instance
          .searchTracks(query)
          .timeout(const Duration(seconds: 15));
      for (final track in rows.map(_fromApiTrack).whereType<PlayerTrack>()) {
        if (matches(track)) return track;
      }
    } catch (_) {
      // Reported to the user as not found.
    }
    return null;
  }

  Future<int?> _followShortLink(Uri link) async {
    final client = http.Client();
    try {
      var current = link;
      for (var hop = 0; hop < 4; hop++) {
        final request = http.Request('GET', current)..followRedirects = false;
        final response = await client
            .send(request)
            .timeout(const Duration(seconds: 12));
        final location = response.headers['location'];
        if (location == null) return null;
        final id = deezerPlaylistId(Uri.decodeFull(location));
        if (id != null) return id;
        current = current.resolve(location);
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }
}
