import 'package:flowly/features/rooms/room_picker.dart';
import 'package:flowly/features/rooms/room_service.dart';
import 'package:flowly/features/rooms/room_stage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -1200),
      );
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
    await tester.tap(find.text('Участники'));
    await tester.pump();
    expect(find.text('Закрыть комнату'), findsOneWidget);
  });
}
