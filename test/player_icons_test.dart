import 'dart:ui' as ui;

import 'package:flowly/features/player/player_icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _frame = ValueKey('icon_frame');

Widget _host(Widget icon, {bool still = false}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Center(
      child: RepaintBoundary(
        key: _frame,
        child: SizedBox.square(dimension: 44, child: Center(child: icon)),
      ),
    ),
  ),
);

// Sample the painted silhouette at 2x, including the padding around the icon.
Future<Set<int>> _pixels(WidgetTester tester) async {
  final frame = tester.renderObject<RenderRepaintBoundary>(find.byKey(_frame));
  return (await tester.runAsync(() async {
    final image = await frame.toImage(pixelRatio: 2);
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    image.dispose();
    return {
      for (var i = 3; i < data.lengthInBytes; i += 4)
        if (data.getUint8(i) > 16) i ~/ 4,
    };
  }))!;
}

void main() {
  testWidgets('heart stays centered and reverses mid-pulse', (tester) async {
    Widget heart(bool liked) =>
        _host(FavoriteIcon(liked: liked, ink: Colors.white));
    await tester.pumpWidget(heart(false));
    final outline = await _pixels(tester);
    const center = 44 * 88 + 44;
    expect(outline, isNot(contains(center)));
    await tester.pumpWidget(heart(true));
    await tester.pump(const Duration(milliseconds: 140));
    final pulse = await _pixels(tester);
    expect(pulse, contains(center));
    final xs = pulse.map((i) => i % 88).toList()..sort();
    expect(xs.first + xs.last, closeTo(87, 1));
    await tester.pumpWidget(heart(false));
    expect(await _pixels(tester), pulse);
    await tester.pumpAndSettle();
    expect(await _pixels(tester), outline);
  });

  testWidgets('delete stays within 24dp and finishes on the download arrow', (
    tester,
  ) async {
    Widget icon(DlState state) =>
        _host(PlayerDownloadIcon(state: state, ink: Colors.white));
    await tester.pumpWidget(icon(DlState.idle));
    final arrow = await _pixels(tester);
    await tester.pumpWidget(icon(DlState.done));
    await tester.pumpAndSettle();
    final checked = await _pixels(tester);
    expect(checked, isNot(arrow));
    await tester.pumpWidget(icon(DlState.idle));
    for (var i = 1; i <= 20; i++) {
      await tester.pump(const Duration(milliseconds: 36));
      final frame = await _pixels(tester);
      expect(frame, isNotEmpty);
      expect(
        frame.every(
          (p) => p % 88 >= 20 && p % 88 < 68 && p ~/ 88 >= 20 && p ~/ 88 < 68,
        ),
        isTrue,
        reason: 'frame $i',
      );
      if (i >= 5) expect(frame, isNot(checked));
    }
    expect(await _pixels(tester), arrow);
  });

  testWidgets('a new download interrupts deletion and keeps its progress', (
    tester,
  ) async {
    for (final state in [DlState.done, DlState.idle, DlState.busy]) {
      await tester.pumpWidget(
        _host(
          PlayerDownloadIcon(state: state, ink: Colors.white, progress: .5),
        ),
      );
      await tester.pump(const Duration(milliseconds: 180));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('50%'), findsOneWidget);
    await tester.pumpWidget(
      _host(
        const PlayerDownloadIcon(
          state: DlState.busy,
          ink: Colors.white,
          progress: 1,
        ),
      ),
    );
    expect(find.text('100%'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('queue bars stop on pause and respect reduced motion', (
    tester,
  ) async {
    const playing = PlayingBarsIcon(isPlaying: true);
    await tester.pumpWidget(_host(playing));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(_host(const PlayingBarsIcon(isPlaying: false)));
    expect(tester.hasRunningAnimations, isFalse);
    final resting = await _pixels(tester);
    await tester.pumpWidget(_host(playing, still: true));
    expect(tester.hasRunningAnimations, isFalse);
    expect(await _pixels(tester), resting);
    await tester.pumpWidget(_host(playing));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
