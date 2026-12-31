import 'dart:async';
import 'dart:io';
import '../auth/profile_photo.dart';

import 'package:flutter/foundation.dart';

import '../../core/data/api/flowly_api_service.dart';
import '../../core/firebase/flowly_firebase.dart';
import '../player/player_controller.dart';
import '../player/queue_controller.dart' show sameRecording;
import '../player/radio_queue.dart';

/// What the server says about a room.
class RoomState {
  const RoomState({
    required this.code,
    required this.isHost,
    required this.members,
    required this.track,
    required this.upcoming,
    required this.positionMs,
    required this.playing,
    required this.ageMs,
    required this.requests,
  });

  factory RoomState.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> maps(dynamic raw) => [
      if (raw is List)
        for (final item in raw.whereType<Map>())
          Map<String, dynamic>.from(item),
    ];
    int number(dynamic value) => value is num ? value.toInt() : 0;
    return RoomState(
      code: '${json['code'] ?? ''}',
      isHost: json['is_host'] == true,
      members: maps(json['members']),
      track: json['track'] is Map
          ? Map<String, dynamic>.from(json['track'] as Map)
          : null,
      upcoming: maps(json['upcoming']),
      positionMs: number(json['position_ms']),
      playing: json['playing'] == true,
      ageMs: number(json['age_ms']),
      requests: maps(json['requests']),
    );
  }

  final String code;
  final bool isHost;
  final List<Map<String, dynamic>> members;
  final Map<String, dynamic>? track;
  final List<Map<String, dynamic>> upcoming;
  final int positionMs;
  final bool playing;
  final int ageMs;
  final List<Map<String, dynamic>> requests;

  /// Where the host's playback is now.
  Duration get expectedPosition {
    final target = positionMs + (playing ? ageMs : 0);
    final seconds = track?['duration'];
    final end = seconds is int && seconds > 0 ? seconds * 1000 : null;
    return Duration(milliseconds: end != null && end < target ? end : target);
  }
}

/// A member follows the host only when they drift noticeably.
bool needsSeek(Duration local, Duration expected) =>
    (local - expected).inMilliseconds.abs() > 3000;

/// The room this phone is in. The host publishes its playback every few
/// seconds; the others repeat it.
class RoomService extends ChangeNotifier {
  RoomService._();
  static final instance = RoomService._();

  static const _interval = Duration(seconds: 3);

  RoomState? _state;
  File? _localPhoto;
  File? get localPhoto => _localPhoto;
  Timer? _timer;
  bool _busy = false;
  int _session = 0;
  DateTime? _retryAt;
  String? _message;
  final Set<int> _accepted = <int>{};

  final _credits = <String, String>{};
  bool _pausedHere = false;
  bool get pausedHere => _pausedHere;
  String? credit(PlayerTrack track) => _credits[trackTextKey(track)];

  Future<void> togglePlayback() async {
    final room = _state;
    if (room == null) return;
    final player = PlayerController.instance;
    if (room.isHost) {
      await player.togglePlay();
      await sync();
      return;
    }
    _pausedHere = !_pausedHere;
    notifyListeners();
    if (_pausedHere) {
      if (player.isPlaying || player.isResolvingTrack) {
        await player.togglePlay();
      }
    } else {
      await sync();
    }
  }

  RoomState? get state => _state;
  bool get isInRoom => _state != null;
  bool get isGuest => _state != null && !_state!.isHost;

  /// Why the room ended or cannot be reached.
  String? get message => _message;

  Future<void> create() => _enter('');

  Future<void> join(String code) =>
      _enter('/${Uri.encodeComponent(code.trim().toUpperCase())}/join');

