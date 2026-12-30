part of 'player_controller.dart';

extension _Discovery on PlayerController {
  Future<ArtistCatalog> _loadArtistCatalog(String name) async {
    const timeout = Duration(seconds: 15);

    Future<List<PlayerTrack>> fromApi() async {
      if (!FlowLyApiService.instance.isConfigured) return const [];
      try {
        final rows = await FlowLyApiService.instance
            .searchTracks(name)
            .timeout(timeout);
        return rows
            .map(_fromApiTrack)
            .whereType<PlayerTrack>()
            .where((track) => creditsArtist(track.artist, name))
            .toList();
      } catch (_) {
        return const [];
      }
    }

    Future<List<PlayerTrack>> top(int artistId, int limit) async {
      try {
        final rows = await DeezerService.instance
            .fetchArtistTracks(artistId, limit: limit)
            .timeout(timeout);
        return rows.map(_fromDeezer).toList();
      } catch (_) {
        return const [];
      }
    }

    int? artistId;
    Future<({List<PlayerTrack> own, List<PlayerTrack> related})>
    fromDeezer() async {
      try {
        final found = await DeezerService.instance
            .searchArtists(name, limit: 10)
            .timeout(timeout);
        for (final item in found) {
          if (item['id'] is num &&
              normalizeTrackText((item['name'] ?? '').toString()) ==
                  normalizeTrackText(name)) {
            artistId = (item['id'] as num).toInt();
            break;
          }
        }
        final id = artistId;
        if (id == null) return (own: <PlayerTrack>[], related: <PlayerTrack>[]);
        final own = top(id, 15);
        final similar = await DeezerService.instance
            .fetchRelatedArtists(id, limit: 3)
            .timeout(timeout)
            .catchError((Object _) => <Map<String, dynamic>>[]);
        final related = await Future.wait([
          for (final item in similar)
            if (item['id'] is num) top((item['id'] as num).toInt(), 5),
        ]);
        return (own: await own, related: interleaveTracks(related));
      } catch (_) {
        return (own: <PlayerTrack>[], related: <PlayerTrack>[]);
      }
    }

    final api = fromApi();
    final deezer = await fromDeezer();
    final own = uniqueTracks(
      interleaveTracks([await api, deezer.own]),
    ).take(10).toList();
    final related = [...deezer.related];
    // Artist endpoints sometimes return only collaborations with the seed.
    if (!related.any((item) => !isArtistFavorite(primaryArtist(item.artist)))) {
      final seed = own.map((t) => t.deezerId).whereType<int>().firstOrNull;
      if (seed != null) {
        for (final source in [
          () => _deezerTrackRadio(seed),
          if (FlowLyApiService.instance.isConfigured) () => _apiRadio(seed),
        ]) {
          try {
            related.addAll(
              (await source().timeout(
                timeout,
              )).where((track) => !creditsArtist(track.artist, name)),
            );
            if (related.any(
              (t) => !isArtistFavorite(primaryArtist(t.artist)),
            )) {
              break;
            }
          } catch (_) {
            // A missing radio must not discard the artist's own catalog.
          }
        }
      }
    }
    return ArtistCatalog(
      name: name,
      artistId: artistId,
      fetchedAt: DateTime.now(),
      tracks: own,
      related: uniqueTracks(related, exclude: own).take(15).toList(),
    );
  }

  void _refreshRecommendations() {
    final candidates = <String, PlayerTrack>{};
    for (final track in [
      ..._recommendationCandidates,
      ...PlayerController.catalog,
    ]) {
      final key =
          track.deezerId?.toString() ??
          '${track.title.toLowerCase()}|${track.artist.toLowerCase()}';
      final previous = candidates[key];
      if (previous == null ||
          track.recommendationAffinity > previous.recommendationAffinity) {
        candidates[key] = track;
      }
    }
    final favorites =
        playlistById(PlayerController.favoritesPlaylistId)?.tracks ??
        const <PlayerTrack>[];
    final allowed = candidates.values.where(_isRecommendable);
    final history = _recentlyPlayed
        .where(
          (track) =>
              !_quickSkips.contains(trackTextKey(track)) &&
              _isRecommendable(track),
        )
        .toList();
    final noSignals = history.isEmpty && favorites.isEmpty;
    if (noSignals && _favoriteArtists.isEmpty) {
      // Cold start: show the available chart/discovery candidates until the
      // user has supplied enough listening signals for personalization.
      _recommendations = List<PlayerTrack>.unmodifiable(
        uniqueTracks(allowed, exclude: _recentlyPlayed).take(24),
      );
      return;
    }
    final preferred = _favoriteArtists.map(normalizeTrackText).toSet();
    final ranked = MusicRecommendationEngine.recommend(
      history: history,
      favorites: favorites,
      favoriteArtistNames: preferred,
      candidates: allowed,
      exclude: _recentlyPlayed,
      limit: 24,
    );
    final own = uniqueTracks(
      _artistPool.tracks.where(_isRecommendable),
      exclude: [..._recentlyPlayed, ...favorites],
    );
    final related = uniqueTracks(
      _artistPool.related.where(_isRecommendable),
      exclude: [..._recentlyPlayed, ...favorites],
    );
    _recommendations = preferred.isEmpty
        ? ranked
        : DiscoveryMixer.mix(
            preferred: preferred,
            own: own,
            related: related,
            ranked: ranked,
            hasHistory: !noSignals,
          );
  }

  Future<void> _cacheRecommendationCandidates() async {
    final owner = _localOwner;
    try {
      final preferences = await LibraryStore.getInstance();
      if (owner != _localOwner) return;
      await preferences.setString(
        _localKey(PlayerController._recommendationCandidatesKey, owner),
        jsonEncode(
          _recommendationCandidates
              .take(120)
              .map(_trackToJson)
              .toList(growable: false),
        ),
      );
    } catch (_) {
      // Recommendations remain available for the current session.
    }
  }
}
