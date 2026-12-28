import 'dart:convert';
import 'dart:io';
import 'package:flowly/features/links/flow_link.dart';
import 'package:flowly/features/player/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const t = PlayerTrack(
    title: 'Песня',
    artist: 'Автор',
    duration: Duration(seconds: 183),
    icon: Icons.music_note,
    color: Colors.black,
    deezerId: 123,
    localAudioPath: '/private/file',
    previewUrl: 'https://private',
    imageUrl: 'https://private/image',
  );
  test('routes only valid destinations on verified domains', () {
    for (final kind in LinkKind.values) {
      final link = FlowLink(kind, kind == LinkKind.room ? 'abc123' : '123');
      expect(FlowLink.parse(link.uri)?.kind, kind);
      expect(
        FlowLink.parse(
          link.uri.replace(host: 'flowly-751a7.firebaseapp.com'),
        )?.kind,
        kind,
      );
    }
    expect(
      FlowLink.track(t).toString(),
      'https://flowly-751a7.web.app/track/123',
    );
    for (final path in [
      'artist/0',
      'playlist/shared',
      'room/abc',
      'room/123456/more',
      'track/-7',
      'other/123',
    ]) {
      expect(FlowLink.parse(Uri.https(FlowLink.host, '/$path')), isNull);
    }
    expect(
      FlowLink.parse(
        Uri.parse('https://flowly-751a7.web.app.example.com/room/abc123'),
      ),
      isNull,
    );
  });
  test('playlist carries only shareable metadata', () async {
    final uri = FlowLink.snapshot(LinkKind.playlist, 'Дома', [t])!;
    final plain = utf8.decode(
      zlib.decode(base64Url.decode(base64Url.normalize(uri.fragment))),
    );
    expect(plain, isNot(contains('private')));
    final data = await FlowLink.parse(Uri.parse(uri.toString()))!.unpack();
    expect(data.name, 'Дома');
    expect(data.tracks.single.title, t.title);
    expect(data.tracks.single.duration, t.duration);
    expect(data.tracks.single.deezerId, t.deezerId);
    expect(data.tracks.single.localAudioPath, isNull);
    expect(
      FlowLink.snapshot(LinkKind.playlist, 'Дома', List.filled(501, t)),
      isNull,
    );
  });
  test('invalid or oversized snapshots are rejected', () async {
    for (final fragment in [
      '!',
      base64Url
          .encode(zlib.encode(List.filled(300000, 65)))
          .replaceAll('=', ''),
    ]) {
      await expectLater(
        FlowLink(LinkKind.playlist, 'shared', fragment).unpack(),
        throwsFormatException,
      );
    }
  });
}
