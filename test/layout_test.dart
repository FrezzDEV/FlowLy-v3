import 'package:flowly/features/library/catalog_collection_screen.dart';
import 'package:flowly/features/player/vertical_track_label.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flowly/design_system/style.dart' as style;
import 'package:flowly/app.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/draggable_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('phone layout and album art geometry', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    await tester.runAsync(() async {
      final loader = FontLoader(style.appFont);
      if (style.defaultStyle) {
        final root =
            Platform.environment['FLUTTER_ROOT'] ??
            File(
              Platform.resolvedExecutable,
            ).parent.parent.parent.parent.parent.parent.path;
        loader.addFont(
          File(
            '$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
          ).readAsBytes().then(ByteData.sublistView),
        );
      } else {
        loader.addFont(rootBundle.load('assets/fonts/${style.appFont}.ttf'));
      }
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await loader.load();
      await icons.load();
    });
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(key: key, child: const FlowLyApp()),
    );
    Future<void> capture(String name) async {
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final node =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await node.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          'build/${style.target}-$name.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await capture('home');
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    for (final (icon, label) in [
      (Icons.favorite_rounded, 'Избранное'),
      (Icons.download_rounded, 'Загрузки'),
    ]) {
      expect(
        tester.getBottomLeft(find.byIcon(icon).first).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.text(label).first).dy),
      );
    }
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.view.physicalSize = const Size(360, 780);
    final player = PlayerController.instance;
    player.debugStartPlayback = (_) async => null;
    await player.playTrack(
      const PlayerTrack(
        title: 'Северное сияние',
        artist: 'Пример',
        color: Color(0xff604193),
        icon: Icons.graphic_eq_rounded,
        duration: Duration(minutes: 3),
      ),
    );
    await tester.pump();
    draggablePlayerKey.currentState!.open();
    await capture('player');
    tester.view.physicalSize = const Size(320, 640);
    await tester.pump();
    await capture('compact');
    final queue = tester.getRect(find.byTooltip('Очередь'));
    expect(queue.bottom, lessThanOrEqualTo(640));

    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    await tester.pump();
    final title = find.descendant(
      of: find.byType(VerticalTrackLabel),
      matching: find.text('Северное сияние'),
    );
    expect(tester.getSize(title).height, greaterThanOrEqualTo(72));
    expect(
      tester.getBottomLeft(title).dy,
      lessThanOrEqualTo(
        tester.getTopLeft(find.byKey(const ValueKey('big-player-artist'))).dy,
      ),
    );
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.view.physicalSize = const Size(360, 780);
    await tester.pumpWidget(
      MaterialApp(
        home: CatalogCollectionScreen(
          title: 'Альбом',
          tracks: [player.currentTrack],
        ),
      ),
    );
    final play = tester.renderObject<RenderParagraph>(find.text('Слушать'));
    expect(play.didExceedMaxLines, isFalse);
    expect(play.size.height, lessThan(36));
    await tester.pumpWidget(const SizedBox());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
