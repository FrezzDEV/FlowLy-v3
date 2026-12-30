part of 'player_controller.dart';

/// Local only. Periodic position updates never re-encode the queue.
extension _PlaybackCheckpoint on PlayerController {
  void _saveQueue() {
    final store = _playbackStore;
    if (store == null || _currentTrack.title.isEmpty || _playQueue.isEmpty) {
      return;
    }
    final payload = jsonEncode({
      'queue': _playQueue.map(_trackToJson).toList(),
      'context': _queueContext?.map(_trackToJson).toList(),
      'manual': _manual.toList(),
      'shuffle': isShuffled,
      'repeat': _repeatMode.name,
    });
    unawaited(
      store
          .setString(_localKey('playback.queue'), payload)
          .catchError((Object _) {}),
    );
    _savePosition();
  }

  void _savePosition() {
    final store = _playbackStore;
    if (store == null || _currentTrack.title.isEmpty) return;
    _savedSecond = position.inSeconds;
    unawaited(
      store
          .setString(
            _localKey('playback.cursor'),
            jsonEncode({
              'id': _downloadKey(_currentTrack),
              'ms': position.inMilliseconds,
            }),
          )
          .catchError((Object _) {}),
    );
  }

  void _restoreQueue(LibraryStore store) {
    _playbackStore = store;
    try {
      final saved =
          jsonDecode(store.getString(_localKey('playback.queue')) ?? '{}')
              as Map;
      List<PlayerTrack> decode(Object? items) => items is List
          ? items.map(_trackFromJson).whereType<PlayerTrack>().toList()
          : [];
      final tracks = decode(saved['queue']);
      if (tracks.isEmpty) return;
      _playQueue = tracks;
      _currentTrack = tracks.first;
      _queueContext = saved['context'] == null
          ? null
          : decode(saved['context']);
      if (saved['manual'] is List) {
        _manual.addAll((saved['manual'] as List).whereType<String>());
      }
      _queue.shuffled = saved['shuffle'] == true;
      _repeatMode = PlaybackRepeatMode.values.firstWhere(
        (m) => m.name == saved['repeat'],
        orElse: () => PlaybackRepeatMode.off,
      );
      final cursor =
          jsonDecode(store.getString(_localKey('playback.cursor')) ?? '{}')
              as Map;
      if (cursor['id'] != _downloadKey(_currentTrack)) return;
      final ms = cursor['ms'];
      final duration = _currentTrack.duration.inMilliseconds;
      if (ms is! int || ms <= 0 || (duration > 0 && ms >= duration)) return;
      _resumeAt = Duration(milliseconds: ms);
      _progress = duration > 0 ? ms / duration : 0;
    } on Object {
      // A damaged optional checkpoint cannot prevent library initialization.
    }
  }
}
