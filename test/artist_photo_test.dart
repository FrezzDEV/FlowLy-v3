import 'dart:async';
import 'dart:ui' as ui;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flowly/features/artist/artist_photo.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Image extends ImageProvider<_Image> {
  final decoded = Completer<ImageInfo>();
  @override
  Future<_Image> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(_Image key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(decoded.future);
}

void main() {
  Widget page(
    Future<ImageProvider?> Function(String) load, {
    String name = 'A',
  }) => MaterialApp(
    home: ArtistPhoto(
      name,
      'https://example.invalid/artist',
      portraitLoader: load,
    ),
  );
  final fallback = find.byType(CachedNetworkImage);
  testWidgets(
    'fallback waits for the full three seconds even on an empty lookup',
    (tester) async {
      await tester.pumpWidget(page((_) async => null));
      await tester.pump(const Duration(milliseconds: 2999));
      expect(fallback, findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      expect(fallback, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('a slow first frame uses the same deadline as lookup', (
    tester,
  ) async {
    final image = _Image();
    await tester.pumpWidget(
      page((_) => Future.delayed(const Duration(seconds: 2), () => image)),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(fallback, findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(fallback, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    image.evict();
  });
  testWidgets('ready portrait wins and an outdated result cannot replace it', (
    tester,
  ) async {
    final lookup = Completer<ImageProvider?>();
    final image = _Image();
    await tester.pumpWidget(page((_) => lookup.future));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(page((_) async => image, name: 'B'));
    await tester.pump();
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.white, BlendMode.src);
    final picture = recorder.endRecording();
    image.decoded.complete(ImageInfo(image: picture.toImageSync(2, 2)));
    picture.dispose();
    await tester.pump();
    await tester.pump();
    lookup.complete(_Image());
    await tester.pump(const Duration(seconds: 4));
    expect(fallback, findsNothing);
    expect(tester.widget<Image>(find.byType(Image)).image, same(image));
    await tester.pumpWidget(const SizedBox());
    await image.evict();
  });
}
