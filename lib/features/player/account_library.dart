part of 'player_controller.dart';

typedef _Data = Map<String, dynamic>;

/// Only changes since the last successful acknowledgement are sent, so an
/// empty installation never clears a library saved from another phone.
_Data libraryChanges(_Data previous, _Data local) {
  final before = previous['favorites'] as Map? ?? {};
  final after = local['favorites'] as Map;
  final artists = (local['artists'] as List).cast<String>();
  final old = (previous['artists'] as List? ?? []).cast<String>();
  final recent = local['recent'] as Map;
  final prior = (previous['recent'] as Map? ?? {}).keys.toList();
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
    if (recent.isNotEmpty && !listEquals(prior, recent.keys.toList()))
      'recent': recent,
  };
}

class AccountLibrary with WidgetsBindingObserver {
  AccountLibrary._();
  static final instance = AccountLibrary._();
  static final _endpoint = Uri.parse(
    'https://flowly-api-ibmc.onrender.com/api/v1/me/library/sync',
  );
  static const _owner = 'library.active.uid';
  final status = ValueNotifier<String>('');
  final _player = PlayerController.instance;
  late LibraryStore _store;
  String? _uid;
  int _generation = 0;
  Timer? _pending;
  bool _running = false;
  bool _changed = false;
  bool _applying = false;
  Future<void> _switch = Future.value();

  Future<void> start() async {
    final auth = FlowLyFirebase.auth;
    if (auth == null) return;
    try {
      _store = await LibraryStore.getInstance();
      await selectUser();
      auth.authStateChanges().listen((_) {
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
        if (old.isNotEmpty && old != uid) {
          _generation++;
          _uid = null;
          _pending?.cancel();
          await _store.setString(
            'library.cache.$old',
            jsonEncode(_snapshot(local: true)),
          );
          await _restore(_read('library.cache.${uid ?? ""}'), local: true);
        } else if (old.isEmpty && uid != null) {
          final saved = _read('library.cache.$uid');
          if (saved.isNotEmpty) {
            final guest = _snapshot(local: true);
            await _restore({
              'favorites': <String, dynamic>{
                ...saved['favorites'],
                ...guest['favorites'],
              },
              'artists': <String>{
                ...saved['artists'],
                ...guest['artists'],
              }.toList(),
              'recent': <String, dynamic>{
                ...guest['recent'],
                ...saved['recent'],
              },
            }, local: true);
          }
        }
        await _store.setString(_owner, uid ?? '');
        _uid = uid;
        if (uid != null) refresh();
      })
      .catchError((Object _) {
        status.value = 'Не удалось загрузить библиотеку';
      });

  _Data _read(String key) => jsonDecode(_store.getString(key) ?? '{}') as _Data;

  String _key(PlayerTrack track) => track.deezerId != null
      ? 'd${track.deezerId}'
      : track.videoId != null
      ? 'v${track.videoId}'
      : _player._trackKey(track);

  _Data _snapshot({bool local = false}) {
    _Data tracks(Iterable<PlayerTrack> items) => {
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

  Future<void> _restore(_Data data, {bool local = false}) async {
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
    _player._favoriteArtists
      ..clear()
      ..addAll((data['artists'] as List? ?? []).cast<String>());
    _player._artistPool.select(_player._favoriteArtists);
    _player._refreshRecommendations();
    _player._libraryRestored();
    _applying = true;
    try {
      await Future.wait([
        _player._persistPlaylists(),
        _player._persistHistory(),
      ]);
    } finally {
      _applying = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  void save() {
    if (_uid == null || _applying) return;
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
    if (_running)
      throw const FormatException('Дождитесь завершения синхронизации.');
    _pending?.cancel();
    _running = true;
    try {
      final token = await user.getIdToken(true);
      if (token == null || uid != _uid)
        throw const FormatException('Войдите заново.');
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
      if (response.statusCode != (deleteAccount ? 204 : 200) || _uid != uid) {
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
        await _store.setString('library.cache.$uid', '{}');
        await _store.setString('library.synced.$uid', '{}');
        status.value = '';
      } else {
        _player._recentlyPlayed.clear();
        _player._libraryRestored();
        await _player._persistHistory();
        final key = 'library.synced.$uid';
        await _store.setString(key, jsonEncode(_read(key)..['recent'] = {}));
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
      final delta = libraryChanges(_read(key), local);
      if (!force && delta.isEmpty) return;
      status.value = 'Синхронизация…';
      final token = await user.getIdToken();
      if (generation != _generation) return;
      if (token == null) throw const FormatException();
      final response = await http
          .post(
            _endpoint,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(delta),
          )
          .timeout(const Duration(seconds: 60));
      if (generation != _generation ||
          FlowLyFirebase.auth?.currentUser?.uid != uid)
        return;
      if (response.statusCode != 200) throw const FormatException();
      final remote = jsonDecode(utf8.decode(response.bodyBytes)) as _Data;
      if (remote['artists'] is! List ||
          remote['favorites'] is! Map ||
          remote['recent'] is! Map)
        throw const FormatException();
      if (libraryChanges(local, _snapshot()).isNotEmpty) {
        // Rebase any edits made while the network request was in flight.
        await _store.setString(key, jsonEncode(local));
        _changed = true;
        return;
      }
      await _restore(remote);
      await _store.setString(key, jsonEncode(remote));
      if (generation == _generation)
        status.value = 'Библиотека синхронизирована';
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
