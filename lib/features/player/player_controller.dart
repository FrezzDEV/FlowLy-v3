import '../../core/settings/audio_effects.dart';
import '../../core/storage/track_storage.dart';
import '../../core/firebase/flowly_firebase.dart';
import 'package:flowly/core/version.dart';
import 'queue_controller.dart';
import 'prefetch_cache.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'package:material_ui/material_ui.dart';
import '../../core/data/lyrics/lrclib_service.dart';
import '../../core/data/metadata/cover_url.dart';
import '../../core/data/metadata/ai_labels.dart';
import '../../core/settings/playback_settings.dart';
import '../../core/storage/library_store.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/data/deezer/deezer_service.dart';
import '../../core/data/api/flowly_api_service.dart';
import '../../core/data/newpipe/newpipe_stream_service.dart';
import '../../core/data/lastfm/lastfm_service.dart';
import '../../core/data/providers/audius/audius_provider.dart';
import '../../core/data/providers/common/stream_provider.dart';
import '../../core/data/providers/catalog_streams.dart';
import '../library/backup.dart';
import '../profile/listening_stats.dart';
import '../library/playlist_import.dart';
import 'fade.dart';
import 'favorite_artists.dart';
import 'radio_queue.dart';
import 'stream_resolver.dart';
import 'playback_diagnostics.dart';

import 'models.dart';
import 'ranking.dart';
import 'sleep_timer_controller.dart';
export 'models.dart';
export 'ranking.dart';
part 'account_library.dart';
part 'download_transfer.dart';
part 'playlist_writer.dart';
part 'playback_checkpoint.dart';
part 'transition.dart';
part 'discovery.dart';
part 'playlist_storage.dart';
part 'download_jobs.dart';

String? _largeCover(String? url) => url == null ? null : highResCover(url);

enum PlaybackRepeatMode { off, one, all }

class PlayerController extends ChangeNotifier with WidgetsBindingObserver {
  static final PlayerController instance = PlayerController._();

  static const String favoritesPlaylistId = 'system_favorites';
  static const String downloadsPlaylistId = 'system_downloads';
  static const String offlinePlaylistId = 'system_offline';
  static const String _offlineName = 'Офлайн-рекомендации';
  static const String _playlistStorageKey = 'flowly.playlists.v1';
  static const String _recentSearchesKey = 'flowly.search.history.v1';
  static const String _recentSearchTracksKey = 'flowly.search.tracks.v1';
  static const String _recentSearchArtistsKey = 'flowly.search.artists.v1';
  static const String _favoriteArtistsKey = 'flowly.favorite.artists.v1';
  static const String _artistPoolKey = 'flowly.favorite.artists.pool.v1';
  static const String _excludedTagsKey = 'flowly.excluded.tags.v1';
  static const String _dislikedKey = 'flowly.disliked.tracks.v1';
  static const int _maxSkips = 15;
  static const String _recentlyPlayedKey = 'flowly.recently.played.v1';
  static const String _playCountsKey = 'flowly.play.counts.v1';
  static const String _recommendationCandidatesKey =
      'flowly.recommendation.candidates.v1';

  // Real catalog entries are loaded from Deezer. No fabricated demo tracks.
  static List<PlayerTrack> catalog = <PlayerTrack>[];

  LibraryStore? _playbackStore;
  Duration _resumeAt = Duration.zero;
  int _savedSecond = 0;
  PlayerTrack _currentTrack = _emptyTrack;
  static const _emptyTrack = PlayerTrack(
    title: '',
    artist: '',
    album: '',
    color: Color(0xFF252830),
    icon: Icons.music_note_rounded,
    duration: Duration.zero,
  );
  bool _isPlaying = false;
  bool _countedSelection = false;
  final Set<String> _quickSkips = {};
  int _feedRequest = 0;
  bool _isResolvingTrack = false;
  double _progress = 0;
  bool _initialized = false;
  bool _hasAudioSource = false;
  bool _isFullTrackSource = false;
  int _audioRequest = 0;
  Future<void> _sourceChangeQueue = Future<void>.value();
  final positionTick = ValueNotifier<Duration>(Duration.zero);
  int _lastProgressNotificationMs = 0;
  String? _playbackError;
  Object? _playbackFailure;
  AudioPlayer _audioPlayer = AudioPlayer();
  late final _transition = _Transition(this);
  final ValueNotifier<int> searchHistoryRevision = ValueNotifier<int>(0);
  final _activeDownloads = <String, _Transfer>{};
  final List<String> _recentSearchQueries = <String>[];
  final List<PlayerTrack> _recentSearchTracks = <PlayerTrack>[];
  final List<Map<String, dynamic>> _recentSearchedArtists =
      <Map<String, dynamic>>[];
  final List<String> _favoriteArtists = <String>[];
  final FavoriteArtistPool _artistPool = FavoriteArtistPool();
  final Set<String> _excludedTags = <String>{};
  final Set<String> _disliked = <String>{};

  /// Tried after YouTube, in this order.
  final List<StreamProvider> _backupProviders = <StreamProvider>[
    AudiusProvider(),
  ];

  CatalogStreams get catalogs => CatalogStreams(owner: _localOwner);
  Catalog? _selectedCatalog;
  String? _activeCatalogId;
  final _diagnostics = PlaybackDiagnostics();
  String? _streamProvider;
  Catalog? get playingCatalog => _activeCatalogId == null
      ? null
      : Catalog.fromCandidate(_activeCatalogId!);

  /// Tracks no source could play, for the current queue only.
  final Set<String> _unavailable = <String>{};
  final List<PlayerTrack> _recentlyPlayed = <PlayerTrack>[];
  final Map<String, int> _playCounts = <String, int>{};
  List<PlayerTrack> _globalPopularTracks = <PlayerTrack>[];
  final List<PlayerTrack> _recommendationCandidates = <PlayerTrack>[];
  List<PlayerTrack> _recommendations = <PlayerTrack>[];
  List<PlayerTrack> _playQueue = <PlayerTrack>[];
  final List<PlayerTrack> _previousTracks = <PlayerTrack>[];
  bool _completionHandled = false;

  /// The user intent an end-of-queue wait is already running for.
  int _waitingIntent = -1;

  /// Changes when the user picks a track or pauses, so a pending automatic
  /// transition never overrides what the user did.
  int _userIntent = 0;

  /// Changes when a new queue replaces the old one.
  int _queueGeneration = 0;
  int _refillGeneration = -1;
  Future<void>? _refill;
  Completer<void>? _queueGrew;
  final List<PlayerTrack> _replayPool = <PlayerTrack>[];

  /// Album or playlist the queue was started from; repeat-all restarts it.
  List<PlayerTrack>? _queueContext;

  /// Position in the history where the current queue began.
  int _cycleStart = 0;
  static const int _minUpcoming = 3;
  static const int _enoughUpcoming = 5;
  static const int _instantCount = 6;

  /// Tracks queued from local data until the radio answers.
  final Set<String> _provisional = <String>{};

  /// Queued by hand: they keep their place ahead of the radio.
  final Set<String> _manual = <String>{};

  /// Removed by hand: the radio must not bring them back to this queue.
  final Set<String> _dismissed = <String>{};

  /// Test seams: replace the network sources, audio start and retry pause.
  @visibleForTesting
  RadioSources Function(PlayerTrack seed)? debugRadioSources;

  /// Returns the stream error for the track, or null when it starts.
  @visibleForTesting
  Future<String?> Function(PlayerTrack track)? debugStartPlayback;
  @visibleForTesting
  ArtistCatalogLoader? debugArtistLoader;
  @visibleForTesting
  List<PlayerTrack>? debugInstantTracks;
  @visibleForTesting
  Duration retryDelay = const Duration(seconds: 2);
  PlaybackRepeatMode _repeatMode = PlaybackRepeatMode.off;
  int _recommendationRefreshGeneration = 0;
  bool _refreshingStream = false;
  DateTime? _streamResolvedAt;
  final _prefetch = PrefetchCache();
  final Set<String> _prefetchingTracks = <String>{};
  List<LastFmTag> _currentTrackTags = const <LastFmTag>[];
  List<LastFmTrack> _lastFmSimilarTracks = const <LastFmTrack>[];

  List<LastFmTag> get currentTrackTags => List.unmodifiable(_currentTrackTags);
  List<LastFmTrack> get lastFmSimilarTracks =>
      List.unmodifiable(_lastFmSimilarTracks);

  /// Ranked locally from listening history and cached candidate metadata.
  /// The playback queue remains separate from the recommendation feed.
  List<PlayerTrack> get recommendations =>
      List<PlayerTrack>.unmodifiable(_recommendations);

  bool playlistContains(MusicPlaylist playlist, PlayerTrack track) =>
      playlist.tracks.any((item) => _sameTrack(item, track));

  bool isTrackFavorite(PlayerTrack track) =>
      playlistById(
        favoritesPlaylistId,
      )?.tracks.any((item) => _sameTrack(item, track)) ??
      false;

