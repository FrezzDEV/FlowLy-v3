part of 'player_controller.dart';

/// The native playlist handles continuous playback. When crossfade is enabled
/// a second decoder opens the prepared file before the old one finishes.
class _Transition {
  _Transition(this.owner);
  final PlayerController owner;
  AudioPlayer? _standby;
  AudioPlayer? _tail;
  PlayerTrack? _staged;
  String? _path;
  int _generation = 0;
  bool _ready = false;
  bool _native = false;
  bool _editing = false;
  int _seconds = 0;
  Timer? _timer;

  bool get enabled =>
      owner._hasAudioSource &&
      !owner._sleep.afterTrack &&
      owner.repeatMode != PlaybackRepeatMode.one &&
      owner._nextInQueue != null;

  bool get valid =>
      enabled &&
      _staged != null &&
      owner._sameTrack(_staged!, owner._nextInQueue!) &&
      _seconds == PlaybackSettings.instance.fadeSeconds;

  void stopTail() {
    _timer?.cancel();
    final player = _tail;
    _tail = null;
    if (player != null) unawaited(player.dispose());
  }

  void invalidate() {
    _generation++;
    final next = _standby;
    _standby = null;
    if (next != null) unawaited(next.dispose());
    final player = owner._audioPlayer;
    if (_native && player.sequence.length > 1 && player.currentIndex == 0) {
      unawaited(player.removeAudioSourceAt(1).catchError((Object _) {}));
    }
    _native = false;
    _staged = null;
    _ready = false;
  }

  void tick(Duration position) {
    if (_staged != null && !valid) invalidate();
    final player = owner._audioPlayer;
    if (!enabled || !player.playing || player.duration == null || _editing) {
      return;
    }
    final left = player.duration! - position;
    if (left <= Duration.zero || left > const Duration(seconds: 18)) return;
    final seconds = PlaybackSettings.instance.fadeSeconds;
    if (seconds > 0 && player.duration! <= Duration(seconds: seconds * 3)) {
      return;
    }
    if (_staged == null) {
      final track = owner._nextInQueue!;
      final path =
          owner._prefetch.pathFor(owner._downloadKey(track)) ??
          owner._downloadedTracks
              .where((t) => owner._sameTrack(t, track))
              .firstOrNull
              ?.localAudioPath ??
          track.localAudioPath;
      if (path == null) return;
      _staged = track;
      _seconds = seconds;
      _path = path;
      unawaited(_prepare(player, path, ++_generation));
      return;
    }
    if (!_ready || _native || left.inMilliseconds > seconds * 1000) return;
    final next = _standby!;
    _standby = null;
    stopTail();
    _tail = player;
    owner._audioPlayer = next;
    owner._wire(next);
    owner._volume = next.volume;
    _promote();
    unawaited(
      next.play().catchError((Object error) {
        if (identical(owner._audioPlayer, next)) {
          owner._failPlayback('Ошибка перехода к треку', error);
        }
      }),
    );
    final clock = Stopwatch()..start();
    final volume = player.volume;
    _timer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      final fraction =
          clock.elapsedMilliseconds / left.inMilliseconds.clamp(1, 12000);
      if (fraction >= 1 ||
          !next.playing ||
          !identical(next, owner._audioPlayer)) {
        stopTail();
        return;
      }
      unawaited(
        player.setVolume(volume * (1 - fraction)).catchError((Object _) {}),
      );
    });
  }

  Future<void> _prepare(AudioPlayer player, String path, int generation) async {
    _editing = true;
    try {
      final source = TrackFolder.isDocument(path)
          ? AudioSource.uri(Uri.parse(path))
          : AudioSource.file(path);
      if (_seconds == 0) {
        if (player.sequence.length != 1) {
          invalidate();
          return;
        }
        _native = true;
        await player.addAudioSource(source);
      } else {
        final secondary = AudioPlayer();
        _standby = secondary;
        await secondary.setVolume(.05);
        if (generation != _generation) return;
        await secondary
            .setAudioSource(source)
            .timeout(const Duration(seconds: 10));
      }
      if (generation == _generation) _ready = true;
    } catch (_) {
      if (generation == _generation) invalidate();
    } finally {
      _editing = false;
    }
  }

  void onIndex(AudioPlayer player, int? index) {
    if (index != 1 || !_native || !identical(player, owner._audioPlayer)) {
      return;
    }
    if (!valid) {
      invalidate();
      unawaited(player.pause());
      owner._onSourceCompleted();
      return;
    }
    _native = false;
    _promote();
    unawaited(player.removeAudioSourceAt(0).catchError((Object _) {}));
  }

  void _promote() {
    final track = _staged!;
    final old = owner.currentTrack;
    final cached = owner._prefetch.take(owner._downloadKey(track));
    _staged = null;
    _ready = false;
    owner._audioRequest++;
    owner._previousTracks.add(old);
    if (owner._previousTracks.length > 100) {
      owner._previousTracks.removeAt(0);
      if (owner._cycleStart > 0) owner._cycleStart--;
    }
    if (old.deezerId != null) {
      unawaited(
        FlowLyApiService.instance.recordEvent(
          deezerId: old.deezerId!,
          eventType: 'complete',
          playedMs: old.duration.inMilliseconds,
          durationMs: old.duration.inMilliseconds,
        ),
      );
    }
    owner._playQueue = owner._playQueue.sublist(owner.currentQueueIndex + 1);
    owner._currentTrack = track;
    owner._selectedCatalog = null;
    owner._stopStreamRecovery();
    owner._streamCandidate = null;
    owner._streamProvider = null;
    owner._countedSelection = false;
    owner._completionHandled = false;
    owner._isResolvingTrack = false;
    owner._streamResolvedAt = null;
    owner._progress = 0;
    owner._currentTrackTags = [];
    owner._lastFmSimilarTracks = [];
    owner._prefetchLyrics(track);
    unawaited(owner._loadLastFmMetadata(track));
    unawaited(owner._prefetch.playing(cached == _path ? cached : null));
    owner._saveQueue();
    owner._ensureUpcoming();
    unawaited(owner._prefetchNextTrack());
    owner._onPlayerState(owner._audioPlayer.playerState);
  }
}
