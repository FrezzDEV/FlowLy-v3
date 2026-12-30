import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import '../player/models.dart';

enum LinkKind { track, artist, playlist, room }

class FlowLink {
  const FlowLink(this.kind, this.id, [this.payload = '']);
  static const host = 'flowly-751a7.web.app';
  static const _maxBytes = 256 * 1024;
  static const _maxLength = 32768;
  static final _video = RegExp(r'^[a-zA-Z0-9_-]{11}$');
  final LinkKind kind;
  final String id;
  final String payload;

  Uri get uri => Uri.https(
    host,
    '/${kind.name}/$id',
  ).replace(fragment: payload.isEmpty ? null : payload);

  static FlowLink? parse(Uri url) {
    if (url.scheme != 'https' ||
        url.userInfo.isNotEmpty ||
        url.port != 443 ||
        !{host, 'flowly-751a7.firebaseapp.com'}.contains(url.host) ||
        url.toString().length > _maxLength) {
      return null;
    }
    final parts = url.pathSegments;
    if (parts.length != 2) return null;
    final id = parts.last;
    final numeric = RegExp(r'^[1-9][0-9]{0,17}$').hasMatch(id);
    final data = url.fragment;
    switch (parts.first) {
      case 'artist':
        return numeric ? FlowLink(LinkKind.artist, id) : null;
      case 'room':
        return RegExp(r'^[A-Za-z0-9]{6}$').hasMatch(id)
            ? FlowLink(LinkKind.room, id.toUpperCase())
            : null;
      case 'track':
        if (numeric) return FlowLink(LinkKind.track, id);
        if (id == 'shared' && data.isNotEmpty) {
          return FlowLink(LinkKind.track, id, data);
        }
      case 'playlist':
        if (numeric) return FlowLink(LinkKind.playlist, id);
        if (id == 'shared' && data.isNotEmpty) {
          return FlowLink(LinkKind.playlist, id, data);
        }
    }
    return null;
  }

  static Uri? track(PlayerTrack t) {
    // FlowLy uses 19-digit local IDs for YouTube Music entries. Only
    // genuine Deezer IDs can be resolved from a numeric /track/ link.
    final id = t.deezerId;
    if (id != null && id > 0 && id.toString().length <= 18) {
      return FlowLink(LinkKind.track, '$id').uri;
    }
    return snapshot(LinkKind.track, t.title, [t]);
  }

  // A fragment stays on the receiving device. Only include public catalog
  // fields, never local paths, audio URLs or arbitrary remote artwork URLs.
  static Uri? snapshot(LinkKind kind, String name, List<PlayerTrack> tracks) {
    if (tracks.length > 500 || name.trim().isEmpty || name.length > 512) {
      return null;
    }
    final rows = <List<Object?>>[];
    for (final t in tracks) {
      if (t.title.trim().isEmpty ||
          t.title.length > 512 ||
          t.artist.trim().isEmpty ||
          t.artist.length > 512) {
        return null;
      }
      final cover = RegExp(
        r'/cover/([a-fA-F0-9]{32})/',
      ).firstMatch(t.imageUrl ?? '')?.group(1);
      rows.add([
        t.title,
        t.artist,
        t.duration.inSeconds.clamp(0, 86400),
        (t.deezerId ?? 0) > 0 ? t.deezerId : null,
        _video.hasMatch(t.videoId ?? '') ? t.videoId : null,
        cover,
      ]);
    }
    final bytes = utf8.encode(jsonEncode([1, name, rows]));
    if (bytes.length > _maxBytes) return null;
    final encoded = base64Url.encode(zlib.encode(bytes)).replaceAll('=', '');
    final link = FlowLink(kind, 'shared', encoded).uri;
    return link.toString().length <= _maxLength ? link : null;
  }

  Future<({String name, List<PlayerTrack> tracks})> unpack() async {
    const invalid = FormatException('Ссылка повреждена или устарела.');
    if (payload.length > _maxLength ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(payload)) {
      throw invalid;
    }
    final bytes = <int>[];
    await for (final part in Stream<List<int>>.value(
      base64Url.decode(base64Url.normalize(payload)),
    ).transform(zlib.decoder)) {
      if (part.length + bytes.length > _maxBytes) throw invalid;
      bytes.addAll(part);
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! List || data.length != 3 || data[0] != 1 || data[2] is! List) {
      throw invalid;
    }
    String checked(dynamic v) {
      if (v is! String || v.trim().isEmpty || v.length > 512) throw invalid;
      return v.trim();
    }

    final rows = data[2] as List;
    if (rows.length > 500 || (kind == LinkKind.track && rows.length != 1)) {
      throw invalid;
    }
    final tracks = <PlayerTrack>[];
    for (final row in rows) {
      if (row is! List ||
          row.length != 6 ||
          row[2] is! int ||
          row[2] < 0 ||
          row[2] > 86400 ||
          (row[3] != null && (row[3] is! int || row[3] <= 0)) ||
          (row[4] != null && !_video.hasMatch(checked(row[4]))) ||
          (row[5] != null &&
              !RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(checked(row[5])))) {
        throw invalid;
      }
      tracks.add(
        PlayerTrack(
          title: checked(row[0]),
          artist: checked(row[1]),
          duration: Duration(seconds: row[2]),
          deezerId: row[3],
          videoId: row[4],
          imageUrl: row[5] == null
              ? null
              : 'https://e-cdns-images.dzcdn.net/images/cover/${row[5]}/500x500-000000-80-0-0.jpg',
          color: const Color(0xff343943),
          icon: Icons.music_note_rounded,
        ),
      );
    }
    return (name: checked(data[1]), tracks: tracks);
  }
}
