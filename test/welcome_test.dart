import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowly/features/auth/welcome.dart';
import 'package:flowly/features/auth/black_hole.dart';

void main() {
  testWidgets('welcome actions, Apple notice and looping artwork', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final actions = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Welcome(
        onCreate: () => actions.add('register'),
        onLogin: () => actions.add('login'),
        onGoogle: () => actions.add('google'),
      ),
    ));
    expect(find.byType(BlackHole), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await tester.pump(const Duration(seconds: 16));
    await tester.pump(const Duration(milliseconds: 75));
    await tester.tap(find.text('Создать аккаунт'));
    await tester.tap(find.text('Войти'));
    await tester.tap(find.byTooltip('Войти через Google'));
    await tester.tap(find.byTooltip('Войти через Apple'));
    await tester.pump();
    expect(actions, ['register', 'login', 'google']);
    expect(find.text('Вход через Apple пока недоступен'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion renders a still black hole', (tester) async {
    await tester.pumpWidget(const MediaQuery(
      data: MediaQueryData(disableAnimations: true),
      child: BlackHole(),
    ));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
