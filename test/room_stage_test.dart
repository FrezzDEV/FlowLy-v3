import 'dart:io';
import 'package:flowly/core/data/lyrics/lrclib_service.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowly/features/rooms/room_picker.dart';
import 'package:flowly/features/rooms/room_service.dart';
import 'package:flowly/features/rooms/room_stage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('guest lyrics follow the shared track and stay centered', (
    tester,
  ) async {
    final service = LrclibService.instance;
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('room-lyrics');
      service.debugDirectory = directory;
      try {
        for (final id in [7, 8]) {
          var hash = 0x811c9dc5;
          for (final byte in 'deezer:$id'.codeUnits) {
            hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
          }
          await File(
            '${directory.path}/${hash.toRadixString(16)}_8.json',
          ).writeAsString(
            encodeLyrics(TrackLyrics(plain: 'Verse $id', synced: const [])),
          );
          await service.fetch(
            deezerId: id,
            title: 'Song $id',
            artist: 'Singer',
            album: '',
            duration: Duration.zero,
          );
        }
      } finally {
        service.debugDirectory = null;
        await directory.delete(recursive: true);
      }
    });
    addTearDown(service.debugForget);
    for (final id in [7, 8]) {
      final room = RoomState.fromJson({
        'code': 'ABC234',
        'track': {'title': 'Song $id', 'artist': 'Singer', 'deezerId': id},
      });
      await tester.pumpWidget(MaterialApp(home: RoomStage(room: room)));
      if (id == 7) await tester.tap(find.text('Текст'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.text('Verse $id')).textAlign,
        TextAlign.center,
      );
      if (id == 8) expect(find.text('Verse 7'), findsNothing);
    }
  });

  testWidgets(
    'room follows the cover and keeps the last row above the button',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final id in ['first', 'next']) {
        final room = RoomState.fromJson({
          'code': 'ABC234',
          'track': {
            'title': id,
            'artist': 'Singer',
            'imageUrl': 'https://example.org/$id.jpg',
          },
          'upcoming': [
            for (var i = 0; i < 10; i++)
              {'title': 'Track $i', 'artist': 'Artist'},
          ],
        });
        await tester.pumpWidget(MaterialApp(home: RoomStage(room: room)));
        expect(
          find.image(NetworkImage('https://example.org/$id.jpg')),
          findsOneWidget,
        );
      }
      final button = find.text('Добавить трек');
      final before = tester.getCenter(button);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1200));
      await tester.pumpAndSettle();
      expect(tester.getCenter(button), before);
      expect(
        tester.getBottomLeft(find.text('Track 9')).dy,
        lessThan(before.dy - 23),
      );
    },
  );

  testWidgets(
    'small room shows real guest credits, picker, and member controls',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final room = RoomState.fromJson({
        'code': 'K7M4Q2',
        'playing': true,
        'position_ms': 102000,
        'members': [
          {'name': 'Лера', 'host': true},
          {'name': 'Антон'},
          {'name': 'Гость'},
          {'name': 'Таня'},
        ],
        'track': {
          'artist': 'Север',
          'title': 'Очень длинное название трека' * 3,
          'duration': 266,
        },
        'upcoming': [
          {'artist': 'После дождя', 'title': 'Пульс', 'roomAddedBy': '@Антон'},
          {'artist': 'Линии', 'title': 'Рядом'},
        ],
      });
      await tester.pumpWidget(MaterialApp(home: RoomStage(room: room)));
      await tester.pumpAndSettle();
      expect(find.text('1:42'), findsOneWidget);
      expect(find.text('4:26'), findsOneWidget);
      expect(find.text('Антон'), findsOneWidget);
      expect(find.byType(ReorderableDelayedDragStartListener), findsNothing);
      expect(tester.getCenter(find.text('Участники')).dx, closeTo(160, 1));
      expect(
        tester.getCenter(find.text('Очередь')).dx +
            tester.getCenter(find.text('Текст')).dx,
        closeTo(320, 1),
      );
      expect(find.text('Лера'), findsOneWidget);
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
      await tester.tap(find.text('Добавить трек'));
      await tester.pumpAndSettle();
      expect(find.byType(RoomPicker), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Участники'));
      await tester.pumpAndSettle();
      expect(find.text('Ведущий'), findsOneWidget);
      expect(find.text('Выйти из комнаты'), findsOneWidget);
      await tester.tap(find.text('Очередь'));
      await tester.pumpAndSettle();
      expect(find.text('Пульс'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('host can start an empty queue, invite, and close the room', (
    tester,
  ) async {
    final room = RoomState.fromJson({
      'code': 'ABC234',
      'is_host': true,
      'members': [
        {'name': 'Нина', 'host': true},
      ],
    });
    await tester.pumpWidget(MaterialApp(home: RoomStage(room: room)));
    await tester.pumpAndSettle();
    expect(find.text('1 слушает'), findsOneWidget);
    expect(find.text('Позвать'), findsOneWidget);
    expect(find.text('В очереди пока нет треков'), findsOneWidget);
    await tester.tap(find.text('Текст'));
    await tester.pump();
    expect(find.text('Сейчас ничего не играет'), findsOneWidget);
    await tester.tap(find.text('Участники'));
    await tester.pump();
    expect(find.text('Закрыть комнату'), findsOneWidget);
  });

  testWidgets(
    'host drags a song then plays another without losing the skipped songs',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(380, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final player = PlayerController.instance;
      player.debugStartPlayback = (_) async => null;
      addTearDown(() => player.debugStartPlayback = null);
      final songs = [
        for (final title in [
          'Now',
          'One',
          'Two',
          'Three',
          'Four',
          'Five',
          'Six',
          'Seven',
          'Eight',
        ])
          PlayerTrack(
            title: title,
            artist: 'Singer',
            color: Colors.black,
            icon: Icons.music_note,
            duration: const Duration(minutes: 3),
          ),
      ];
      await player.playTrack(songs.first, queue: songs);
      final room = RoomState.fromJson({'is_host': true, 'code': 'ABC234'});
      await tester.pumpWidget(MaterialApp(home: RoomStage(room: room)));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -220));
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(
        tester.getCenter(find.text('One')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      for (var i = 0; i < 7; i++) {
        await drag.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 32));
      }
      await tester.pump(const Duration(milliseconds: 350));
      await drag.up();
      await tester.pumpAndSettle();
      expect(player.queue.take(4).map((t) => t.title), [
        'Now',
        'Two',
        'One',
        'Three',
      ]);
      await tester.tap(find.text('Three'));
      await tester.pumpAndSettle();
      expect(player.currentTrack.title, 'Three');
      expect(player.queue.take(3).map((t) => t.title), ['Three', 'Two', 'One']);
      expect(tester.takeException(), isNull);
    },
  );
}
