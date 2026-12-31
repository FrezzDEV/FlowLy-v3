import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flowly/features/settings/exclusion_choice.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget row({bool still = false, String tag = 'speed_up'}) {
    var checked = false;
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Material(
          child: Center(
            child: StatefulBuilder(
              builder: (context, update) => ExclusionChoice(
                tag: tag,
                title: tag,
                selected: checked,
                onTap: () => update(() => checked = !checked),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('the hare hops and a second tap reverses selection', (
    tester,
  ) async {
    await tester.pumpWidget(row());
    final hare = find.byIcon(CupertinoIcons.hare);
    final start = tester.getCenter(hare);
    await tester.tap(find.text('speed_up'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(tester.getCenter(hare).dy, lessThan(start.dy - 3));
    await tester.tap(hare);
    await tester.pumpAndSettle();
    expect(tester.getCenter(hare), start);
    expect(find.byIcon(CupertinoIcons.check_mark_circled_solid), findsNothing);
  });

  testWidgets('reduced motion updates the check immediately', (tester) async {
    await tester.pumpWidget(row(still: true, tag: 'hardstyle'));
    await tester.tap(find.text('hardstyle'));
    await tester.pump();
    expect(
      find.byIcon(CupertinoIcons.check_mark_circled_solid),
      findsOneWidget,
    );
    expect(find.byIcon(CupertinoIcons.circle), findsNothing);
    await tester.tap(find.text('hardstyle'));
    await tester.pump();
    expect(find.byIcon(CupertinoIcons.check_mark_circled_solid), findsNothing);
  });
}
