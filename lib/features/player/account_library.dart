part of 'player_controller.dart';

typedef LibraryData = Map<String, dynamic>;

/// Only changes since the last successful acknowledgement are sent, so an
/// empty installation never clears a library saved from another phone.
LibraryData libraryChanges(LibraryData previous, LibraryData local) {
  final before = previous['favorites'] as Map? ?? {};
  final after = local['favorites'] as Map;
  final artists = (local['artists'] as List).cast<String>();
  final old = (previous['artists'] as List? ?? []).cast<String>();
  final recent = local['recent'] as Map;
  final prior = (previous['recent'] as Map? ?? {}).keys.toList();
  // A play moves a track to the front. Everything in the unchanged tail
  // belongs to the last snapshot, possibly cleared on another device.
  final order = recent.keys.toList();
  var moved = order.length;
  var cursor = prior.length;
  while (moved > 0 && cursor > 0) {
    cursor = prior.lastIndexOf(order[moved - 1], cursor - 1);
    if (cursor < 0) break;
    moved--;
  }
  final added = {
    for (final key in after.keys)
      if (!before.containsKey(key)) key: after[key],
  };
  final removed = before.keys.where((key) => !after.containsKey(key)).toList();
  final followed = artists.where((name) => !old.contains(name)).toList();
  final unfollowed = old.where((name) => !artists.contains(name)).toList();
  return {
    if (added.isNotEmpty) 'favorites': added,
    if (removed.isNotEmpty) 'removed': removed,
    if (followed.isNotEmpty) 'artists': followed,
    if (unfollowed.isNotEmpty) 'unfollowed': unfollowed,
    if (moved > 0)
      'recent': {for (final key in order.take(moved)) key: recent[key]},
  };
}

class AccountLibrary with WidgetsBindingObserver {
  AccountLibrary._();
  static final instance = AccountLibrary._();
  static final _endpoint = Uri.parse(
    '${FlowLyApiService.communityBase}/me/library/sync',
  );
  static const _owner = 'library.active.uid';
  static const _epochHeader = 'x-flowly-recent-epoch';
  final status = ValueNotifier<String>('');
  final _player = PlayerController.instance;
  late LibraryStore _store;
  String? _uid;
  int _generation = 0;
  int get generation => _generation;
  bool isCurrentUser(String uid) =>
      _uid == uid && FlowLyFirebase.auth?.currentUser?.uid == uid;
  Timer? _pending;
  bool _running = false;
  bool _changed = false;
  Future<void> _switch = Future.value();

