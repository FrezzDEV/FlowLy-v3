part of 'player_controller.dart';

extension _StreamRecovery on PlayerController {
  void _stopStreamRecovery() {
    _streamWanted = false;
    _bufferTimer?.cancel();
    _bufferTimer = null;
  }

  // ExoPlayer can stay in buffering without delivering a terminal error.
  void _watchBuffer(PlayerState state) {
    if (!state.playing ||
        state.processingState != ProcessingState.buffering ||
        !_streamWanted ||
        !_hasAudioSource) {
      _bufferTimer?.cancel();
      _bufferTimer = null;
      return;
    }
    final request = _audioRequest;
    _bufferTimer ??= Timer(bufferingTimeout, () {
      _bufferTimer = null;
      if (request != _audioRequest ||
          !_streamWanted ||
          !_audioPlayer.playing ||
          _audioPlayer.processingState != ProcessingState.buffering) {
        return;
      }
      _reportActiveError(TimeoutException('buffering'));
      unawaited(_refreshStreamAfterError());
    });
  }

  Future<void> _refreshStreamAfterError() async {
    // Retain the exact upload, including matches found on the phone. Never
    // resolve the catalog ID to a different recording halfway through a song.
    final candidate = _streamCandidate;
    if (candidate == null ||
        !_streamWanted ||
        !_hasAudioSource ||
        isRecoveringStream) {
      return;
    }
    final track = _currentTrack;
    final catalog = playingCatalog;
    final provider = PlaybackDiagnostics.source(candidate);
    final position = _audioPlayer.position;
    final end = currentPlaybackDuration;
    _resumeAt =
        position > Duration.zero && (end == Duration.zero || position < end)
        ? position
        : _lastStreamPosition;
    final request = ++_audioRequest;
    _recoveryRequest = request;
    _bufferTimer?.cancel();
    _bufferTimer = null;
    _hasAudioSource = false;
    _isPlaying = false;
    _isResolvingTrack = true;
    _playbackError = null;
    _transition.invalidate();
    _transition.stopTail();
    _savePosition();
    _recoveryChanged();
    bool cancelled() => request != _audioRequest || !_streamWanted;
    try {
      if (cancelled()) return;
      await _audioPlayer.pause().catchError((Object _) {});
      // Also bound repeated failures immediately after a successful open.
      const delays = [0, 1, 2, 4, 8];
      _recoveryAttempts.removeWhere(
        (time) => DateTime.now().difference(time) > const Duration(minutes: 1),
      );
      while (_recoveryAttempts.length < delays.length) {
        if (cancelled()) return;
        final delay = delays[_recoveryAttempts.length];
        if (delay > 0) await Future<void>.delayed(retryDelay * delay);
        if (cancelled()) return;
        _recoveryAttempts.add(DateTime.now());
        try {
          final target = _resumeAt;
          if (catalog != null) {
            await _openCatalog(request, track, candidate, resumeAt: target);
          } else {
            final url = await _streamUrlFor(candidate);
            if (cancelled()) return;
            await _applyAudioSource(
              request,
              () => _audioPlayer.setUrl(url, initialPosition: target),
            );
          }
          if (cancelled()) return;
          if (target != _resumeAt) await _audioPlayer.seek(_resumeAt);
          if (cancelled()) return;
          _lastStreamPosition = _resumeAt;
          _resumeAt = Duration.zero;
          _streamResolvedAt = DateTime.now();
          _hasAudioSource = true;
          _recoveryRequest = null;
          _isResolvingTrack = false;
          _playResolvedStream(request);
          _recoveryChanged();
          return;
        } catch (error) {
          if (cancelled()) return;
          if (catalog == null) {
            unawaited(_diagnostics.report(track, provider, 'refresh', error));
          }
          if (error is CatalogUnavailable &&
              const [401, 403, 404, 429].contains(error.statusCode)) {
            break;
          }
        }
      }
      if (!cancelled()) {
        _stopStreamRecovery();
        _recoveryRequest = null;
        _failPlayback('Не удалось восстановить поток. Нажмите ▶ для повтора.');
      }
    } finally {
      if (_recoveryRequest == request) _recoveryRequest = null;
    }
  }
}