  PlayerController._() {
    AiLabels.instance.addListener(_onAiLabelsChanged);
    unawaited(PlaybackSettings.instance.load());
    // Widget tests must not leave timers behind.
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      Timer(const Duration(seconds: 45), topUpOffline);
      Timer.periodic(const Duration(minutes: 30), (_) => topUpOffline());
    }
    if (Platform.isAndroid) unawaited(AudioEffects.instance.load());
    _wire(_audioPlayer);
  }

  void _onPlayerState(PlayerState state) {
    if (!_countedSelection &&
        _hasAudioSource &&
        state.playing &&
        state.processingState == ProcessingState.ready) {
      _countedSelection = true;
      unawaited(
        ListeningStats.instance.recordPlay(
          primaryArtist(_currentTrack.artist),
          '${_currentTrack.artist} - ${_currentTrack.title}',
        ),
      );
      unawaited(_recordRecentlyPlayed(_currentTrack));
      _recordGlobalPlay(_currentTrack);
    }
    if (state.playing) _isResolvingTrack = false;
    _isPlaying = state.playing;
    if (state.processingState != ProcessingState.completed) {
      _completionHandled = false;
    } else {
      // Keep the media service active while immediately advancing the queue.
      _isPlaying = false;
      _progress = 1;
      if (!_completionHandled) {
        _completionHandled = true;
        _onSourceCompleted();
      }
    }
    notifyListeners();
  }

  void _wire(AudioPlayer player) {
    if (Platform.isAndroid) {
      player.androidAudioSessionIdStream.listen((id) {
        if (identical(player, _audioPlayer)) AudioEffects.instance.attach(id);
      });
    }
    player.currentIndexStream.listen(
      (index) => _transition.onIndex(player, index),
    );
    player.playerStateStream.listen((state) {
      if (!identical(player, _audioPlayer)) return;
      if (!state.playing && !player.playing) _transition.stopTail();
      _onPlayerState(state);
    });
    player.positionStream.listen((position) {
      if (!identical(player, _audioPlayer)) return;
      if (!_hasAudioSource) {
        _progress = 0;
        return;
      }
      _transition.tick(position);
      if (!identical(player, _audioPlayer)) return;
      _applyFade(position);
      _countListening(position);
      final duration = currentPlaybackDuration;
      if (duration.inMilliseconds > 0) {
        _progress = (position.inMilliseconds / duration.inMilliseconds)
            .clamp(0.0, 1.0)
            .toDouble();
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - _lastProgressNotificationMs >= 1000) {
          _lastProgressNotificationMs = now;
          positionTick.value = position;
          if ((position.inSeconds - _savedSecond).abs() >= 10) _savePosition();
        }
      }
    });
    player.errorStream.listen((error) {
      if (!identical(player, _audioPlayer) ||
          !_hasAudioSource ||
          _refreshingStream) {
        return;
      }
      _reportActiveError(error);
      unawaited(_refreshStreamAfterError());
    });
  }

  late final _writer = _PlaylistWriter(_trackToJson);
  List<MusicPlaylist> _playlists = [
    MusicPlaylist(id: favoritesPlaylistId, name: 'Избранное', isSystem: true),
    MusicPlaylist(id: downloadsPlaylistId, name: 'Скачанные', isSystem: true),
    MusicPlaylist(id: offlinePlaylistId, name: _offlineName, isSystem: true),
  ];

  void _onSourceCompleted() {
    final completedTrack = _currentTrack;
    final completedDuration = currentPlaybackDuration.inMilliseconds;
    if (completedTrack.deezerId != null) {
      unawaited(
        FlowLyApiService.instance.recordEvent(
          deezerId: completedTrack.deezerId!,
          eventType: 'complete',
          playedMs: completedDuration,
          durationMs: completedTrack.duration.inMilliseconds,
        ),
      );
    }
    if (_sleep.afterTrack) {
      _sleep.cancel();
      unawaited(_audioPlayer.pause());
      unawaited(_audioPlayer.seek(Duration.zero));
      _progress = 0;
      return;
    }
    _isResolvingTrack = true;
    if (_repeatMode == PlaybackRepeatMode.one) {
      Future<void>.microtask(_restartCurrent);
    } else {
      Future<void>.microtask(handleTrackCompleted);
    }
  }

  double _volume = 1;

  void _applyFade(Duration position) {
    final volume = fadeVolume(
      position,
      _audioPlayer.duration,
      _repeatMode == PlaybackRepeatMode.one
          ? Duration.zero
          : Duration(seconds: PlaybackSettings.instance.fadeSeconds),
    );
    if ((volume - _volume).abs() < 0.02 && !(volume == 1 && _volume != 1)) {
      return;
    }
    _volume = volume;
    unawaited(_audioPlayer.setVolume(volume));
  }

  late final _sleep = SleepTimerController(
    onExpire: () => unawaited(pausePlayback()),
    onChange: notifyListeners,
  );
  bool get sleepAfterTrack => _sleep.afterTrack;
  bool get hasSleepTimer => _sleep.active;
  Duration? get sleepRemaining => _sleep.remaining;
  void setSleepTimer(Duration after) => _sleep.schedule(after);
  void sleepAfterCurrent() => _sleep.schedule();
  void cancelSleepTimer() => _sleep.cancel();

  final _queue = QueueController();
  bool get isShuffled => _queue.shuffled;

  void toggleShuffle() {
    _transition.invalidate();
    _queue.shuffled = !isShuffled;
    _playQueue = _queue.arrange(_playQueue, currentQueueIndex);
    _saveQueue();
    notifyListeners();
  }

  @visibleForTesting
  set debugQueue(List<PlayerTrack> tracks) {
    _playQueue = List<PlayerTrack>.of(tracks);
    _queue.shuffled = false;
  }

  Future<void> _restartCurrent() async {
    try {
      _countedSelection = false;
      await _audioPlayer.seek(Duration.zero);
      _progress = 0;
      await _audioPlayer.play();
    } catch (error) {
      _playbackError = error.toString();
      _isResolvingTrack = false;
      notifyListeners();
    }
  }

  /// Automatic transition after the current track ends.
  @visibleForTesting
  Future<void> handleTrackCompleted() => _playNextFromQueue(automatic: true);

  PlayerTrack get currentTrack => _currentTrack;
  PlaybackRepeatMode get repeatMode => _repeatMode;
  List<PlayerTrack> get queue => List<PlayerTrack>.unmodifiable(_playQueue);
  int get currentQueueIndex =>
      _playQueue.indexWhere((item) => _sameTrack(item, _currentTrack));

  /// Puts the track right after the current one.
  Future<void> playNext(PlayerTrack track) => _enqueue(track, first: true);

  /// Puts the track after the ones already queued by hand, before the radio.
  Future<void> addToQueue(PlayerTrack track) => _enqueue(track, first: false);

  Future<void> _enqueue(PlayerTrack track, {required bool first}) async {
    if (_currentTrack.title.isEmpty) return playTrack(track);
    if (_sameTrack(track, _currentTrack)) return;
    _unavailable.remove(trackTextKey(track));
    _dismissed.remove(trackTextKey(track));
    final queue = _queue.insert(
      _playQueue,
      _currentTrack,
      track,
      first: first,
      manual: _manual,
    );
    _manual.add(trackTextKey(track));
    _commitQueue(queue);
  }

  /// Drag and drop among the upcoming tracks, with the indexes of
  /// `ReorderableListView.onReorder`.
  void moveInQueue(int oldIndex, int newIndex) {
    final next = _queue.move(_playQueue, currentQueueIndex, oldIndex, newIndex);
    if (next != null) _commitQueue(next);
  }

  void removeFromQueue(PlayerTrack track) {
    if (_sameTrack(track, _currentTrack)) return;
    _dismissed.add(trackTextKey(track));
    _manual.remove(trackTextKey(track));
    _replayPool.removeWhere((item) => _sameTrack(item, track));
    _commitQueue([
      for (final item in _playQueue)
        if (!_sameTrack(item, track)) item,
    ]);
    _ensureUpcoming();
  }

  void _libraryChanged() => notifyListeners();

  void _commitQueue(List<PlayerTrack> queue) {
    _transition.invalidate();
    _playQueue = queue;
    _saveQueue();
    // What the listener arranged is no longer a stand-in to be replaced.
    _provisional.clear();
    notifyListeners();
    unawaited(_prefetchNextTrack());
  }

  void cycleRepeatMode() {
    _transition.invalidate();
    _repeatMode = switch (_repeatMode) {
      PlaybackRepeatMode.off => PlaybackRepeatMode.one,
      PlaybackRepeatMode.one => PlaybackRepeatMode.all,
      PlaybackRepeatMode.all => PlaybackRepeatMode.off,
    };
    _saveQueue();
    notifyListeners();
  }

  Future<void> playQueuedTrack(PlayerTrack track) =>
      _playTrack(track, preserveQueue: true);

  /// Tracks ranked by plays recorded by this FlowLy installation.
  List<PlayerTrack> get popularTracks {
    if (FlowLyApiService.instance.isConfigured) {
      return List<PlayerTrack>.unmodifiable(_globalPopularTracks);
    }
    final known = <String, PlayerTrack>{};
    for (final track in [
      ...catalog,
      ..._recentlyPlayed,
      ...(playlistById(favoritesPlaylistId)?.tracks ?? const <PlayerTrack>[]),
    ]) {
      known.putIfAbsent(_trackKey(track), () => track);
    }
    final ranked =
        known.entries
            .where((entry) => (_playCounts[entry.key] ?? 0) > 0)
            .toList()
          ..sort((a, b) {
            final byPlays = (_playCounts[b.key] ?? 0).compareTo(
              _playCounts[a.key] ?? 0,
            );
            return byPlays != 0
                ? byPlays
                : a.value.title.compareTo(b.value.title);
          });
    return List<PlayerTrack>.unmodifiable(
      ranked.take(8).map((entry) => entry.value),
    );
  }

  String _trackKey(PlayerTrack track) =>
      track.deezerId?.toString() ??
      '${track.title.toLowerCase()}|${track.artist.toLowerCase()}';
  bool get isPlaying => _isPlaying;
  bool get shouldKeepAudioServiceForeground => _isPlaying || _isResolvingTrack;
  bool get isFavorite =>
      playlistById(
        favoritesPlaylistId,
      )?.tracks.any((track) => _sameTrack(track, _currentTrack)) ??
      false;
  double get progress => _progress;
  Duration get currentPlaybackDuration =>
      _hasAudioSource && _audioPlayer.duration != null
      ? _audioPlayer.duration!
      : _currentTrack.duration;
  String? get playbackError => _playbackError;
  List<MusicPlaylist> get playlists =>
      List<MusicPlaylist>.unmodifiable(_playlists);

  bool isPlaylistBookmarked(String playlistId) =>
      playlistById(playlistId)?.isBookmarked ?? false;

  Future<void> togglePublishedBookmark(MusicPlaylist item) async {
    if (!item.published) return;
    if (playlistById(item.id) == null) {
      _playlists = [..._playlists, item.copyWith(isBookmarked: true)];
    } else {
      _playlists = _playlists.where((p) => p.id != item.id).toList();
    }
    notifyListeners();
    await _persistPlaylists();
  }

  Future<void> togglePlaylistBookmark(String playlistId) async {
    final index = _playlists.indexWhere(
      (playlist) => playlist.id == playlistId,
    );
    if (index < 0 || _playlists[index].isSystem) return;
    final updated = [..._playlists];
    updated[index] = updated[index].copyWith(
      isBookmarked: !updated[index].isBookmarked,
    );
    _playlists = updated;
    notifyListeners();
    await _persistPlaylists();
  }

  List<String> get recentSearchQueries =>
      List<String>.unmodifiable(_recentSearchQueries);
  List<PlayerTrack> get recentSearchTracks =>
      List<PlayerTrack>.unmodifiable(_recentSearchTracks);
  List<Map<String, dynamic>> get recentSearchedArtists =>
      List<Map<String, dynamic>>.unmodifiable(_recentSearchedArtists);
  List<String> get favoriteArtists =>
      List<String>.unmodifiable(_favoriteArtists);

  bool isArtistFavorite(String name) => _favoriteArtists.any(
    (item) => item.toLowerCase() == name.trim().toLowerCase(),
  );

  static const maxFavoriteArtists = 1000;
  // The v2 preference sample has a separate limit from v1 follows.
  static const maxDiscoveryArtists = 50;
  List<String> get discoveryArtists =>
      _favoriteArtists.take(maxDiscoveryArtists).toList();

  Future<void> setFavoriteArtists(Iterable<String> artists) async {
    final seen = <String>{};
    final updated = <String>[];
    for (final raw in artists) {
      final name = raw.trim();
      if (name.isNotEmpty &&
          seen.add(name.toLowerCase()) &&
          updated.length < maxFavoriteArtists) {
        updated.add(name);
      }
    }
    _favoriteArtists
      ..clear()
      ..addAll(updated);
    _artistPool.select(_favoriteArtists);
    AccountLibrary.instance.save();
    _refreshRecommendations();
    notifyListeners();
    try {
      final preferences = await LibraryStore.getInstance();
      await preferences.setStringList(_favoriteArtistsKey, _favoriteArtists);
    } catch (_) {
      // Keep the selection for the current session if storage is unavailable.
    }
    unawaited(_refreshArtistPool());
  }

  bool _hasLocalExclusions = false;
  bool get hasLocalExclusions => _hasLocalExclusions;
  Set<String> get excludedTags => Set<String>.unmodifiable(_excludedTags);

  /// "Do not recommend" categories, also applied to sources on the phone.
  Future<void> setExcludedTags(Iterable<String> tags) async {
    _hasLocalExclusions = true;
    _excludedTags
      ..clear()
      ..addAll(tags);
    _pruneRadio();
    _refreshRecommendations();
    notifyListeners();
    try {
      final preferences = await LibraryStore.getInstance();
      await preferences.setStringList(
        _localKey(_excludedTagsKey),
        _excludedTags.toList(),
      );
    } catch (_) {}
  }

  bool _isRecommendable(PlayerTrack track) {
    final key = trackTextKey(track);
    return !_disliked.contains(key) &&
        !(track.deezerId != null &&
            _disliked.contains('d:${track.deezerId}')) &&
        !(track.videoId != null && _disliked.contains('v:${track.videoId}')) &&
        !_unavailable.contains(key) &&
        !(_excludedTags.contains('ai') &&
            AiLabels.instance.isAi(track.deezerId)) &&
        !isExcludedVersion(track, _excludedTags);
  }

  void _onAiLabelsChanged() {
    if (!_excludedTags.contains('ai')) return;
    _pruneRadio();
    _refreshRecommendations();
    notifyListeners();
  }

  /// A discovery preference must not silently edit a playlist or a manual queue.
  void _pruneRadio() {
    _replayPool.removeWhere((track) => !_isRecommendable(track));
    final index = currentQueueIndex;
    if (index < 0 || _upcomingCount == 0) return;
    final kept = _playQueue.take(index + 1).toList();
    for (final track in _playQueue.skip(index + 1)) {
      final key = trackTextKey(track);
      if (_isRecommendable(track) ||
          _manual.contains(key) ||
          (_queueContext?.any((item) => _sameTrack(track, item)) ?? false)) {
        kept.add(track);
      } else {
        _provisional.remove(key);
      }
    }
    if (kept.length == _playQueue.length) return;
    _playQueue = kept;
    _ensureUpcoming();
  }

  Future<void> _refreshArtistPool() async {
    var changed = false;
    await _artistPool.refresh(
      debugArtistLoader ?? _loadArtistCatalog,
      onChanged: () {
        changed = true;
        _refreshRecommendations();
        notifyListeners();
      },
    );
    if (!changed) return;
    try {
      final preferences = await LibraryStore.getInstance();
      await preferences.setString(
        _artistPoolKey,
        jsonEncode([
          for (final item in _artistPool.catalogs)
            {
              'name': item.name,
              'id': item.artistId,
              'at': item.fetchedAt.millisecondsSinceEpoch,
              'tracks': item.tracks.map(_trackToJson).toList(),
              'related': item.related.map(_trackToJson).toList(),
            },
        ]),
      );
    } catch (_) {
      // The pool is rebuilt on the next start.
    }
  }

  List<ArtistCatalog> _readStoredPool(String? encoded) {
    if (encoded == null || encoded.isEmpty) return const <ArtistCatalog>[];
    try {
      return [
        for (final item in (jsonDecode(encoded) as List).whereType<Map>())
          ArtistCatalog(
            name: item['name'].toString(),
            artistId: (item['id'] as num?)?.toInt(),
            fetchedAt: DateTime.fromMillisecondsSinceEpoch(
              (item['at'] as num).toInt(),
            ),
            tracks: _readStoredTracks(jsonEncode(item['tracks'])),
            related: _readStoredTracks(jsonEncode(item['related'])),
          ),
      ];
    } catch (_) {
      return const <ArtistCatalog>[];
    }
  }

  /// Songs of one favorite: from the FlowLy search and, from the phone, the
  /// Deezer top plus a few similar artists. Either source may fail.
  Future<void> recordSearchedArtist(
    Map<String, dynamic> artist, {
    bool fromResults = false,
  }) async {
    final name = (artist['name'] ?? '').toString().trim();
    if (name.isEmpty) return;
    final rawId = artist['id'];
    final id = rawId is num ? rawId.toInt() : int.tryParse('$rawId');
    final picture =
        (artist['picture_xl'] ??
                artist['picture_big'] ??
                artist['picture_medium'] ??
                artist['picture'] ??
                '')
            .toString();
    final entry = <String, dynamic>{
      if (id != null) 'id': id,
      'name': name,
      'picture': picture,
    };
    var opens = 0;
    _recentSearchedArtists.removeWhere((item) {
      final itemId = item['id'];
      final same = id != null && itemId is num
          ? itemId.toInt() == id
          : (item['name'] ?? '').toString().toLowerCase() == name.toLowerCase();
      if (same) opens = (item['opens'] as int?) ?? 0;
      return same;
    });
    if (fromResults) {
      opens++;
      unawaited(FlowLyApiService.instance.recordArtistSelection(name));
    }
    entry['opens'] = opens;
    _recentSearchedArtists.insert(0, entry);
    if (_recentSearchedArtists.length > 20) _recentSearchedArtists.removeLast();
    searchHistoryRevision.value++;
    notifyListeners();
    await _persistHistory();
  }

  Future<void> removeSearchedArtist(Map<String, dynamic> artist) async {
    final id = artist['id'];
    final name = (artist['name'] ?? '').toString().toLowerCase();
    _recentSearchedArtists.removeWhere((item) {
      final itemId = item['id'];
      if (id is num && itemId is num) return itemId.toInt() == id.toInt();
      return (item['name'] ?? '').toString().toLowerCase() == name;
    });
    searchHistoryRevision.value++;
    notifyListeners();
    await _persistHistory();
  }

  List<PlayerTrack> get recentlyPlayed =>
      List<PlayerTrack>.unmodifiable(_recentlyPlayed);

  // Compatibility with the player widget; timing comes from just_audio.
  void setExternalPlaybackClock(bool enabled) {}
  void setExternalProgress(double value) => seek(value);

  Future<void> recordSearchQuery(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;
    _recentSearchQueries.removeWhere(
      (item) => item.toLowerCase() == clean.toLowerCase(),
    );
    _recentSearchQueries.insert(0, clean);
    if (_recentSearchQueries.length > 12) _recentSearchQueries.removeLast();
    searchHistoryRevision.value++;
    notifyListeners();
    await _persistHistory();
  }

  Future<void> clearSearchHistory() async {
    _recentSearchTracks.clear();
    _recentSearchedArtists.clear();
    await clearSearchQueries();
  }

  Future<void> clearSearchQueries() async {
    _recentSearchQueries.clear();
    searchHistoryRevision.value++;
    notifyListeners();
    await _persistHistory();
  }

  Future<void> recordSelectedSearchTrack(PlayerTrack track) async {
    _recentSearchTracks.removeWhere((item) => _sameTrack(item, track));
    _recentSearchTracks.insert(0, track);
    if (_recentSearchTracks.length > 20) _recentSearchTracks.removeLast();
    searchHistoryRevision.value++;
    notifyListeners();
    await _persistHistory();
  }

  Future<void> removeSelectedSearchTrack(PlayerTrack track) async {
    _recentSearchTracks.removeWhere((item) => _sameTrack(item, track));
    searchHistoryRevision.value++;
    notifyListeners();
    await _persistHistory();
  }

  Future<void> _recordRecentlyPlayed(PlayerTrack track) async {
    _quickSkips.remove(trackTextKey(track));
    _recentlyPlayed.removeWhere(
      (item) => item.deezerId != null && item.deezerId == track.deezerId,
    );
    _recentlyPlayed.removeWhere(
      (item) =>
          item.deezerId == null &&
          item.title == track.title &&
          item.artist == track.artist,
    );
    _recentlyPlayed.insert(0, track);
    AccountLibrary.instance.save();
    final playKey = _trackKey(track);
    _playCounts[playKey] = (_playCounts[playKey] ?? 0) + 1;
    if (_recentlyPlayed.length > 20) _recentlyPlayed.removeLast();
    _refreshRecommendations();
    notifyListeners();
    await _persistHistory();
  }

  String exportBackup() {
    final settings = PlaybackSettings.instance;
    Map<String, dynamic> portable(PlayerTrack track) =>
        Map<String, dynamic>.from(_trackToJson(track))
          ..remove('localAudioPath')
          ..remove('localArtworkPath');
    return Backup(
      playlists: [
        for (final playlist in _playlists)
          if (playlist.id != downloadsPlaylistId &&
              playlist.id != offlinePlaylistId)
            <String, dynamic>{
              'id': playlist.id,
              'name': playlist.name,
              'isBookmarked': playlist.isBookmarked,
              if (playlist.author != null) 'author': playlist.author!,
              'tracks': playlist.tracks.map(portable).toList(),
            },
      ],
      artists: _favoriteArtists,
      excludedTags: _excludedTags.toList(),
      settings: <String, dynamic>{
        'quality': settings.quality.name,
        'dataSaver': settings.dataSaver,
        'fadeSeconds': settings.fadeSeconds,
        'autoOffline': settings.autoOffline,
      },
    ).encode(DateTime.now());
  }

  /// Adds what the backup holds and removes nothing. Returns how many tracks
  /// were added.
  Future<int> restoreBackup(String text) async {
    final backup = Backup.decode(text);
    var added = 0;
    final updated = [..._playlists];
    for (final item in backup.playlists) {
      final id = item['id'] as String;
      if (id == downloadsPlaylistId || id == offlinePlaylistId) continue;
      var index = updated.indexWhere((playlist) => playlist.id == id);
      if (index < 0) {
        updated.add(
          MusicPlaylist(
            id: id,
            name: item['name'] as String,
            isBookmarked: item['isBookmarked'] == true,
            author: item['author']?.toString(),
          ),
        );
        index = updated.length - 1;
      }
      final tracks = [...updated[index].tracks];
      for (final row in item['tracks'] as List) {
        if (row is! Map) continue;
        final track = _trackFromJson(<String, dynamic>{
          ...Map<String, dynamic>.from(row),
          'localAudioPath': null,
          'localArtworkPath': null,
        });
        if (track == null || tracks.any((old) => _sameTrack(old, track))) {
          continue;
        }
        tracks.add(track);
        added++;
      }
      updated[index] = updated[index].copyWith(tracks: tracks);
    }
    _playlists = updated;
    notifyListeners();
    await _persistPlaylists();

    await setFavoriteArtists([..._favoriteArtists, ...backup.artists]);
    await setExcludedTags({..._excludedTags, ...backup.excludedTags});
    final settings = PlaybackSettings.instance;
    final saved = backup.settings;
    for (final quality in AudioQuality.values) {
      if (quality.name == saved['quality']) await settings.setQuality(quality);
    }
    if (saved['dataSaver'] is bool) {
      await settings.setDataSaver(saved['dataSaver'] as bool);
    }
    if (saved['fadeSeconds'] is int) {
      await settings.setFadeSeconds(saved['fadeSeconds'] as int);
    }
    if (saved['autoOffline'] is bool) {
      await settings.setAutoOffline(saved['autoOffline'] as bool);
    }
    return added;
  }

  Map<String, Object?> _trackToJson(PlayerTrack track) => <String, Object?>{
    'title': track.title,
    'artist': track.artist,
    'album': track.album,
    'duration': track.duration.inSeconds,
    'imageUrl': track.imageUrl,
    'previewUrl': track.previewUrl,
    'deezerId': track.deezerId,
    'videoId': track.videoId,
    'deezerLink': track.deezerLink,
    'artistImageUrl': track.artistImageUrl,
    'deezerArtistId': track.deezerArtistId,
    'deezerAlbumId': track.deezerAlbumId,
    'albumTrackCount': track.albumTrackCount,
    'localAudioPath': track.localAudioPath,
    'localArtworkPath': track.localArtworkPath,
    'recommendationAffinity': track.recommendationAffinity,
  };

  PlayerTrack? _trackFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final title = (raw['title'] ?? '').toString();
    final artist = (raw['artist'] ?? '').toString();
    if (title.isEmpty || artist.isEmpty) return null;
    int? intValue(dynamic value) => value is num ? value.toInt() : null;
    return PlayerTrack(
      title: title,
      artist: artist,
      album: (raw['album'] ?? '').toString(),
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(seconds: intValue(raw['duration']) ?? 0),
      imageUrl: _largeCover(raw['imageUrl']?.toString()),
      previewUrl: raw['previewUrl']?.toString(),
      deezerId: intValue(raw['deezerId']),
      videoId: raw['videoId']?.toString(),
      deezerLink: raw['deezerLink']?.toString(),
      artistImageUrl: raw['artistImageUrl']?.toString(),
      deezerArtistId: intValue(raw['deezerArtistId']),
      deezerAlbumId: intValue(raw['deezerAlbumId']),
      albumTrackCount: intValue(raw['albumTrackCount']),
      localAudioPath: raw['localAudioPath']?.toString(),
      localArtworkPath: raw['localArtworkPath']?.toString(),
      recommendationAffinity: raw['recommendationAffinity'] is num
          ? (raw['recommendationAffinity'] as num)
                .toDouble()
                .clamp(0.0, 1.0)
                .toDouble()
          : 0,
    );
  }

  List<PlayerTrack> _readStoredTracks(String? encoded) {
    if (encoded == null || encoded.isEmpty) return <PlayerTrack>[];
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return <PlayerTrack>[];
      return decoded.map(_trackFromJson).whereType<PlayerTrack>().toList();
    } catch (_) {
      return <PlayerTrack>[];
    }
  }

  List<Map<String, dynamic>> _readStoredArtists(String? encoded) {
    if (encoded == null || encoded.isEmpty) return <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return <Map<String, dynamic>>[];
      return decoded
          .whereType<Map>()
          .map((item) {
            final name = (item['name'] ?? '').toString().trim();
            final id = item['id'];
            return <String, dynamic>{
              if (id is num) 'id': id.toInt(),
              'name': name,
              'opens': item['opens'] is int ? item['opens'] : 0,
              'picture': (item['picture'] ?? '').toString(),
            };
          })
          .where((item) => (item['name'] as String).isNotEmpty)
          .toList();
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  String _localOwner = '';
  String _localKey(String key, [String? uid]) =>
      '$key.owner.${uid ?? _localOwner}';
  static const _personalKeys = [
    _recentSearchesKey,
    _recentSearchTracksKey,
    _recentSearchArtistsKey,
    _excludedTagsKey,
    _dislikedKey,
    _playCountsKey,
    _recommendationCandidatesKey,
  ];

  Future<void> _migrateLocalHistory(LibraryStore store, String owner) async {
    if (store.getString('library.history.migrated') != null) return;
    for (final key in _personalKeys) {
      final value = store.getString(key);
      if (value == null) continue;
      final scoped = _localKey(key, owner);
      if (store.getString(scoped) == null) await store.setString(scoped, value);
      await store.setString(key, key == _playCountsKey ? '{}' : '[]');
    }
    await store.setString('library.history.migrated', '1');
  }

  Future<void> _eraseLocalHistory(LibraryStore store, String uid) async {
    if (uid == _localOwner) _playbackStore = null;
    for (final source in Catalog.values.where((s) => s.needsToken)) {
      await CatalogStreams(owner: uid).saveToken(source, null);
    }
    for (final key in ['playback.queue', 'playback.cursor']) {
      await store.setString(_localKey(key, uid), '{}');
    }
    for (final key in _personalKeys) {
      await store.setString(
        _localKey(key, uid),
        key == _playCountsKey ? '{}' : '[]',
      );
    }
  }

  void _loadLocalHistory(LibraryStore preferences, String owner) {
    if (_localOwner != owner && _initialized) {
      _savePosition();
      _transition.invalidate();
      _transition.stopTail();
      _audioRequest++;
      _queueGeneration++;
      _userIntent++;
      unawaited(_audioPlayer.stop().catchError((Object _) {}));
      _currentTrack = _emptyTrack;
      _selectedCatalog = null;
      _activeCatalogId = null;
      _streamProvider = null;
      _hasAudioSource = _isPlaying = _isResolvingTrack = false;
      _completionHandled = _countedSelection = false;
      _resumeAt = Duration.zero;
      _progress = 0;
      _queue.shuffled = false;
      _repeatMode = PlaybackRepeatMode.off;
      _playQueue = [];
      _queueContext = null;
      _manual.clear();
      _dismissed.clear();
      _provisional.clear();
      _replayPool.clear();
      _unavailable.clear();
    }
    _localOwner = owner;
    if (_initialized) _restoreQueue(preferences);
    _feedRequest++;
    _recommendationRefreshGeneration++;
    _quickSkips.clear();
    _recommendationCandidates
      ..clear()
      ..addAll(
        _readStoredTracks(
          preferences.getString(_localKey(_recommendationCandidatesKey)),
        ).take(120),
      );
    _previousTracks.clear();
    _cycleStart = 0;
    _uncountedMs = 0;
    _countedTrack = '';
    _recentSearchQueries
      ..clear()
      ..addAll(
        preferences.getStringList(_localKey(_recentSearchesKey)) ??
            const <String>[],
      );
    _recentSearchTracks
      ..clear()
      ..addAll(
        _readStoredTracks(
          preferences.getString(_localKey(_recentSearchTracksKey)),
        ),
      );
    _recentSearchedArtists
      ..clear()
      ..addAll(
        _readStoredArtists(
          preferences.getString(_localKey(_recentSearchArtistsKey)),
        ),
      );
    _hasLocalExclusions =
        preferences.getString(_localKey(_excludedTagsKey)) != null;
    _excludedTags
      ..clear()
      ..addAll(
        preferences.getStringList(_localKey(_excludedTagsKey)) ??
            const <String>[],
      );
    _disliked
      ..clear()
      ..addAll(
        preferences.getStringList(_localKey(_dislikedKey)) ?? const <String>[],
      );
    _playCounts.clear();
    final savedPlayCounts = preferences.getString(_localKey(_playCountsKey));
    if (savedPlayCounts != null) {
      try {
        final decodedCounts = jsonDecode(savedPlayCounts);
        if (decodedCounts is Map) {
          _playCounts
            ..clear()
            ..addEntries(
              decodedCounts.entries
                  .where((entry) => entry.key is String && entry.value is num)
                  .map(
                    (entry) => MapEntry(
                      entry.key as String,
                      (entry.value as num).toInt(),
                    ),
                  ),
            );
        }
      } catch (_) {
        _playCounts.clear();
      }
    }
    searchHistoryRevision.value++;
  }

  Future<void> _persistHistory() async {
    try {
      final preferences = await LibraryStore.getInstance();
      await preferences.setStringList(
        _localKey(_recentSearchesKey),
        _recentSearchQueries,
      );
      await preferences.setString(
        _localKey(_recentSearchArtistsKey),
        jsonEncode(_recentSearchedArtists),
      );
      await preferences.setStringList(_favoriteArtistsKey, _favoriteArtists);
      await preferences.setString(
        _localKey(_recentSearchTracksKey),
        jsonEncode(_recentSearchTracks.map(_trackToJson).toList()),
      );
      await preferences.saveTracks(
        _recentlyPlayedKey,
        _writer.tracks('history', _recentlyPlayed),
      );
      await preferences.setString(
        _localKey(_playCountsKey),
        jsonEncode(_playCounts),
      );
    } catch (_) {
      // Keep the in-memory history if local storage is unavailable.
    }
  }

  MusicPlaylist? playlistById(String id) {
    for (final playlist in _playlists) {
      if (playlist.id == id) return playlist;
    }
    return null;
  }

  Future<bool> updatePlaylistDetails(
    String playlistId, {
    String? name,
    String? coverPath,
    bool clearCoverPath = false,
  }) async {
    final index = _playlists.indexWhere(
      (playlist) => playlist.id == playlistId,
    );
    if (index < 0 || _playlists[index].isSystem) return false;

    final cleanName = name?.trim();
    if (cleanName != null && cleanName.isEmpty) {
      throw const FormatException('Название плейлиста не может быть пустым.');
    }
    if (cleanName != null &&
        _playlists.any(
          (playlist) =>
              playlist.id != playlistId &&
              !playlist.published &&
              playlist.name.toLowerCase() == cleanName.toLowerCase(),
        )) {
      throw const FormatException('Плейлист с таким названием уже существует.');
    }

    final updated = [..._playlists];
    updated[index] = updated[index].copyWith(
      name: cleanName,
      coverPath: coverPath,
      clearCoverPath: clearCoverPath,
    );
    _playlists = updated;
    notifyListeners();
    await _persistPlaylists();
    return true;
  }

  /// Moves a track to its exact final position without implicit reordering animations.
  Future<void> movePlaylistTrack(
    String playlistId,
    int fromIndex,
    int toIndex,
  ) async {
    final playlistIndex = _playlists.indexWhere(
      (playlist) => playlist.id == playlistId,
    );
    if (playlistIndex < 0) return;

    final tracks = _playlists[playlistIndex].tracks;
    if (fromIndex < 0 ||
        fromIndex >= tracks.length ||
        toIndex < 0 ||
        toIndex >= tracks.length ||
        fromIndex == toIndex) {
      return;
    }

    final moved = [...tracks];
    final track = moved.removeAt(fromIndex);
    moved.insert(toIndex, track);
    final updated = [..._playlists];
    updated[playlistIndex] = _playlists[playlistIndex].copyWith(tracks: moved);
    _playlists = updated;
    notifyListeners();
    await _persistPlaylists();
  }

  Future<void> reorderPlaylistTracks(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    final index = _playlists.indexWhere(
      (playlist) => playlist.id == playlistId,
    );
    if (index < 0) return;

    final currentTracks = _playlists[index].tracks;
    if (oldIndex < 0 ||
        oldIndex >= currentTracks.length ||
        newIndex < 0 ||
        newIndex > currentTracks.length) {
      return;
    }
    if (newIndex > oldIndex) newIndex--;
    if (newIndex == oldIndex ||
        newIndex < 0 ||
        newIndex >= currentTracks.length) {
      return;
    }

    final reorderedTracks = [...currentTracks];
    final movedTrack = reorderedTracks.removeAt(oldIndex);
    reorderedTracks.insert(newIndex, movedTrack);
    final updated = [..._playlists];
    updated[index] = _playlists[index].copyWith(tracks: reorderedTracks);
    _playlists = updated;
    notifyListeners();
    await _persistPlaylists();
  }

  bool _sameTrack(PlayerTrack first, PlayerTrack second) =>
      sameRecording(first, second);

  void _recordGlobalPlay(PlayerTrack track) {
    final deezerId = track.deezerId;
    if (deezerId == null || !FlowLyApiService.instance.isConfigured) return;

    final source = track.localAudioPath != null
        ? 'local_file'
        : _isFullTrackSource
        ? 'newpipe'
        : 'deezer_preview';
    final generation = ++_recommendationRefreshGeneration;

    // Event upload runs outside the playback pipeline. Refresh the server feed
    // after the event is accepted so its ranking can include this listening.
    unawaited(() async {
      try {
        await FlowLyApiService.instance.recordPlay(deezerId, source: source);
        if (generation != _recommendationRefreshGeneration) return;
        await Future.wait([
          _loadGlobalPopularTracks(),
          _loadRemoteRecommendations(),
        ]);
      } catch (_) {
        // Playback and local recommendations must not depend on analytics.
      }
    }());
  }

  Future<void> _loadGlobalPopularTracks() async {
    if (!FlowLyApiService.instance.isConfigured) return;
    try {
      final rows = await FlowLyApiService.instance.fetchPopularTracks(
        limit: 8,
        days: 30,
      );
      _globalPopularTracks = rows
          .map(_fromApiTrack)
          .whereType<PlayerTrack>()
          .toList(growable: false);
      notifyListeners();
    } catch (_) {
      // Preserve an empty state rather than showing Deezer's global chart.
    }
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    LibraryStore? preferences;
    try {
      preferences = await LibraryStore.getInstance();
      final owner = preferences.getString(AccountLibrary._owner) ?? '';
      await _migrateLocalHistory(preferences, owner);
      _loadLocalHistory(preferences, owner);
      _favoriteArtists
        ..clear()
        ..addAll(
          preferences.getStringList(_favoriteArtistsKey) ?? const <String>[],
        );
      _artistPool.select(_favoriteArtists);
      _artistPool.restore(
        _readStoredPool(preferences.getString(_artistPoolKey)),
      );
      unawaited(_refreshArtistPool());
      _recentlyPlayed
        ..clear()
        ..addAll(_readStoredTracks(preferences.getString(_recentlyPlayedKey)));
      final encoded = preferences.getString(_playlistStorageKey);
      if (encoded != null) {
        Object? decoded;
        try {
          decoded = jsonDecode(encoded);
        } catch (_) {
          // Preserve damaged user data before writing a clean playlist snapshot.
          await preferences.setString('$_playlistStorageKey.corrupt', encoded);
        }
        if (decoded is List) {
          final loaded = <MusicPlaylist>[];
          for (final item in decoded) {
            if (item is! Map) continue;
            final id = item['id'];
            final name = item['name'];
            if (id is! String || name is! String) continue;
            final coverPath = item['coverPath'];
            final tracks = <PlayerTrack>[];
            final savedTracks = item['tracks'];
            if (savedTracks is List) {
              for (final saved in savedTracks) {
                if (saved is! Map) continue;
                if (saved['title'] is! String || saved['artist'] is! String) {
                  continue;
                }
                final restored = _trackFromJson(saved);
                if (restored != null) tracks.add(restored);
              }
            }
            loaded.add(
              MusicPlaylist(
                id: id,
                name: id == downloadsPlaylistId
                    ? 'Скачанные'
                    : id == offlinePlaylistId
                    ? _offlineName
                    : id == favoritesPlaylistId
                    ? 'Избранное'
                    : name,
                tracks: tracks,
                isSystem:
                    item['isSystem'] == true ||
                    id == favoritesPlaylistId ||
                    id == downloadsPlaylistId ||
                    id == offlinePlaylistId,
                coverPath: coverPath is String ? coverPath : null,
                isBookmarked: item['isBookmarked'] == true,
                author: item['author']?.toString(),
              ),
            );
          }
          _playlists = loaded;
        }
      }
      _ensureSystemPlaylists();
      await _persistPlaylists(preferences: preferences);
    } catch (_) {
      // Catalog loading is independent from preferences or local-library errors.
      _ensureSystemPlaylists();
    }

    unawaited(_cacheExistingLibraryArtwork());
    try {
      await _prefetch.clean(await getTemporaryDirectory());
    } catch (_) {
      /* No writable cache on this platform. */
    }
    await _cleanupPartialDownloads();
    WidgetsBinding.instance.addObserver(this);
    unawaited(refreshDownloadAvailability());
    _refreshRecommendations();
    searchHistoryRevision.value++;
    notifyListeners();

    // Catalog discovery is deliberately non-blocking: the local library and
    // favorites are ready before the UI starts, even with no network.
    unawaited(_loadCatalog());
    unawaited(_loadGlobalPopularTracks());
    unawaited(_initializeRecommendationBackend());
  }

  void _mergeCatalogTracks(Iterable<PlayerTrack> incoming) {
    // Refresh the remote chart without discarding tracks already present in
    // the in-memory catalog (e.g. imported/local discovery candidates).
    final merged = <String, PlayerTrack>{};
    for (final track in [...catalog, ...incoming]) {
      final key =
          '${track.title.trim().toLowerCase()}|${track.artist.trim().toLowerCase()}';
      if (key != '|') merged.putIfAbsent(key, () => track);
    }
    catalog = merged.values.toList(growable: false);
  }

  Future<void> _loadCatalog() async {
    // The configured FlowLy API is the source of playable catalog IDs.
    // Its chart endpoint caches tracks before the client requests /stream.
    if (FlowLyApiService.instance.isConfigured) {
      try {
        final rows = await FlowLyApiService.instance.fetchPopularTracks(
          limit: 40,
        );
        final mapped = rows
            .map((item) => _fromApiTrack(item))
            .whereType<PlayerTrack>()
            .toList(growable: false);
        if (mapped.isEmpty) return;
        _mergeCatalogTracks(mapped);
        // Only before the first selection: a chart must never become autoplay.
        if (_playQueue.isEmpty && _currentTrack.title.isEmpty) {
          _playQueue = List<PlayerTrack>.from(catalog);
        }
        _refreshRecommendations();
        notifyListeners();
      } catch (_) {
        // Do not introduce uncached Deezer IDs when the backend is configured.
      }
      return;
    }

    try {
      final remoteTracks = await DeezerService.instance.fetchChart(limit: 40);
      if (remoteTracks.isEmpty) return;
      _mergeCatalogTracks(remoteTracks.map((item) => _fromDeezer(item)));
      _refreshRecommendations();
      notifyListeners();
    } catch (_) {
      // Cached candidates and the local library remain usable offline.
    }
  }

  void _libraryRestored() => notifyListeners();

  Future<void> _cleanupPartialDownloads() async {
    try {
      final root = await getApplicationSupportDirectory();
      final directory = Directory('${root.path}/FlowLy/downloads');
      if (!await directory.exists()) return;
      await for (final entity in directory.list()) {
        if (entity is File && entity.path.endsWith('.part')) {
          try {
            await entity.delete();
          } catch (_) {
            // A stale partial file must not block startup.
          }
        }
      }
    } catch (_) {
      // Storage cleanup is best-effort.
    }
  }

  Future<MusicPlaylist> createPlaylist(
    String name, {
    PlayerTrack? initialTrack,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw const FormatException('Название плейлиста не может быть пустым.');
    }
    final existing = _playlists.where(
      (playlist) =>
          !playlist.published &&
          playlist.name.toLowerCase() == cleanName.toLowerCase(),
    );
    if (existing.isNotEmpty) {
      final playlist = existing.first;
      if (initialTrack != null) {
        await addTrackToPlaylist(playlist.id, initialTrack);
      }
      return playlistById(playlist.id) ?? playlist;
    }
    final playlist = MusicPlaylist(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: cleanName,
      tracks: initialTrack == null ? const <PlayerTrack>[] : [initialTrack],
      isBookmarked: true,
    );
    _playlists = [..._playlists, playlist];
    notifyListeners();
    await _persistPlaylists();
    return playlist;
  }

  /// Removes a playlist the listener made; the app's own lists stay.
  Future<void> deletePlaylist(String playlistId) async {
    final playlist = playlistById(playlistId);
    if (playlist == null || playlist.isSystem) return;
    _playlists = [
      for (final item in _playlists)
        if (item.id != playlistId) item,
    ];
    notifyListeners();
    await _persistPlaylists();
  }

  /// Creates a playlist from a Deezer link or a pasted track list.
  Future<({String name, int added, List<String> missing})> importPlaylist(
    String input, {
    String name = '',
    void Function(int done, int total)? onProgress,
  }) async {
    var title = name.trim();
    final found = <PlayerTrack>[];
    final missing = <String>[];

    var playlistId = deezerPlaylistId(input);
    final short = deezerShortLink(input);
    if (playlistId == null && short != null) {
      playlistId = await _followShortLink(short);
      if (playlistId == null) {
        throw const FormatException(
          'Не удалось открыть короткую ссылку. Вставьте полную ссылку на плейлист.',
        );
      }
    }

    final youtubeId = youtubePlaylistId(input);
    if (playlistId != null) {
      final playlist = await DeezerService.instance.fetchPlaylist(playlistId);
      if (title.isEmpty) title = playlist.title;
      found.addAll(playlist.tracks.map(_fromDeezer));
    } else {
      final entries = youtubeId == null
          ? parseTrackList(input)
          : const <ImportEntry>[];
      if (youtubeId != null) {
        // YouTube's own metadata and upload: nothing to match, nothing lost.
        final playlist = await _fetchYoutubePlaylist(youtubeId);
        if (title.isEmpty) title = playlist.title;
        found.addAll(
          playlist.tracks.map(_fromYoutube).whereType<PlayerTrack>(),
        );
      } else if (entries.isEmpty) {
        throw const FormatException(
          'Нужна ссылка на плейлист Deezer или YouTube Music, CSV '
          'или строки «Артист - Название».',
        );
      }
      // A few at a time, so that the server is not flooded.
      for (var start = 0; start < entries.length; start += 4) {
        final batch = entries.skip(start).take(4).toList();
        final matches = await Future.wait(batch.map(_findImported));
        for (var i = 0; i < batch.length; i++) {
          final match = matches[i];
          if (match == null) {
            missing.add('${batch[i].artist} - ${batch[i].title}');
          } else {
            found.add(match);
          }
        }
        onProgress?.call(start + batch.length, entries.length);
      }
    }

    if (found.isEmpty) {
      throw const FormatException('Ни одного трека не найдено.');
    }
    if (title.isEmpty) title = 'Импорт';
    final playlist = await createPlaylist(title);
    var added = 0;
    for (final track in found) {
      if (await addTrackToPlaylist(playlist.id, track)) added++;
    }
    return (name: playlist.name, added: added, missing: missing);
  }

  bool isAlbumSaved(int albumId) =>
      _playlists.any((playlist) => playlist.id == 'saved_album_$albumId');

  Future<bool> toggleSavedAlbum({
    required int albumId,
    required String title,
    required Iterable<PlayerTrack> tracks,
  }) async {
    final id = 'saved_album_$albumId';
    final index = _playlists.indexWhere((playlist) => playlist.id == id);
    if (index >= 0) {
      _playlists = [..._playlists]..removeAt(index);
      notifyListeners();
      await _persistPlaylists();
      return false;
    }
    final savedTracks = tracks.toList(growable: false);
    if (savedTracks.isEmpty) return false;
    _playlists = [
      ..._playlists,
      MusicPlaylist(id: id, name: title, tracks: savedTracks),
    ];
    notifyListeners();
    await _persistPlaylists();
    return true;
  }

  Future<bool> addTrackToPlaylist(String playlistId, PlayerTrack track) async {
    final index = _playlists.indexWhere(
      (playlist) => playlist.id == playlistId,
    );
    if (index < 0) return false;
    final playlist = _playlists[index];
    if (playlist.tracks.any((item) => _sameTrack(item, track))) return false;
    // Сначала меняем состояние (без await), чтобы «сердце» переключалось сразу
    // и параллельные нажатия не затирали друг друга старым снимком плейлиста.
    final updated = [..._playlists];
    updated[index] = playlist.copyWith(tracks: [...playlist.tracks, track]);
    _playlists = updated;
    if (playlistId == favoritesPlaylistId) _undoDislikes([track]);
    if (track.deezerId != null) {
      if (playlistId == favoritesPlaylistId) {
        unawaited(
          FlowLyApiService.instance.recordEvent(
            deezerId: track.deezerId!,
            eventType: 'like',
          ),
        );
      } else if (playlistId != downloadsPlaylistId &&
          playlistId != offlinePlaylistId) {
        unawaited(
          FlowLyApiService.instance.recordEvent(
            deezerId: track.deezerId!,
            eventType: 'playlist_add',
          ),
        );
      }
    }
    if (playlistId == favoritesPlaylistId) _refreshRecommendations();
    notifyListeners();
    await _persistPlaylists();
    if (playlistId == favoritesPlaylistId) {
      unawaited(
        _cacheLibraryArtwork({
          playlistId: [track],
        }),
      );
    }
    return true;
  }

  Future<int> addTracksToPlaylist(
    String playlistId,
    Iterable<PlayerTrack> tracks,
  ) async {
    final index = _playlists.indexWhere(
      (playlist) => playlist.id == playlistId,
    );
    if (index < 0) return 0;

    final playlist = _playlists[index];
    final updatedTracks = [...playlist.tracks];
    final addedTracks = <PlayerTrack>[];
    var addedCount = 0;
    for (final originalTrack in tracks) {
      if (updatedTracks.any((item) => _sameTrack(item, originalTrack))) {
        continue;
      }
      updatedTracks.add(originalTrack);
      addedTracks.add(originalTrack);
      addedCount++;
    }
    if (addedCount == 0) return 0;

    final updatedPlaylists = [..._playlists];
    updatedPlaylists[index] = playlist.copyWith(tracks: updatedTracks);
    _playlists = updatedPlaylists;
    if (playlistId == favoritesPlaylistId) {
      _undoDislikes(addedTracks);
      _refreshRecommendations();
    }
    if (playlistId != downloadsPlaylistId && playlistId != offlinePlaylistId) {
      for (final track in addedTracks) {
        if (track.deezerId == null) continue;
        unawaited(
          FlowLyApiService.instance.recordEvent(
            deezerId: track.deezerId!,
            eventType: playlistId == favoritesPlaylistId
                ? 'like'
                : 'playlist_add',
          ),
        );
      }
    }
    notifyListeners();
    await _persistPlaylists();
    if (playlistId == favoritesPlaylistId) {
      unawaited(_cacheLibraryArtwork({playlistId: addedTracks}));
    }
    return addedCount;
  }

  Future<bool> removeTrackFromPlaylist(
    String playlistId,
    PlayerTrack track,
  ) async {
    final index = _playlists.indexWhere(
      (playlist) => playlist.id == playlistId,
    );
    if (index < 0) return false;
    final playlist = _playlists[index];
    if (!playlist.tracks.any((item) => _sameTrack(item, track))) return false;
    final removed = playlist.tracks.firstWhere(
      (item) => _sameTrack(item, track),
    );
    final updated = [..._playlists];
    updated[index] = playlist.copyWith(
      tracks: playlist.tracks.where((item) => !_sameTrack(item, track)),
    );
    _playlists = updated;
    if (playlistId == favoritesPlaylistId) {
      _refreshRecommendations();
      if (track.deezerId != null) {
        unawaited(
          FlowLyApiService.instance.recordEvent(
            deezerId: track.deezerId!,
            eventType: 'unlike',
          ),
        );
      }
    }
    // The same file can be listed in both download playlists.
    if ((playlistId == downloadsPlaylistId ||
            playlistId == offlinePlaylistId) &&
        removed.localAudioPath != null &&
        !savedTracks.any(
          (item) => item.localAudioPath == removed.localAudioPath,
        )) {
      try {
        await TrackFolder.remove(removed.localAudioPath!);
        _readablePaths.remove(removed.localAudioPath);
      } catch (_) {
        // Keep the reference for a retry without undoing concurrent edits.
        final current = playlistById(playlistId);
        if (current != null &&
            !current.tracks.any((item) => _sameTrack(item, removed))) {
          _playlists = [
            for (final item in _playlists)
              if (item.id == playlistId)
                item.copyWith(tracks: [...item.tracks, removed])
              else
                item,
          ];
          notifyListeners();
          await _persistPlaylists();
        }
        return false;
      }
    }
    notifyListeners();
    await _persistPlaylists();
    return true;
  }

  Duration get position => _hasAudioSource ? _audioPlayer.position : _resumeAt;

  Duration _countedPosition = Duration.zero;
  String _countedTrack = '';
  int _uncountedMs = 0;
  final Map<int, List<String>> _albumGenres = {};

  /// Adds the played time to the musical profile; seeks are not counted.
  void _countListening(Duration position) {
    final track = _currentTrack;
    final key = '${track.artist}|${track.title}';
    final step = (position - _countedPosition).inMilliseconds;
    final sameTrack = key == _countedTrack;
    _countedPosition = position;
    _countedTrack = key;
    if (!sameTrack || !_isPlaying || step <= 0 || step > 2000) return;
    _uncountedMs += step;
    if (_uncountedMs < 5000) return;
    final seconds = _uncountedMs ~/ 1000;
    _uncountedMs -= seconds * 1000;
    unawaited(_recordListening(track, seconds));
  }

  Future<void> _recordListening(PlayerTrack track, int seconds) async {
    final generation = AccountLibrary.instance._generation;
    var genres = [for (final tag in _currentTrackTags.take(2)) tag.name];
    final albumId = track.deezerAlbumId;
    if (genres.isEmpty && albumId != null) {
      try {
        genres = _albumGenres[albumId] ??= await DeezerService.instance
            .fetchAlbumGenres(albumId);
      } catch (_) {
        // The time is counted without a genre.
      }
    }
    if (generation != AccountLibrary.instance._generation) return;
    await ListeningStats.instance.add(
      listened: seconds,
      artist: primaryArtist(track.artist),
      track: '${track.artist} - ${track.title}',
      genres: genres,
    );
  }

  PlayerTrack trackFromDeezer(DeezerTrackData data) => _fromDeezer(data);

  void _prefetchLyrics(PlayerTrack track) {
    // A downloaded track keeps its text for listening without a network.
    if (_downloadedTracks.any((item) => _sameTrack(item, track))) {
      unawaited(_keepLyrics(track));
      return;
    }
    unawaited(
      LrclibService.instance
          .fetch(
            deezerId: track.deezerId,
            title: track.title,
            artist: track.artist,
            album: track.album,
            duration: track.duration,
          )
          .catchError((Object _) => null),
    );
  }

  Future<void> _keepLyrics(PlayerTrack track) => LrclibService.instance.keep(
    deezerId: track.deezerId,
    title: track.title,
    artist: track.artist,
    album: track.album,
    duration: track.duration,
  );

  /// Starts a new queue. Pass [queue] when the track belongs to an ordered
  /// list such as an album or playlist, so the following tracks play next.
  Future<void> playTrack(PlayerTrack track, {List<PlayerTrack>? queue}) async {
    // Choosing a track by hand always gives it another chance.
    _unavailable.remove(trackTextKey(track));
    // A track chosen by hand stays selected even if it fails to load.
    await _playTrack(track, preserveQueue: false, context: queue);
  }

  /// Switching the source of the current song must not toggle pause or
  /// discard the rest of its queue. A null choice restores automatic mode.
  Future<void> playFromCatalog(PlayerTrack track, Catalog? source) async {
    final same = _sameTrack(track, _currentTrack);
    _unavailable.remove(trackTextKey(track));
    await _playTrack(
      track,
      preserveQueue: same,
      recordHistory: !same,
      changeSource: true,
      source: source,
    );
  }

  Future<void> _playTrack(
    PlayerTrack track, {
    required bool preserveQueue,
    bool recordHistory = true,
    List<PlayerTrack>? context,
    bool changeSource = false,
    Catalog? source,
  }) async {
    if (!changeSource && _sameTrack(track, _currentTrack)) {
      await togglePlay();
      return;
    }
    _userIntent++;
    final request = ++_audioRequest;
    // Keep the media session in its active state while a replacement stream is
    // resolved. Otherwise Android may demote/kill the service between tracks.
    _isResolvingTrack = true;
    notifyListeners();
    try {
      await _audioPlayer.pause();
    } catch (_) {}
    if (request != _audioRequest) return;
    if (recordHistory && _currentTrack.title.isNotEmpty) {
      _previousTracks.add(_currentTrack);
      if (_previousTracks.length > 100) {
        _previousTracks.removeAt(0);
        if (_cycleStart > 0) _cycleStart--;
      }
    }
    _countedSelection = false;
    _currentTrack = track;
    _selectedCatalog = source;
    _activeCatalogId = null;
    _resumeAt = Duration.zero;
    _prefetchLyrics(track);
    _currentTrackTags = const <LastFmTag>[];
    _lastFmSimilarTracks = const <LastFmTrack>[];
    if (preserveQueue) {
      final selectedIndex = _playQueue.indexWhere(
        (item) => _sameTrack(item, track),
      );
      _playQueue = selectedIndex < 0
          ? [track]
          : _playQueue.sublist(selectedIndex);
    } else {
      _queueGeneration++;
      _replayPool.clear();
      _unavailable.clear();
      _provisional.clear();
      _manual.clear();
      _dismissed.clear();
      _cycleStart = _previousTracks.length;
      _queueContext = context == null ? null : List<PlayerTrack>.of(context);
      final start =
          context?.indexWhere((item) => _sameTrack(item, track)) ?? -1;
      _playQueue = [
        track,
        if (start >= 0)
          ...uniqueTracks(context!.sublist(start + 1), exclude: [track]),
      ];
      if (isShuffled) _playQueue = _queue.arrange(_playQueue, 0);
      if (_playQueue.length == 1) _seedQueue(track);
    }
    _progress = 0;
    _isPlaying = false;
    _hasAudioSource = false;
    _isFullTrackSource = false;
    _playbackError = null;
    _saveQueue();
    notifyListeners();
    if (request != _audioRequest) return;
    // Queue discovery must not wait for potentially slow stream resolution.
    _ensureUpcoming();
    unawaited(_loadLastFmMetadata(track));
    await _startTrackPlayback(track);
  }

  int get _upcomingCount {
    final index = currentQueueIndex;
    return index < 0 ? 0 : _playQueue.length - index - 1;
  }

  PlayerTrack? get _nextInQueue =>
      _upcomingCount > 0 ? _playQueue[currentQueueIndex + 1] : null;

  /// Everything repeat-all loops over.
  List<PlayerTrack> get _repeatCycle {
    final context = _queueContext;
    if (context != null) return context;
    final start = _cycleStart.clamp(0, _previousTracks.length).toInt();
    return uniqueTracks([..._previousTracks.sublist(start), ..._playQueue]);
  }

  void _ensureUpcoming() {
    if (_repeatMode == PlaybackRepeatMode.all && _repeatCycle.length > 1) {
      return;
    }
    if (_confirmedUpcoming < _minUpcoming) unawaited(_refillQueue());
  }

  int get _confirmedUpcoming {
    final index = currentQueueIndex;
    if (index < 0) return 0;
    return _playQueue
        .skip(index + 1)
        .where((item) => !_provisional.contains(trackTextKey(item)))
        .length;
  }

  /// Fills the queue at once from what the phone already knows, so that Next
  /// works while the radio is still loading.
  void _seedQueue(PlayerTrack seed) {
    final List<PlayerTrack> known;
    if (debugRadioSources != null) {
      known = debugInstantTracks ?? const <PlayerTrack>[];
    } else {
      known = [
        ..._artistPool.tracks,
        ..._recommendations,
        ..._artistPool.related,
        ..._recommendationCandidates,
        ...?playlistById(favoritesPlaylistId)?.tracks,
      ];
    }
    final artist = primaryArtist(seed.artist);
    final ordered = uniqueTracks(
      known.where(_isRecommendable),
      exclude: [seed, ..._previousTracks, ..._recentlyPlayed.take(20)],
    );
    final picked = [
      ...ordered.where((item) => creditsArtist(item.artist, artist)).take(3),
      ...ordered.where((item) => !creditsArtist(item.artist, artist)),
    ].take(_instantCount).toList();
    _provisional.addAll(picked.map(trackTextKey));
    _playQueue = [..._playQueue, ...picked];
  }

  /// Extends the current queue. Only one refill runs per queue at a time.
  Future<void> _refillQueue() {
    final running = _refill;
    if (running != null && _refillGeneration == _queueGeneration) {
      return running;
    }
    _refillGeneration = _queueGeneration;
    final refill = _runRefill(_queueGeneration, _currentTrack);
    _refill = refill;
    unawaited(
      refill.whenComplete(() {
        if (identical(_refill, refill)) _refill = null;
      }),
    );
    return refill;
  }

  Future<void> _runRefill(int generation, PlayerTrack seed) async {
    try {
      await collectRadio(
        sources: debugRadioSources?.call(seed) ?? _radioSources(seed),
        onBatch: (batch) {
          if (generation == _queueGeneration) _appendRecommendations(batch);
        },
        isSatisfied: () =>
            generation != _queueGeneration ||
            _confirmedUpcoming >= _enoughUpcoming,
        // The phone's own radio starts almost together with the server's.
        headStart: const Duration(milliseconds: 500),
      );
      if (generation != _queueGeneration || _upcomingCount > 0) return;
      // Every remote source came back empty: try locally cached metadata, then
      // allow tracks that were heard a while ago rather than going silent.
      _appendRecommendations(
        MusicRecommendationEngine.recommend(
          history: [seed],
          favorites:
              playlistById(favoritesPlaylistId)?.tracks ??
              const <PlayerTrack>[],
          candidates: [..._recommendationCandidates, ...catalog],
        ),
      );
      if (_upcomingCount == 0 && _replayPool.isNotEmpty) {
        _appendToQueue(uniqueTracks(_replayPool, exclude: _playQueue));
      }
    } catch (_) {
      // Recommendations are optional; playback of the current track continues.
    }
  }

  void _appendRecommendations(List<PlayerTrack> batch) {
    final heard = [..._previousTracks, ..._recentlyPlayed];
    final allowed = batch
        .where(
          (item) =>
              _isRecommendable(item) &&
              !_dismissed.contains(trackTextKey(item)),
        )
        .toList(growable: false);
    // Real recommendations replace the stand-ins that have not started yet.
    final index = currentQueueIndex;
    final kept = [
      for (var i = 0; i < _playQueue.length; i++)
        if (i <= index || !_provisional.contains(trackTextKey(_playQueue[i])))
          _playQueue[i],
    ];
    final fresh = uniqueTracks(
      allowed,
      exclude: [_currentTrack, ...kept, ...heard],
    );
    if (fresh.isNotEmpty) {
      _playQueue = kept;
      _provisional.clear();
    }
    final justPlayed = _previousTracks.reversed.take(10).toList();
    _replayPool.addAll(
      uniqueTracks(
        allowed,
        exclude: [_currentTrack, ..._playQueue, ...justPlayed, ..._replayPool],
      ),
    );
    if (fresh.isEmpty) return;
    _recommendationCandidates.addAll(
      uniqueTracks(fresh, exclude: _recommendationCandidates),
    );
    if (_recommendationCandidates.length > 120) {
      _recommendationCandidates.removeRange(
        0,
        _recommendationCandidates.length - 120,
      );
    }
    _appendToQueue(
      weaveFavorites(
        upcoming: index < 0 ? [_currentTrack] : _playQueue.sublist(index),
        fresh: fresh,
        favorites: uniqueTracks(
          _artistPool.tracks.where(_isRecommendable),
          exclude: [_currentTrack, ..._playQueue, ...heard],
        ),
        names: _favoriteArtists,
        seedArtist: _currentTrack.artist,
      ),
    );
    _refreshRecommendations();
    unawaited(_cacheRecommendationCandidates());
  }

  void _appendToQueue(List<PlayerTrack> tracks) {
    if (tracks.isEmpty) return;
    final hadNext = _upcomingCount > 0;
    _playQueue = [..._playQueue, ...tracks];
    _saveQueue();
    final grew = _queueGrew;
    _queueGrew = null;
    grew?.complete();
    if (!hadNext) {
      final next = _nextInQueue;
      if (next != null) _prefetchLyrics(next);
      unawaited(_prefetchNextTrack());
    }
    notifyListeners();
  }

  RadioSources _radioSources(PlayerTrack seed) {
    final id = seed.deezerId;
    final artistId = seed.deezerArtistId;
    if (FlowLyApiService.instance.isConfigured) {
      return RadioSources(
        primary: id == null ? null : () => _apiRadio(id),
        fallbacks: [
          // The phone can often reach Deezer when the server cannot.
          if (id != null) () => _deezerTrackRadio(id),
          // Search results are cached by the API, so they are always playable.
          () => _artistMix(seed),
        ],
      );
    }
    return RadioSources(
      primary: artistId == null ? null : () => _relatedArtistTracks(artistId),
      fallbacks: [if (id != null) () => _deezerTrackRadio(id)],
    );
  }

  Future<List<PlayerTrack>> _deezerTrackRadio(int id) async {
    final rows = await DeezerService.instance
        .fetchTrackRadio(id, limit: 25)
        .timeout(const Duration(seconds: 12));
    return rows
        .asMap()
        .entries
        .map(
          (entry) => _fromDeezer(
            entry.value,
            recommendationAffinity: (1 - entry.key / rows.length)
                .clamp(0.0, 1.0)
                .toDouble(),
          ),
        )
        .toList(growable: false);
  }

  Future<List<PlayerTrack>> _apiRadio(int id) async {
    final rows = await FlowLyApiService.instance.fetchRadio(id, limit: 25);
    return rows
        .asMap()
        .entries
        .map(
          (entry) => _fromApiTrack(
            entry.value,
            recommendationAffinity: (1 - entry.key / rows.length)
                .clamp(0.0, 1.0)
                .toDouble(),
          ),
        )
        .whereType<PlayerTrack>()
        .toList(growable: false);
  }

  /// Fallback when track radio is empty or unavailable: songs by similar
  /// artists mixed with other songs by the current one.
  Future<List<PlayerTrack>> _artistMix(PlayerTrack seed) async {
    final artist = primaryArtist(seed.artist);

    Future<List<PlayerTrack>> tracksBy(String name, int count) async {
      try {
        final rows = await FlowLyApiService.instance.searchTracks(name);
        final found = rows.map(_fromApiTrack).whereType<PlayerTrack>().toList();
        final matching = found
            .where((track) => artistMatches(track.artist, name))
            .take(count)
            .toList();
        // Names can differ by alphabet; the top hits are still the best guess.
        return matching.isEmpty ? found.take(2).toList() : matching;
      } catch (_) {
        return const <PlayerTrack>[];
      }
    }

    Future<List<String>> similarArtists() async {
      try {
        var artistId = seed.deezerArtistId;
        if (artistId == null) {
          final found = await DeezerService.instance.searchArtists(
            artist,
            limit: 5,
          );
          for (final item in found) {
            if (item['id'] is num &&
                artistMatches((item['name'] ?? '').toString(), artist)) {
              artistId = (item['id'] as num).toInt();
              break;
            }
          }
        }
        if (artistId == null) return const <String>[];
        final related = await DeezerService.instance.fetchRelatedArtists(
          artistId,
          limit: 8,
        );
        return related
            .map((item) => (item['name'] ?? '').toString())
            .where((name) => name.isNotEmpty)
            .take(4)
            .toList();
      } catch (_) {
        return const <String>[];
      }
    }

    final sameArtist = tracksBy(artist, 10);
    final similar = await Future.wait(
      (await similarArtists()).map((name) => tracksBy(name, 4)),
    );
    return interleaveTracks([...similar, await sameArtist]);
  }

  /// Used without the FlowLy API: top tracks of the closest related artist.
  Future<List<PlayerTrack>> _relatedArtistTracks(int artistId) async {
    final artists = await DeezerService.instance
        .fetchRelatedArtists(artistId, limit: 12)
        .timeout(const Duration(seconds: 12));
    for (final artist in artists) {
      final similarId = artist['id'];
      if (similarId is! num) continue;
      final top = await DeezerService.instance
          .fetchArtistTracks(similarId.toInt(), limit: 50)
          .timeout(const Duration(seconds: 12));
      return top
          .asMap()
          .entries
          .map(
            (entry) => _fromDeezer(
              entry.value,
              recommendationAffinity: (1 - entry.key / top.length)
                  .clamp(0.0, 1.0)
                  .toDouble(),
            ),
          )
          .toList(growable: false);
    }
    return const <PlayerTrack>[];
  }

  Future<void> _loadLastFmMetadata(PlayerTrack track) async {
    if (!LastFmService.instance.isConfigured) return;
    try {
      final results = await Future.wait([
        LastFmService.instance.trackTags(
          track.artist,
          track.title,
          deezerId: track.deezerId,
        ),
        LastFmService.instance.similarTracks(
          track.artist,
          track.title,
          deezerId: track.deezerId,
        ),
      ]);
      if (!_sameTrack(_currentTrack, track)) return;
      _currentTrackTags = results[0] as List<LastFmTag>;
      _lastFmSimilarTracks = results[1] as List<LastFmTrack>;
      notifyListeners();
    } catch (_) {
      // Last.fm metadata is optional; playback must remain unaffected.
    }
  }

  PlayerTrack _fromDeezer(
    DeezerTrackData item, {
    double recommendationAffinity = 0,
  }) => PlayerTrack(
    title: item.title,
    artist: item.artist,
    album: item.album,
    color: const Color(0xFF343943),
    icon: Icons.music_note_rounded,
    duration: Duration(seconds: item.durationSeconds),
    imageUrl: item.albumCoverUrl.isEmpty ? null : item.albumCoverUrl,
    deezerId: item.id,
    videoId: item.videoId,
    previewUrl: item.previewUrl.isEmpty ? null : item.previewUrl,
    deezerLink: item.link,
    artistImageUrl: item.artistImageUrl.isEmpty ? null : item.artistImageUrl,
    deezerArtistId: item.artistId,
    deezerAlbumId: item.albumId,
    albumTrackCount: item.albumTrackCount,
    recommendationAffinity: recommendationAffinity,
  );

  PlayerTrack? _fromApiTrack(
    Map<String, dynamic> item, {
    double recommendationAffinity = 0,
  }) {
    final artist = item['artist'] is Map
        ? item['artist'] as Map
        : const <String, dynamic>{};
    final album = item['album'] is Map
        ? item['album'] as Map
        : const <String, dynamic>{};
    final id = item['id'];
    final title = (item['title'] ?? '').toString().trim();
    final artistName = (artist['name'] ?? '').toString().trim();
    if (id is! num || title.isEmpty || artistName.isEmpty) return null;
    final duration = item['duration'];
    final cover =
        (album['cover_xl'] ?? album['cover_big'] ?? album['cover_medium'] ?? '')
            .toString();
    final artistImage = (artist['picture_xl'] ?? artist['picture_big'] ?? '')
        .toString();
    final preview = (item['preview'] ?? '').toString();
    return PlayerTrack(
      title: title,
      artist: artistName,
      album: (album['title'] ?? '').toString(),
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(seconds: duration is num ? duration.toInt() : 0),
      imageUrl: cover.isEmpty ? null : highResCover(cover),
      previewUrl: preview.isEmpty ? null : preview,
      deezerId: id.toInt(),
      videoId: DeezerTrackData.catalogVideoId(item['videoId']),
      deezerLink: item['link']?.toString(),
      artistImageUrl: artistImage.isEmpty ? null : artistImage,
      deezerArtistId: artist['id'] is num
          ? (artist['id'] as num).toInt()
          : null,
      deezerAlbumId: album['id'] is num ? (album['id'] as num).toInt() : null,
      albumTrackCount: album['nb_tracks'] is num
          ? (album['nb_tracks'] as num).toInt()
          : null,
      recommendationAffinity: recommendationAffinity,
    );
  }

  Future<void> _initializeRecommendationBackend() async {
    if (!FlowLyApiService.instance.isConfigured) return;
    try {
      await FlowLyApiService.instance.initializeAnonymous();
      // Upload the event backlog separately; it must not sit in front of the
      // first recommendations request during startup.
      unawaited(
        FlowLyApiService.instance.flushEvents().catchError((Object _) {}),
      );
      await _loadRemoteRecommendations();
    } catch (_) {
      // Local and provider-radio recommendations remain available offline.
    }
  }

  Future<void> _loadRemoteRecommendations() async {
    if (!FlowLyApiService.instance.isConfigured) return;
    final request = ++_feedRequest;
    final uid = FlowLyFirebase.auth?.currentUser?.uid;
    bool stale() =>
        request != _feedRequest || uid != FlowLyFirebase.auth?.currentUser?.uid;

    var rows = <Map<String, dynamic>>[];
    try {
      rows = await FlowLyApiService.instance
          .fetchRecommendationFeed(limit: 40)
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      // A failed personal feed must not suppress the discovery fallback.
    }

    if (stale()) return;
    // New/anonymous profiles may have no personal feed yet. Also use this
    // endpoint when the personalized route is unavailable, not only on [].
    if (rows.isEmpty) {
      try {
        rows = await FlowLyApiService.instance
            .fetchDiscoverFeed(limit: 40)
            .timeout(const Duration(seconds: 20));
      } catch (_) {
        // Local provider-radio candidates remain available.
      }
    }
    if (rows.isEmpty || stale()) return;

    final mapped = rows
        .asMap()
        .entries
        .map(
          (entry) => _fromApiTrack(
            entry.value,
            recommendationAffinity: (1 - entry.key / rows.length)
                .clamp(0.0, 1.0)
                .toDouble(),
          ),
        )
        .whereType<PlayerTrack>()
        .toList(growable: false);
    if (mapped.isEmpty) return;
    _recommendationCandidates
      ..clear()
      ..addAll(mapped.take(120));
    _refreshRecommendations();
    notifyListeners();
    unawaited(_cacheRecommendationCandidates());
  }

  Future<void> _playNextFromQueue({bool automatic = false}) async {
    if (_currentTrack.title.isEmpty) return;
    var next = _nextInQueue;

    // Repeat-all wraps the existing queue instead of requesting more radio.
    if (next == null && _repeatMode == PlaybackRepeatMode.all) {
      final cycle = _repeatCycle
          .where((item) => !_unavailable.contains(trackTextKey(item)))
          .toList();
      if (cycle.length > 1) {
        _playQueue = List<PlayerTrack>.of(cycle);
        if (_sameTrack(cycle.first, _currentTrack)) {
          await _restartCurrent();
          return;
        }
        _cycleStart = _previousTracks.length + 1;
        if (!automatic) _recordManualSkip();
        await _playTrack(cycle.first, preserveQueue: true);
        return;
      }
    }

    if (next == null) {
      next = await _waitForNext();
      if (next == null) return;
    }

    // A track that never started does not belong in the history.
    final target = next;
    if (!automatic) _recordManualSkip();
    await _playTrack(target, preserveQueue: true);
    await _skipUnavailable(target);
  }

  /// Everything saved on the phone: chosen by hand or stocked for offline.
  List<PlayerTrack> get savedTracks => [
    ...?playlistById(downloadsPlaylistId)?.tracks,
    ...?playlistById(offlinePlaylistId)?.tracks,
  ];

  List<PlayerTrack> get _downloadedTracks => [
    for (final item in savedTracks)
      if (_isAvailableDownload(item)) item,
  ];

  Future<void> removeDownload(PlayerTrack track) async {
    for (final id in [downloadsPlaylistId, offlinePlaylistId]) {
      if (playlistById(id)?.tracks.any((item) => _sameTrack(item, track)) ==
              true &&
          !await removeTrackFromPlaylist(id, track)) {
        throw const TrackFolderException();
      }
    }
  }

  /// Without a network the queue continues with downloaded tracks.
  Future<void> _playDownloadedInstead(PlayerTrack failed) async {
    var offline = uniqueTracks(
      _downloadedTracks,
      exclude: [failed, ..._previousTracks.reversed.take(20)],
    );
    if (offline.isEmpty) {
      offline = uniqueTracks(_downloadedTracks, exclude: [failed]);
    }
    if (offline.isEmpty) return;
    _playQueue = [
      offline.first,
      ...uniqueTracks(
        [..._playQueue, ...offline.skip(1)],
        exclude: [failed, offline.first],
      ),
    ];
    await _playTrack(offline.first, preserveQueue: true, recordHistory: false);
  }

  /// Moves on while no source can play [track]. Offline errors stop here, so
  /// that the queue is not thrown away.
  Future<void> _skipUnavailable(PlayerTrack track) async {
    // With no stream source at all, the fault is not in the track.
    if (debugStartPlayback == null && !FlowLyApiService.instance.isConfigured) {
      return;
    }
    var failed = track;
    for (var skipped = 0; skipped < _maxSkips; skipped++) {
      final error = _playbackError;
      if (!_sameTrack(_currentTrack, failed) ||
          _hasAudioSource ||
          _isResolvingTrack ||
          error == null) {
        return;
      }
      final failure = _playbackFailure ?? error;
      if (isTemporaryHttpError(failure)) return;
      if (isNetworkError(failure)) {
        await _playDownloadedInstead(failed);
        return;
      }
      _unavailable.add(trackTextKey(failed));
      _playQueue = [
        for (final item in _playQueue)
          if (_sameTrack(item, failed) ||
              !_unavailable.contains(trackTextKey(item)))
            item,
      ];
      final next = _nextInQueue ?? await _waitForNext();
      if (next == null) return;
      await _playTrack(next, preserveQueue: true, recordHistory: false);
      failed = next;
    }
  }

  /// Waits for recommendations at the end of the queue, retrying after
  /// temporary errors. Returns null if the user acted or nothing was found.
  Future<PlayerTrack?> _waitForNext() async {
    final intent = _userIntent;
    if (_waitingIntent == intent) return null;
    _waitingIntent = intent;
    if (!_isPlaying) {
      _isResolvingTrack = true;
      notifyListeners();
    }
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        if (attempt > 0) await Future<void>.delayed(retryDelay * attempt);
        if (intent != _userIntent) return null;
        if (_nextInQueue == null) {
          final grew = (_queueGrew ??= Completer<void>()).future;
          await Future.any<void>([_refillQueue(), grew]);
        }
        if (intent != _userIntent) return null;
        final next = _nextInQueue;
        if (next != null) return next;
      }
      if (!_isPlaying) {
        _isResolvingTrack = false;
        _progress = 1;
        _playbackError =
            'Не удалось подобрать следующий трек. Нажмите «Вперёд», чтобы повторить.';
        notifyListeners();
      }
      return null;
    } finally {
      if (_waitingIntent == intent) _waitingIntent = -1;
    }
  }

  String _downloadKey(PlayerTrack track) {
    if (track.deezerId != null) return 'd${track.deezerId}';
    if (track.videoId != null) return 'v${Uri.encodeComponent(track.videoId!)}';
    return '${track.title}|${track.artist}';
  }

  bool isDownloadInProgress(PlayerTrack track) =>
      _activeDownloads.containsKey(_downloadKey(track));

  final _readablePaths = <String>{};
  int _availabilityRevision = 0;

  bool _isAvailableDownload(PlayerTrack item) =>
      _readablePaths.contains(item.localAudioPath);

  /// Check storage off the UI thread, once per path, including Android grants.
  Future<void> refreshDownloadAvailability() async {
    final revision = ++_availabilityRevision;
    var changed = false;
    final paths = savedTracks
        .map((item) => item.localAudioPath)
        .whereType<String>()
        .toSet();
    for (final path in paths) {
      final available = await TrackFolder.readable(path);
      if (revision != _availabilityRevision) return;
      if (available ? _readablePaths.add(path) : _readablePaths.remove(path)) {
        changed = true;
      }
    }
    if (changed) {
      downloadRevision.value++;
      notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _savePosition();
    if (state == AppLifecycleState.resumed) {
      unawaited(refreshDownloadAvailability());
    }
  }

  bool allDownloaded(List<PlayerTrack> tracks) {
    final saved = _downloadedTracks;
    return tracks.isNotEmpty &&
        tracks.every((track) => saved.any((item) => _sameTrack(item, track)));
  }

  bool hasDownload(PlayerTrack track) => savedTracks.any((item) {
    if (!_sameTrack(item, track) || !_isAvailableDownload(item)) return false;
    final path = item.localAudioPath!;
    if (TrackFolder.isDocument(path)) return true;
    final stat = File(path).statSync();
    if (stat.type == FileSystemEntityType.file && stat.size > 0) return true;
    _readablePaths.remove(path);
    return false;
  });

  Future<bool> verifyDownload(PlayerTrack track) async {
    for (final item in savedTracks) {
      final path = item.localAudioPath;
      if (path == null || !_sameTrack(item, track)) continue;
      if (await TrackFolder.readable(path)) {
        _readablePaths.add(path);
      } else {
        _readablePaths.remove(path);
      }
    }
    downloadRevision.value++;
    return hasDownload(track);
  }

  /// A confirmation belongs to the transfer visible when the button was tapped.
  /// It must never cancel a new attempt for the same item.
  VoidCallback? pendingCancellation(PlayerTrack track) {
    final key = _downloadKey(track);
    final transfer = _activeDownloads[key];
    return transfer == null ? null : () => _cancel(key, transfer);
  }

  void _cancel(String key, _Transfer transfer) {
    if (!identical(_activeDownloads[key], transfer)) return;
    _activeDownloads.remove(key);
    transfer.stop();
    downloadRevision.value++;
  }

  Future<void> cancelDownload(PlayerTrack track) async {
    final key = _downloadKey(track);
    final transfer = _activeDownloads[key];
    if (transfer == null) return;
    _cancel(key, transfer);
    await transfer.finished.future;
  }

  Future<PlayerTrack> _cacheTrackArtwork(
    PlayerTrack track, {
    http.Client? client,
  }) async {
    if (track.localArtworkPath != null &&
        await File(track.localArtworkPath!).exists()) {
      return track;
    }
    final url = track.imageUrl;
    if (url == null || url.isEmpty) return track;
    try {
      final response =
          await (client?.get(Uri.parse(url)) ?? http.get(Uri.parse(url)))
              .timeout(Duration(seconds: client == null ? 20 : 4));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return track;
      }
      final root = await getApplicationSupportDirectory();
      final directory = Directory('${root.path}/FlowLy/artwork');
      await directory.create(recursive: true);
      final name =
          track.deezerId?.toString() ??
          track.videoId ??
          Uri.encodeComponent(
            '${track.artist}_${track.title}',
          ).replaceAll('/', '_');
      final file = File('${directory.path}/$name.jpg');
      await file.writeAsBytes(response.bodyBytes, flush: true);
      return track.copyWith(localArtworkPath: file.path);
    } catch (_) {
      return track;
    }
  }

  /// Bumped whenever a shown download percentage changes.
  final ValueNotifier<int> downloadRevision = ValueNotifier<int>(0);
  final _batches = <String, _DownloadBatch>{};
  final _runningBatches = <_DownloadBatch>{};
  final _pendingTransfers = <_Transfer>{};
  static const _transferTimeout = Duration(seconds: 30);

  double? downloadProgressOf(PlayerTrack track) =>
      _activeDownloads[_downloadKey(track)]?.progress;

  String? downloadStageOf(PlayerTrack track) =>
      _activeDownloads[_downloadKey(track)]?.stage;

  double? batchProgressOf(String batchId) => _batches[batchId]?.fraction;

  bool isBatchInProgress(String batchId) => _batches.containsKey(batchId);

  Future<String> downloadTrack(
    PlayerTrack track, {
    void Function(int received, int? total)? onProgress,
    String playlistId = downloadsPlaylistId,
  }) async => _startTransfer(track, playlistId, onProgress).result;

  _Transfer _startTransfer(
    PlayerTrack track,
    String playlistId, [
    void Function(int received, int? total)? onProgress,
  ]) {
    if (track.deezerId == null && track.videoId == null) {
      throw StateError('Для офлайн-загрузки у трека отсутствует источник.');
    }
    final key = _downloadKey(track);
    final active = _activeDownloads[key];
    if (active != null) return active;
    final transfer = _Transfer(playlistId);
    _activeDownloads[key] = transfer;
    _pendingTransfers.add(transfer);
    transfer.result = _runTransfer(track, key, transfer, onProgress);
    return transfer;
  }

  Future<List<String>> downloadTracks(
    Iterable<PlayerTrack> tracks, {
    String? batchId,
  }) async {
    final active = _batches[batchId];
    if (active != null) return active.result;
    final list = tracks.toList();
    if (list.isEmpty) return [];
    final batch = _DownloadBatch(list.length);
    _runningBatches.add(batch);
    if (batchId != null) _batches[batchId] = batch;
    batch.result = _runBatch(list, batch, batchId);
    return batch.result;
  }

  static const int offlineBatch = 30;
  int _offlineGeneration = 0;

  /// Keeps [offlineBatch] recommendations saved while on Wi-Fi, if enabled.
  Future<void> topUpOffline() async {
    final generation = _offlineGeneration;
    final settings = PlaybackSettings.instance;
    await settings.load();
    if (!await settings.canAutoDownload()) return;
    await refreshDownloadAvailability();
    if (generation != _offlineGeneration) return;
    final have =
        playlistById(
          offlinePlaylistId,
        )?.tracks.where(_isAvailableDownload).length ??
        0;
    if (have < offlineBatch) {
      await downloadRecommendations(
        count: offlineBatch - have,
        automatic: true,
      );
    }
  }

  Future<int> downloadedBytes() async {
    var total = 0;
    for (final path
        in savedTracks.map((track) => track.localAudioPath).toSet()) {
      if (path == null) continue;
      total += await TrackFolder.size(path) ?? 0;
    }
    return total;
  }

  Future<void> removeAllDownloads({bool offlineOnly = false}) async {
    final pending = [
      for (final transfer in _pendingTransfers)
        if (!offlineOnly || transfer.playlistId == offlinePlaylistId)
          transfer.finished.future,
    ];
    if (!offlineOnly) {
      for (final batch in _runningBatches) {
        batch.cancelled = true;
        pending.add(batch.result.then<void>((_) {}));
      }
      _batches.clear();
    }
    cancelOfflineDownload();
    for (final entry in _activeDownloads.entries.toList()) {
      if (!offlineOnly || entry.value.playlistId == offlinePlaylistId) {
        _cancel(entry.key, entry.value);
      }
    }
    await Future.wait(pending);
    var failed = false;
    for (final id in [
      offlinePlaylistId,
      if (!offlineOnly) downloadsPlaylistId,
    ]) {
      for (final track in [...?playlistById(id)?.tracks]) {
        if (!await removeTrackFromPlaylist(id, track)) failed = true;
      }
    }
    if (failed) throw const TrackFolderException();
  }

  _OfflineJob? _offlineJob;
  String? _offlineStatus;

  bool get isSavingOffline => _offlineJob != null;
  String? get offlineStatus => _offlineStatus;

  void cancelOfflineDownload() {
    _offlineGeneration++;
    final job = _offlineJob;
    if (job == null) return;
    _offlineJob = null;
    _offlineStatus = 'Загрузка остановлена.';
    final transfer = job.current;
    if (transfer != null) {
      for (final entry in _activeDownloads.entries.toList()) {
        if (identical(entry.value, transfer)) _cancel(entry.key, transfer);
      }
    }
    notifyListeners();
  }

  Future<void> downloadRecommendations({
    int count = offlineBatch,
    bool automatic = false,
  }) async {
    if (isSavingOffline) return;
    final job = _offlineJob = _OfflineJob();
    _offlineStatus = 'Подбираем треки…';
    notifyListeners();
    var saved = 0;
    var networkFailures = 0;
    try {
      final candidates = uniqueTracks(
        [
          ..._recommendations,
          ..._artistPool.tracks,
          ..._recommendationCandidates,
          ..._artistPool.related,
        ].where(
          (item) =>
              (item.deezerId != null || item.videoId != null) &&
              _isRecommendable(item),
        ),
        exclude: _downloadedTracks,
      );
      for (final track in candidates) {
        if (_offlineJob != job || saved >= count || networkFailures >= 3) break;
        if (automatic && !await PlaybackSettings.instance.canAutoDownload()) {
          break;
        }
        if (_offlineJob != job) break;
        _offlineStatus = 'Скачано $saved из $count · нажмите, чтобы остановить';
        notifyListeners();
        if (_offlineJob != job) break;
        if (isDownloadInProgress(track) || hasDownload(track)) continue;
        try {
          final transfer = _startTransfer(track, offlinePlaylistId);
          job.current = transfer;
          await transfer.result;
          saved++;
          networkFailures = 0;
        } catch (error) {
          if (isNetworkError(error)) networkFailures++;
        } finally {
          job.current = null;
        }
      }
    } finally {
      if (_offlineJob == job) {
        _offlineJob = null;
        _offlineStatus = saved == 0
            ? 'Ничего не скачано. Проверьте сеть и повторите.'
            : 'Скачано $saved. Ищите их в «Офлайн-рекомендациях».';
        notifyListeners();
      }
    }
  }

  Future<void> _applyAudioSource(
    int request,
    Future<void> Function() apply, {
    String? cachedPath,
  }) async {
    final previous = _sourceChangeQueue;
    final completer = Completer<void>();
    _sourceChangeQueue = completer.future;
    try {
      await previous;
      if (request != _audioRequest) return;
      await apply();
      if (request == _audioRequest && _resumeAt > Duration.zero) {
        final end = _audioPlayer.duration;
        if (end == null || _resumeAt < end) await _audioPlayer.seek(_resumeAt);
        _resumeAt = Duration.zero;
      }
      await _prefetch.playing(cachedPath);
    } finally {
      completer.complete();
    }
  }

  /// Finds the same song on YouTube Music when the API cannot resolve a Deezer
  /// ID (for example while Deezer refuses requests from the server).
  Future<List<String>> _findVideoIds(
    PlayerTrack track, {
    bool Function()? isCancelled,
  }) async {
    final matches = <String>[];
    // Some songs are only found by their name alone.
    for (final query in [
      '${primaryArtist(track.artist)} ${track.title}',
      track.title,
    ]) {
      if (isCancelled?.call() == true) break;
      try {
        final rows = await FlowLyApiService.instance
            .searchTracks(query)
            .timeout(const Duration(seconds: 12));
        for (final row in rows) {
          final videoId = row['videoId']?.toString() ?? '';
          final found = _fromApiTrack(row);
          if (found == null || videoId.length != 11) continue;
          if (isSameRecording(
            title: found.title,
            artist: found.artist,
            duration: found.duration,
            wantedTitle: track.title,
            wantedArtist: track.artist,
            wantedDuration: track.duration,
          )) {
            matches.add(videoId);
          }
        }
      } catch (_) {
        // Report the original stream error instead.
      }
      if (matches.isNotEmpty) break;
    }
    return matches;
  }

  Future<List<String>> _searchOnPhone(PlayerTrack track) async {
    try {
      final rows = await NewPipeStreamService.instance.searchMusic(
        '${primaryArtist(track.artist)} ${track.title}',
      );
      return [
        for (final row in rows)
          if (row.videoId.length == 11 &&
              isSameRecording(
                title: row.title,
                artist: youtubeEntry('', row.uploader).artist,
                duration: Duration(seconds: row.duration),
                wantedTitle: track.title,
                wantedArtist: track.artist,
                wantedDuration: track.duration,
              ))
            row.videoId,
      ].take(3).toList();
    } catch (_) {
      return const [];
    }
  }

  /// A source that stopped working is replaced inside the playlists; the track
  /// itself, its place and its name stay as they were.
  Future<void> _rememberSource(PlayerTrack track, String videoId) async {
    if (track.videoId == null || track.videoId == videoId) return;
    if (videoId.length != 11) return;
    PlayerTrack replaced(PlayerTrack item) =>
        item.videoId == track.videoId ? item.copyWith(videoId: videoId) : item;
    // The playing and queued copies too, or the heart and the queue would no
    // longer recognise the track.
    _currentTrack = replaced(_currentTrack);
    _playQueue = [for (final item in _playQueue) replaced(item)];
    var changed = false;
    _playlists = [
      for (final playlist in _playlists)
        playlist.copyWith(
          tracks: [
            for (final item in playlist.tracks)
              if (item.videoId == track.videoId)
                () {
                  changed = true;
                  return item.copyWith(videoId: videoId);
                }()
              else
                item,
          ],
        ),
    ];
    if (changed) await _persistPlaylists();
  }

  Future<void> _startTrackPlayback(PlayerTrack track) async {
    _transition.invalidate();
    _transition.stopTail();
    _playbackFailure = null;
    final startOverride = debugStartPlayback;
    if (startOverride != null) {
      _playbackError = await startOverride(track);
      _isResolvingTrack = false;
      notifyListeners();
      return;
    }
    if (!_isResolvingTrack) {
      _isResolvingTrack = true;
      notifyListeners();
    }
    final request = ++_audioRequest;
    final selected = _selectedCatalog;
    _activeCatalogId = null;
    _streamProvider = null;
    _streamResolvedAt = null;
    // The first playback can race the startup availability scan. Verify the
    // actual saved reference even before that scan reaches this track.
    final copies = savedTracks
        .where((item) => _sameTrack(item, track))
        .toList();
    final downloadedTrack =
        copies.where(_isAvailableDownload).firstOrNull ?? copies.firstOrNull;
    final localPath = selected == null
        ? downloadedTrack?.localAudioPath ?? track.localAudioPath
        : null;
    if (localPath != null) {
      try {
        final document = TrackFolder.isDocument(localPath);
        if (await TrackFolder.readable(localPath)) {
          if (request != _audioRequest) return;
          await _applyAudioSource(
            request,
            () => document
                ? _audioPlayer.setAudioSource(
                    AudioSource.uri(Uri.parse(localPath)),
                  )
                : _audioPlayer.setFilePath(localPath),
          );
          if (request != _audioRequest) return;
          if (_readablePaths.add(localPath)) downloadRevision.value++;
          _isFullTrackSource = true;
          _hasAudioSource = true;
          _playbackError = null;
          notifyListeners();
          unawaited(_prefetchNextTrack());
          _audioPlayer.play().catchError((Object error) {
            if (request != _audioRequest) return;
            _playbackError = error.toString();
            _isResolvingTrack = false;
            _isPlaying = false;
            notifyListeners();
          });
          return;
        }
      } catch (_) {
        // Fall through to online resolution if the local copy is unreadable.
      }
      if (request != _audioRequest) return;
      _readablePaths.remove(localPath);
      downloadRevision.value++;
    }

    final prefetchedPath = selected == null
        ? _prefetch.take(_downloadKey(track))
        : null;
    if (prefetchedPath != null && await File(prefetchedPath).exists()) {
      try {
        await _applyAudioSource(
          request,
          () => _audioPlayer.setFilePath(prefetchedPath),
          cachedPath: prefetchedPath,
        );
        if (request != _audioRequest) return;
        _isFullTrackSource = true;
        _hasAudioSource = true;
        _playbackError = null;
        notifyListeners();
        unawaited(_prefetchNextTrack());
        _audioPlayer.play().catchError((Object error) {
          if (request != _audioRequest) return;
          _playbackError = error.toString();
          _isResolvingTrack = false;
          _isPlaying = false;
          notifyListeners();
        });
        return;
      } catch (_) {
        // The temporary cache may have been evicted; resolve the stream again.
      }
    }

    // A catalog track can use the Android resolver even without an API URL.
    if (selected != null || track.videoId != null || track.deezerId != null) {
      var attempted = false;
      try {
        // A source counts only once the player has really opened its stream.
        await openFirstPlayable(
          _playbackCandidates(track, selected, () => request != _audioRequest),
          (candidate) async {
            attempted = true;
            if (Catalog.fromCandidate(candidate) != null) {
              await _openCatalog(request, track, candidate);
              return;
            }
            final provider = PlaybackDiagnostics.source(candidate);
            var stage = 'resolve';
            try {
              final url = await _streamUrlFor(candidate);
              if (request != _audioRequest) return;
              stage = 'open';
              await _applyAudioSource(request, () => _audioPlayer.setUrl(url));
            } catch (error) {
              if (request == _audioRequest) {
                unawaited(_diagnostics.report(track, provider, stage, error));
              }
              rethrow;
            }
            if (request == _audioRequest) {
              _streamResolvedAt = DateTime.now();
              _streamProvider = provider;
              unawaited(_rememberSource(track, candidate));
            }
          },
          isCancelled: () => request != _audioRequest,
          maxAttempts: selected == null ? 4 + Catalog.values.length : 3,
          retryable: (error) => error is PlayerException && error.code == 0,
          beforeRetry: () => Future<void>.delayed(retryDelay ~/ 2),
        );
        if (request != _audioRequest) return;
      } catch (error) {
        if (request != _audioRequest) return;
        if (!attempted) {
          unawaited(
            _diagnostics.report(
              track,
              selected?.name ?? 'auto',
              'search',
              error,
              reason: error is StateError ? 'no_match' : null,
            ),
          );
        }
        // Never silently downgrade a full-track request to Deezer's 30-second
        // preview. Surface the source error instead of cutting the song short.
        if (selected != null) {
          final reason = error is CatalogUnavailable
              ? error.message
              : noFullTrack.message;
          _failPlayback('${selected.label}: $reason', error);
        } else {
          _failPlayback('Не удалось получить полный аудиопоток: $error', error);
        }
        return;
      }
    } else {
      _failPlayback('Не удалось получить полный аудиопоток для этого трека.');
      return;
    }
    _isFullTrackSource = true;
    _hasAudioSource = true;
    _playbackError = null;
    notifyListeners();
    // The active source is ready, so resolve the following track in the
    // background without downloading it to storage.
    unawaited(_prefetchNextTrack());
    _playResolvedStream(request);
  }

  void _reportActiveError(Object error) {
    final provider = _streamProvider;
    if (provider != null) {
      unawaited(_diagnostics.report(_currentTrack, provider, 'play', error));
    }
  }

  void _playResolvedStream(int request) {
    _audioPlayer.play().catchError((Object error) {
      if (request != _audioRequest) return;
      _reportActiveError(error);
      _playbackError = _activeCatalogId == null
          ? error.toString()
          : noFullTrack.message;
      _isResolvingTrack = false;
      _isPlaying = false;
      notifyListeners();
    });
  }

  void _failPlayback(String message, [Object? failure]) {
    _playbackFailure = failure;
    _playbackError = message;
    _isResolvingTrack = false;
    _isPlaying = false;
    _hasAudioSource = false;
    _isFullTrackSource = false;
    notifyListeners();
  }

  // Streaming only. Downloads and prefetch keep their original sources.
  Stream<String> _playbackCandidates(
    PlayerTrack track,
    Catalog? selected,
    bool Function() cancelled,
  ) async* {
    Object? failure;
    if (selected == null) {
      try {
        yield* _videoIdCandidates(
          track,
          isCancelled: cancelled,
        ).distinct().take(4);
      } catch (error) {
        failure = error;
      }
    }
    final query = TrackQuery(
      title: track.title,
      artist: track.artist,
      duration: track.duration,
    );
    for (final source in selected == null ? Catalog.values : [selected]) {
      if (cancelled()) return;
      try {
        final matches = await catalogs.find(source, query);
        if (cancelled()) return;
        yield* Stream.fromIterable(matches.take(selected == null ? 1 : 3));
      } catch (error) {
        if (selected != null) rethrow;
        if (isNetworkError(error)) failure ??= error;
      }
    }
    if (failure != null) throw failure;
  }

  Future<void> _openCatalog(
    int request,
    PlayerTrack track,
    String candidate, {
    Duration? resumeAt,
  }) async {
    final provider = PlaybackDiagnostics.source(candidate);
    var stage = 'resolve';
    String? reason;
    try {
      final audio = await catalogs.resolve(candidate, track.duration);
      if (request != _audioRequest) return;
      stage = 'open';
      await _applyAudioSource(request, () async {
        // A refresh may happen while just_audio still has playWhenReady set.
        if (_audioPlayer.playing) await _audioPlayer.pause();
        if (request != _audioRequest) return;
        final source = audio.hls
            ? HlsAudioSource(audio.uri)
            : AudioSource.uri(audio.uri);
        final duration = await _audioPlayer.setAudioSource(
          source,
          initialPosition: resumeAt,
        );
        if (request != _audioRequest) return;
        final seconds = duration?.inSeconds ?? 0;
        if (!fullDuration(seconds, audio.seconds) ||
            !fullDuration(seconds, track.duration.inSeconds)) {
          reason = 'duration_mismatch';
          await _audioPlayer.stop();
          throw noFullTrack;
        }
      });
      if (request != _audioRequest) return;
      _activeCatalogId = candidate;
      _streamProvider = provider;
      _streamResolvedAt = DateTime.now();
    } on Object catch (error) {
      if (request == _audioRequest) {
        unawaited(
          _diagnostics.report(
            track,
            provider,
            resumeAt == null ? stage : 'refresh',
            error,
            reason: reason,
          ),
        );
      }
      if (error is CatalogUnavailable) rethrow;
      if (error is PlayerException && resumeAt == null) {
        // Retain the player code for a bounded retry, never the signed URI.
        throw PlayerException(error.code, noFullTrack.message, error.index);
      }
      // Provider and decoder errors can include private, short-lived URLs.
      if (isNetworkError(error)) throw TimeoutException('Сервис не ответил');
      throw noFullTrack;
    }
  }

  /// Candidates are YouTube video IDs or "provider:id".
  Future<String> _streamUrlFor(String candidate) async {
    for (final provider in _backupProviders) {
      final prefix = '${provider.name}:';
      if (candidate.startsWith(prefix)) {
        return provider.streamUrl(candidate.substring(prefix.length));
      }
    }
    return NewPipeStreamService.instance.resolveAudioUrl(candidate);
  }

  /// The server's match first, then other exact matches from search.
  Stream<String> _videoIdCandidates(
    PlayerTrack track, {
    bool Function()? isCancelled,
    bool includeStreamingOnly = true,
  }) async* {
    Object? failure;
    if (track.videoId != null) yield track.videoId!;
    if (isCancelled?.call() == true) return;
    final deezerId = track.deezerId;
    final hasApi = FlowLyApiService.instance.isConfigured;
    if (hasApi && deezerId != null) {
      try {
        yield await FlowLyApiService.instance.resolveYouTubeVideoId(deezerId);
      } catch (error) {
        failure = error;
      }
    }
    if (isCancelled?.call() == true) return;
    final throttled =
        failure is FlowLyApiException && failure.statusCode == 429;
    final matches = hasApi && !throttled
        ? await _findVideoIds(track, isCancelled: isCancelled)
        : const <String>[];
    for (final videoId in matches) {
      yield videoId;
    }
    var found = matches.isNotEmpty;
    if (isCancelled?.call() == true) return;
    // The phone's own YouTube Music search works while the server sleeps.
    for (final videoId in await _searchOnPhone(track)) {
      if (videoId == track.videoId || matches.contains(videoId)) continue;
      found = true;
      yield videoId;
    }
    if (!includeStreamingOnly) {
      if (failure != null && (!found || isNetworkError(failure))) throw failure;
      return;
    }
    final query = TrackQuery(
      title: track.title,
      artist: track.artist,
      duration: track.duration,
    );
    for (final provider in _backupProviders) {
      if (isCancelled?.call() == true) return;
      if (!provider.isEnabled) continue;
      for (final id in await provider.find(query)) {
        found = true;
        yield '${provider.name}:$id';
      }
    }
    if (failure != null && (!found || isNetworkError(failure))) throw failure;
  }

  Future<void> _refreshStreamAfterError() async {
    final catalogId = _activeCatalogId;
    if (_refreshingStream ||
        !_isFullTrackSource ||
        (catalogId == null &&
            _currentTrack.deezerId == null &&
            _currentTrack.videoId == null)) {
      return;
    }
    final downloaded = _downloadedTracks
        .where((item) => _sameTrack(item, _currentTrack))
        .cast<PlayerTrack?>()
        .firstWhere((item) => item != null, orElse: () => null);
    if (catalogId == null &&
        (downloaded?.localAudioPath != null ||
            _isAvailableDownload(_currentTrack))) {
      return;
    }

    _refreshingStream = true;
    _isResolvingTrack = true;
    notifyListeners();
    final request = ++_audioRequest;
    final resumeAt = _audioPlayer.position;
    try {
      if (catalogId != null) {
        await _openCatalog(
          request,
          _currentTrack,
          catalogId,
          resumeAt: resumeAt,
        );
      } else {
        final videoId =
            _currentTrack.videoId ??
            await FlowLyApiService.instance.resolveYouTubeVideoId(
              _currentTrack.deezerId!,
              refresh: true,
            );
        if (request != _audioRequest) return;
        final url = await NewPipeStreamService.instance.resolveAudioUrl(
          videoId,
        );
        if (request != _audioRequest) return;
        await _applyAudioSource(
          request,
          () => _audioPlayer.setUrl(url, initialPosition: resumeAt),
        );
        if (request == _audioRequest) _streamProvider = 'youtube_music';
      }
      if (request != _audioRequest) return;
      _streamResolvedAt = DateTime.now();
      _hasAudioSource = true;
      _playbackError = null;
      _playResolvedStream(request);
    } catch (error) {
      if (request != _audioRequest) return;
      _isResolvingTrack = false;
      if (catalogId != null) {
        _hasAudioSource = false;
      } else {
        unawaited(
          _diagnostics.report(_currentTrack, 'youtube_music', 'refresh', error),
        );
      }
      _playbackError = 'Не удалось обновить аудиопоток: $error';
      _isPlaying = false;
      notifyListeners();
    } finally {
      _refreshingStream = false;
    }
  }

  Future<void> pausePlayback() async {
    if (!_isPlaying && !_isResolvingTrack) return;
    _transition.stopTail();
    _savePosition();
    final wasResolving = _isResolvingTrack;
    _userIntent++;
    _isResolvingTrack = false;
    if (wasResolving) _audioRequest++;
    notifyListeners();
    try {
      await _audioPlayer.pause();
    } catch (error) {
      _playbackError = error.toString();
      _isPlaying = false;
      notifyListeners();
    }
  }

  Future<void> togglePlay() async {
    try {
      if (_isPlaying || _isResolvingTrack) {
        _transition.stopTail();
        _savePosition();
        final wasResolving = _isResolvingTrack;
        _userIntent++;
        _isResolvingTrack = false;
        if (wasResolving) _audioRequest++;
        notifyListeners();
        await _audioPlayer.pause();
        return;
      }
      if (_hasAudioSource &&
          _isFullTrackSource &&
          _currentTrack.localAudioPath == null &&
          _streamResolvedAt != null &&
          DateTime.now().difference(_streamResolvedAt!) >
              const Duration(hours: 5)) {
        if (_activeCatalogId != null) {
          await _refreshStreamAfterError();
        } else {
          await _startTrackPlayback(_currentTrack);
        }
        return;
      }
      if (_hasAudioSource) {
        if (_audioPlayer.playerState.processingState ==
            ProcessingState.completed) {
          if (_currentTrack.deezerId != null) {
            unawaited(
              FlowLyApiService.instance.recordEvent(
                deezerId: _currentTrack.deezerId!,
                eventType: 'repeat',
              ),
            );
          }
          await _audioPlayer.seek(Duration.zero);
        }
        _playResolvedStream(_audioRequest);
        return;
      }
      await _startTrackPlayback(_currentTrack);
    } catch (error) {
      _isResolvingTrack = false;
      _playbackError = error.toString();
      _isPlaying = false;
      notifyListeners();
    }
  }

  void toggleFavorite() {
    if (isFavorite) {
      unawaited(removeTrackFromPlaylist(favoritesPlaylistId, _currentTrack));
    } else {
      unawaited(addTrackToPlaylist(favoritesPlaylistId, _currentTrack));
    }
  }

  Iterable<String> _reactionKeys(PlayerTrack track) sync* {
    yield trackTextKey(track);
    if (track.deezerId != null) yield 'd:${track.deezerId}';
    if (track.videoId != null) yield 'v:${track.videoId}';
  }

  void _undoDislikes(Iterable<PlayerTrack> liked) {
    if (_disliked.isEmpty) return;
    final before = _disliked.length;
    _disliked.removeAll(liked.expand(_reactionKeys));
    if (before != _disliked.length) _saveDislikes();
  }

  void _saveDislikes() {
    final key = _localKey(_dislikedKey);
    final disliked = _disliked.toList();
    unawaited(
      LibraryStore.getInstance().then(
        (preferences) => preferences.setStringList(key, disliked),
      ),
    );
  }

  void dislikeTrack(PlayerTrack track) {
    _disliked.addAll(_reactionKeys(track));
    _pruneRadio();
    _saveDislikes();
    final id = track.deezerId;
    if (id != null) {
      unawaited(
        FlowLyApiService.instance.recordEvent(
          deezerId: id,
          eventType: 'dislike',
        ),
      );
    }
    _recommendationCandidates.removeWhere((item) => _sameTrack(item, track));
    _refreshRecommendations();
    notifyListeners();
  }

  bool get isResolvingTrack => _isResolvingTrack;

  void seekTo(Duration target) {
    if (_hasAudioSource) unawaited(_audioPlayer.seek(target));
  }

  /// A track as sent to other phones: without paths on this one.
  Map<String, Object?> trackToShared(PlayerTrack track) => _trackToJson(track)
    ..remove('localAudioPath')
    ..remove('localArtworkPath')
    ..remove('recommendationAffinity')
    ..removeWhere((_, value) => value == null);

  PlayerTrack? trackFromShared(Map<dynamic, dynamic>? raw) => raw == null
      ? null
      : _trackFromJson(
          Map<dynamic, dynamic>.from(raw)
            ..remove('localAudioPath')
            ..remove('localArtworkPath'),
        );

  void seek(double value) {
    _transition.stopTail();
    _progress = value.clamp(0.0, 1.0).toDouble();
    if (!_hasAudioSource) {
      _resumeAt = currentPlaybackDuration * _progress;
      _savePosition();
    }
    if (_hasAudioSource) {
      final duration = _audioPlayer.duration ?? currentPlaybackDuration;
      final target = Duration(
        milliseconds: (duration.inMilliseconds * _progress).round(),
      );
      _audioPlayer.seek(target);
    }
    notifyListeners();
  }

  void _recordManualSkip() {
    if (!_countedSelection) return;
    final track = _currentTrack;
    final played = position.inMilliseconds;
    final length = currentPlaybackDuration.inMilliseconds;
    if (length > 0 && played * 5 < length) {
      // Keep the history entry, without treating an early skip as a seed.
      _quickSkips.add(trackTextKey(track));
      _quickSkips.retainAll(_recentlyPlayed.map(trackTextKey));
      _refreshRecommendations();
    }
    if (track.deezerId != null) {
      unawaited(
        FlowLyApiService.instance.recordEvent(
          deezerId: track.deezerId!,
          eventType: 'skip',
          playedMs: played,
          durationMs: length,
        ),
      );
    }
  }

  void next() {
    unawaited(_playNextFromQueue());
  }

  /// With [restart], a press well into a song starts it over first.
  void previous({bool restart = true}) {
    final currentPosition = position;
    final playbackLength = currentPlaybackDuration;

    // For normal-length tracks, the first press restarts the song. A second
    // press at the beginning moves to the previous queue item.
    if (restart &&
        playbackLength > const Duration(seconds: 20) &&
        currentPosition > const Duration(seconds: 3)) {
      unawaited(_audioPlayer.seek(Duration.zero));
      _progress = 0;
      notifyListeners();
      return;
    }

    // History is kept separately. The upcoming queue stays in place behind the
    // previous track, so Next returns to where the listener was.
    if (_previousTracks.isEmpty) return;
    _recordManualSkip();
    final previousTrack = _previousTracks.removeLast();
    if (_cycleStart > _previousTracks.length) {
      _cycleStart = _previousTracks.length;
    }
    _playQueue = [
      previousTrack,
      ..._playQueue.where((item) => !_sameTrack(item, previousTrack)),
    ];
    unawaited(
      _playTrack(previousTrack, preserveQueue: true, recordHistory: false),
    );
  }

  @override
  void dispose() {
    if (_initialized) WidgetsBinding.instance.removeObserver(this);
    AiLabels.instance.removeListener(_onAiLabelsChanged);
    _audioRequest++;
    _transition.invalidate();
    _transition.stopTail();
    _audioPlayer.dispose();
    positionTick.dispose();
    searchHistoryRevision.dispose();
    super.dispose();
  }
}

class DownloadCancelled implements Exception {
  const DownloadCancelled();
}

/// The last percent is reserved for the on-disk commit.
double? transferFraction(int received, int? total) =>
    total == null || total <= 0 ? null : (received / total).clamp(0.0, .99);