  Future<void> _enter(String path) async {
    final session = ++_session;
    _busy = true;
    _retryAt = null;
    // Use the current profile at the moment of joining. Never reuse a name
    // stored by a different account or expose a login address in a room.
    final user = FlowLyFirebase.auth?.currentUser;
    final name = user?.displayName?.trim() ?? '';
    final alias = user == null ? 'Гость' : 'Слушатель';
    final photo = user == null ? null : googlePhoto(user) ?? user.photoURL;
    final body = {
      if (photo != null &&
          photo.length <= 2048 &&
          RegExp(
            r'^https://lh[0-9]+[.]googleusercontent[.]com/',
          ).hasMatch(photo))
        'avatar': photo,
      'name': name.isEmpty || name.contains('@')
          ? alias
          : String.fromCharCodes(name.runes.take(40)).trimRight(),
    };
    try {
      final json = await FlowLyApiService.instance.roomRequest(
        'POST',
        path,
        body,
      );
      if (session != _session) return;
      _message = null;
      _accepted.clear();
      _credits.clear();
      _pausedHere = false;
      _localPhoto = null;
      if (user != null) {
        try {
          final file = await profilePhotoFile(user.uid);
          if (await file.exists() && session == _session) _localPhoto = file;
        } catch (_) {
          // The profile directory is optional, including on a fresh install.
        }
        if (session != _session) return;
      }
      _state = RoomState.fromJson(json);
    } on FlowLyApiException catch (error) {
      if (session != _session) return;
      if (error.statusCode == 409) {
        throw const FlowLyApiException('В комнате нет свободных мест.');
      }
      throw FlowLyApiException(
        error.statusCode == 404
            ? path.isEmpty
                  ? 'Сервер FlowLy ещё не обновлён для комнат.'
                  : 'Комната с таким кодом не найдена.'
            : 'Не удалось связаться с сервером. Попробуйте ещё раз.',
      );
    } catch (_) {
      if (session != _session) return;
      throw const FlowLyApiException(
        'Не удалось связаться с сервером. Попробуйте ещё раз.',
      );
    } finally {
      if (session == _session) _busy = false;
    }
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) => sync());
    notifyListeners();
    unawaited(sync());
  }

  Future<void> leave() async {
    final code = _state?.code;
    _close(null);
    if (code == null) return;
    try {
      await FlowLyApiService.instance.roomRequest('POST', '/$code/leave');
    } catch (_) {
      // The server drops silent members by itself.
    }
  }

  /// A member's suggestion for the shared queue.
  Future<bool> suggest(PlayerTrack track) async {
    final code = _state?.code;
    if (code == null) return false;
    try {
      await FlowLyApiService.instance.roomRequest('POST', '/$code/requests', {
        'track': PlayerController.instance.trackToShared(track),
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> sync() async {
    final current = _state;
    if (current == null || _busy) return;
    if (_retryAt?.isAfter(DateTime.now()) ?? false) return;
    final session = _session;
    _busy = true;
    try {
      final api = FlowLyApiService.instance;
      if (current.isHost) {
        final json = await api.roomRequest(
          'PUT',
          '/${current.code}/state',
          _hostState(),
        );
        if (session != _session) return;
        _state = RoomState.fromJson(json);
        await _takeRequests(_state!, session);
      } else {
        final json = await api.roomRequest('GET', '/${current.code}');
        if (session != _session) return;
        _state = RoomState.fromJson(json);
        await _follow(_state!);
        if (session != _session) return;
        if (json['host_online'] == false) {
          _message = 'Ведущий не в сети. Ждём подключения.';
          notifyListeners();
          return;
        }
      }
      if (session != _session) return;
      _message = null;
      notifyListeners();
    } on FlowLyApiException catch (error) {
      if (session != _session) return;
      if (error.statusCode == 404) {
        _close('Комната закрыта.');
      } else if (error.statusCode == 403) {
        _close('Сеанс завершён. Войдите в комнату заново.');
      } else {
        if (error.retryAfter != null) {
          _retryAt = DateTime.now().add(error.retryAfter!);
        }
        _message = 'Нет связи с комнатой, пробуем снова.';
        notifyListeners();
      }
    } catch (_) {
      if (session != _session) return;
      _message = 'Нет связи с комнатой, пробуем снова.';
      notifyListeners();
    } finally {
      if (session == _session) _busy = false;
    }
  }

  void _close(String? message) {
    _session++;
    _busy = false;
    _retryAt = null;
    _accepted.clear();
    _timer?.cancel();
    _timer = null;
    _state = null;
    _localPhoto = null;
    _credits.clear();
    _pausedHere = false;
    _message = message;
    notifyListeners();
  }

  Map<String, Object?> _hostState() {
    final player = PlayerController.instance;
    final track = player.currentTrack;
    final index = player.currentQueueIndex;
    final next = player.queue.skip(index + 1);
    if (_credits.isNotEmpty) {
      final active = next.map(trackTextKey).toSet();
      _credits.removeWhere((key, _) => !active.contains(key));
    }
    return {
      'track': track.title.isEmpty ? null : player.trackToShared(track),
      'upcoming': [
        if (index >= 0)
          for (final item in next.take(20))
            {
              ...player.trackToShared(item),
              if (credit(item) case final by?) 'roomAddedBy': by,
            },
      ],
      'position_ms': player.position.inMilliseconds,
      'playing': player.isPlaying,
      'accepted': _accepted.take(50).toList(),
    };
  }

  Future<void> _takeRequests(RoomState state, int session) async {
    final waiting = <int>{};
    for (final request in state.requests) {
      final id = (request['id'] as num?)?.toInt();
      if (id == null) continue;
      waiting.add(id);
      if (!_accepted.add(id)) continue;
      final track = PlayerController.instance.trackFromShared(request['track']);
      if (track != null) {
        final by = request['by'];
        if (by is String && by.trim().isNotEmpty) {
          _credits[trackTextKey(track)] = by;
        }
        await PlayerController.instance.addToQueue(track);
        if (session != _session) return;
      }
    }
    // The server has dropped the rest.
    _accepted.retainAll(waiting);
  }

  Future<void> _follow(RoomState state) async {
    final player = PlayerController.instance;
    if (_pausedHere) return;
    final track = player.trackFromShared(state.track);
    if (track == null) {
      if (player.isPlaying || player.isResolvingTrack) {
        await player.togglePlay();
      }
      return;
    }
    final current = player.currentTrack;
    if (!sameRecording(current, track)) {
      if (!state.playing) {
        if (player.isPlaying) await player.togglePlay();
        return;
      }
      final queue = [
        track,
        ...state.upcoming.map(player.trackFromShared).whereType<PlayerTrack>(),
      ];
      unawaited(player.playTrack(track, queue: queue));
      return;
    }
    if (player.isResolvingTrack) return;
    if (state.playing != player.isPlaying) await player.togglePlay();
    if (!identical(_state, state) || _pausedHere) return;
    if (state.playing && needsSeek(player.position, state.expectedPosition)) {
      player.seekTo(state.expectedPosition);
    }
  }
}
