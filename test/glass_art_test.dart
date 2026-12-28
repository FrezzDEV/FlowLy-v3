import 'package:flowly/features/settings/glass_art.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'decorative paint is capped on fast screens and respects reduced motion',
    (tester) async {
      Widget art({bool still = false}) => MediaQuery(
        data: MediaQueryData(
          size: const Size(360, 780),
          disableAnimations: still,
        ),
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: GlassArt(Glass.sound),
        ),
      );
      await tester.pumpWidget(art());
      final painter = tester
          .widget<CustomPaint>(find.byType(CustomPaint))
          .painter!;
      var frames = 0;
      void tick() => frames++;
      painter.addListener(tick);
      for (var n = 0; n < 125; n++) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(frames, inInclusiveRange(29, 30));
      await tester.pumpWidget(art(still: true));
      final stopped = frames;
      await tester.pump(const Duration(seconds: 1));
      expect(frames, stopped);
      await tester.pumpWidget(art());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(frames, greaterThan(stopped));
      painter.removeListener(tick);
    },
  );
}