  Future<void> start() async {
    final auth = FlowLyFirebase.auth;
    try {
      _store = await LibraryStore.getInstance();
      await selectUser();
      auth?.authStateChanges().listen((_) {
        selectUser();
      });
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {
      status.value = 'Не удалось открыть библиотеку';
    }
  }

  Future<void> selectUser() => _switch = _switch
      .then((_) async {
        final user = FlowLyFirebase.auth?.currentUser;
        final uid = user == null || user.isAnonymous ? null : user.uid;
        final old = _store.getString(_owner) ?? '';
        if (uid != null && uid == _uid && old == uid) return;
        final next = uid ?? '';
        if (old != next) {
          _generation++;
          _uid = null;
          _pending?.cancel();
          status.value = '';
        }
        await ListeningStats.instance.selectOwner(uid, previousOwner: old);
        if (old != next) {
          _player._loadLocalHistory(_store, next);
        }
        if (old.isNotEmpty && old != uid) {
          await _store.setString(
            'library.cache.$old',
            jsonEncode(_snapshot(local: true)),
          );
          await _restore(_read('library.cache.${uid ?? ""}'), local: true);
        } else if (old.isEmpty && uid != null) {
          final saved = _read('library.cache.$uid');
          final guest = _snapshot(local: true);
          // Keep guest listening private while importing deliberate follows.
          await _store.setString(
            'library.cache.',
            jsonEncode({'recent': guest['recent']}),
          );
          await _restore({
            'favorites': <String, dynamic>{
              ...?saved['favorites'] as Map<String, dynamic>?,
              ...guest['favorites'],
            },
            'artists': <String>{
              ...?saved['artists'] as List?,
              ...guest['artists'],
            }.take(PlayerController.maxFavoriteArtists).toList(),
            'recent': saved['recent'] ?? {},
          }, local: true);
        }
        await _store.setString(_owner, uid ?? '');
        _uid = uid;
        if (uid != null) refresh();
      })
      .catchError((Object _) {
        status.value = 'Не удалось загрузить библиотеку';
      });

  LibraryData _read(String key) =>
      jsonDecode(_store.getString(key) ?? '{}') as LibraryData;

  String _key(PlayerTrack track) => track.deezerId != null
      ? 'd${track.deezerId}'
      : track.videoId != null
      ? 'v${track.videoId}'
      : _player._trackKey(track);

  LibraryData _snapshot({bool local = false}) {
    LibraryData tracks(Iterable<PlayerTrack> items) => {
      for (final t in items)
        if (local || t.deezerId != null || t.videoId != null)
          _key(t): local
              ? _player._trackToJson(t)
              : (_player.trackToShared(t)
                  ..remove('previewUrl')
                  ..remove('deezerLink')
                  ..removeWhere(
                    (k, v) =>
                        k.endsWith('Url') &&
                        !v.toString().startsWith('https://'),
                  )),
    };
    return {
      'favorites': tracks(
        _player.playlistById(PlayerController.favoritesPlaylistId)!.tracks,
      ),
      'artists': _player.favoriteArtists,
      'recent': tracks(_player.recentlyPlayed),
    };
  }

  Future<void> _restore(LibraryData data, {bool local = false}) async {
    final list = _player.playlistById(PlayerController.favoritesPlaylistId)!;
    List<PlayerTrack> read(String field, List<PlayerTrack> current) {
      final values = data[field] as Map? ?? {};
      final existing = {for (final t in current) _key(t): t};
      return [
        if (!local)
          for (final t in current)
            if (t.deezerId == null && t.videoId == null) t,
        ...values.entries
            .map(
              (e) => local
                  ? _player._trackFromJson(e.value)
                  : existing[e.key] ?? _player.trackFromShared(e.value),
            )
            .whereType<PlayerTrack>(),
      ];
    }

    final favorites = read('favorites', list.tracks);
    final recent = read('recent', _player.recentlyPlayed);
    _player._playlists = [
      for (final p in _player._playlists)
        if (p.id == list.id) p.copyWith(tracks: favorites) else p,
    ];
    _player._recentlyPlayed
      ..clear()
      ..addAll(recent.take(20));
    final artists = (data['artists'] as List? ?? []).cast<String>();
    final existingArtists = _player._favoriteArtists.toSet();
    final addedArtists = artists.any((name) => !existingArtists.contains(name));
    _player._favoriteArtists
      ..clear()
      ..addAll(artists);
    _player._artistPool.select(_player._favoriteArtists);
    if (addedArtists) unawaited(_player._refreshArtistPool());
    _player._refreshRecommendations();
    _player._libraryRestored();
    // Suppress only this write. A user edit during persistence still needs sync.
    await Future.wait([
      _player._persistPlaylists(sync: false),
      _player._persistHistory(),
    ]);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  void save() {
    if (_uid == null) return;
    _pending?.cancel();
    _pending = Timer(
      const Duration(milliseconds: 400),
      () => refresh(force: false),
    );
  }

  /// Only proceed after a deliberate user action. Keep automatic refreshes
  /// out of the interval between the server change and the local update.
  Future<void> clearAccountData(
    String uid, {
    required bool deleteAccount,
  }) async {
    final user = FlowLyFirebase.auth?.currentUser;
    if (user == null || uid != user.uid || _uid != uid) {
      throw const FormatException('Войдите в аккаунт заново.');
    }
    if (_running) {
      throw const FormatException('Дождитесь завершения синхронизации.');
    }
    // Clearing recent plays must not cancel pending favorites or follows.
    if (!deleteAccount && (_pending?.isActive ?? false)) _changed = true;
    _pending?.cancel();
    _running = true;
    try {
      final token = await user.getIdToken(true);
      if (token == null || !isCurrentUser(uid)) {
        throw const FormatException('Войдите заново.');
      }
      if (deleteAccount) {
        await FlowLyApiService.instance.eraseProfile(uid, token);
        if (!isCurrentUser(uid)) {
          throw const FormatException('Войдите заново.');
        }
      }
      final headers = {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };
      final response =
          await (deleteAccount
                  ? http.delete(
                      _endpoint.resolve('account-data'),
                      headers: headers,
                    )
                  : http.post(
                      _endpoint,
                      headers: headers,
                      body: jsonEncode({'clear_recent': true}),
                    ))
              .timeout(const Duration(seconds: 60));
      if (response.statusCode != (deleteAccount ? 204 : 200) ||
          !isCurrentUser(uid)) {
        throw const FormatException(
          'Сервер не подтвердил удаление. Попробуйте ещё раз.',
        );
      }
      if (deleteAccount) {
        try {
          await user.delete();
        } catch (_) {
          throw const FormatException(
            'Публикации и библиотека на сервере удалены. Firebase не подтвердил удаление аккаунта. Повторите попытку.',
          );
        }
        await selectUser();
        await ListeningStats.instance.erase(uid);
        await _player._eraseLocalHistory(_store, uid);
        await _store.setString('library.cache.$uid', '{}');
        await _store.setString('library.synced.$uid', '{}');
        status.value = '';
      } else {
        _player._recentlyPlayed.clear();
        _player._quickSkips.clear();
        _player._refreshRecommendations();
        _player._libraryRestored();
        await _player._persistHistory();
        final key = 'library.synced.$uid';
        final synced = _read(key)..['recent'] = {};
        final epoch = int.tryParse(response.headers[_epochHeader] ?? '');
        if (epoch != null) synced['recent_epoch'] = epoch;
        await _store.setString(key, jsonEncode(synced));
      }
    } finally {
      _running = false;
      if (_changed) {
        _changed = false;
        unawaited(refresh());
      }
    }
  }

  Future<void> refresh({bool force = true}) async {
    final uid = _uid;
    final user = FlowLyFirebase.auth?.currentUser;
    if (uid == null || user == null || uid != user.uid) return;
    if (_running) {
      _changed = true;
      return;
    }
    _pending?.cancel();
    final generation = _generation;
    final key = 'library.synced.$uid';
    _running = true;
    try {
      final local = _snapshot();
      final previous = _read(key);
      final delta = libraryChanges(previous, local);
      if (!force && delta.isEmpty) return;
      status.value = 'Синхронизация…';
      final token = await user.getIdToken();
      if (generation != _generation) return;
      if (token == null) throw const FormatException();
      Future<http.Response> post(int epoch) => http
          .post(
            _endpoint,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              _epochHeader: '$epoch',
            },
            body: jsonEncode(delta),
          )
          .timeout(const Duration(seconds: 60));
      final epoch = previous['recent_epoch'] as int? ?? 0;
      var response = await post(epoch);
      final currentEpoch = int.tryParse(response.headers[_epochHeader] ?? '');
      if (response.statusCode == 409 && currentEpoch != null) {
        if (generation != _generation ||
            FlowLyFirebase.auth?.currentUser?.uid != uid) {
          return;
        }
        // No known baseline means the initial import may be an old snapshot.
        if (previous['recent'] == null) delta.remove('recent');
        response = await post(currentEpoch);
      }
      if (generation != _generation ||
          FlowLyFirebase.auth?.currentUser?.uid != uid) {
        return;
      }
      if (response.statusCode != 200) throw const FormatException();
      final remote = jsonDecode(utf8.decode(response.bodyBytes)) as LibraryData;
      remote['recent_epoch'] =
          int.tryParse(response.headers[_epochHeader] ?? '') ?? epoch;
      if (remote['artists'] is! List ||
          remote['favorites'] is! Map ||
          remote['recent'] is! Map) {
        throw const FormatException();
      }
      if (libraryChanges(local, _snapshot()).isNotEmpty) {
        // Rebase any edits made while the network request was in flight.
        local['recent_epoch'] = remote['recent_epoch'];
        await _store.setString(key, jsonEncode(local));
        _changed = true;
        return;
      }
      await _restore(remote);
      await _store.setString(key, jsonEncode(remote));
      if (generation == _generation) {
        status.value = 'Библиотека синхронизирована';
      }
    } catch (_) {
      if (generation == _generation) {
        status.value = 'Изменения на телефоне. Повторим синхронизацию позже.';
        _pending = Timer(const Duration(minutes: 2), refresh);
      }
    } finally {
      _running = false;
      if (_changed) {
        _changed = false;
        unawaited(refresh());
      }
    }
  }
}
