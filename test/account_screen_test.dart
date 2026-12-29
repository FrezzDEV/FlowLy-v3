import 'package:firebase_auth/firebase_auth.dart';
import 'package:flowly/features/auth/account_screen.dart';
import 'package:flowly/features/auth/black_hole.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Factors extends Fake implements MultiFactor {
  @override
  Future<List<MultiFactorInfo>> getEnrolledFactors() async => [];
}

class _Profile extends Fake implements User {
  @override
  List<UserInfo> get providerData => [];
  @override
  String get uid => 'demo';
  @override
  String? displayName = 'FrezzDEV';
  @override
  String? get photoURL => null;
  @override
  String get email => 'test@example.org';
  @override
  bool get emailVerified => false;
  @override
  MultiFactor get multiFactor => _Factors();
  @override
  Future<void> updateDisplayName(String? value) async {
    displayName = value;
  }
}

Widget _page(_Profile user) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: ThemeData.dark().copyWith(
    textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Roboto'),
  ),
  home: AccountScreen(
    user: user,
    googleCredential: () => throw StateError('No login expected'),
    signOut: () => throw StateError('No logout expected'),
  ),
);

void main() {
  testWidgets(
    'account shows real profile, edits its name and confirms deletion',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final user = _Profile();
      await tester.pumpWidget(_page(user));
      await tester.pump();
      expect(find.byType(BlackHole), findsOneWidget);
      final title = tester.getRect(find.text('Настройки'));
      expect(tester.getRect(find.byType(BlackHole)).overlaps(title), isTrue);
      expect(find.text('FrezzDEV'), findsNWidgets(2));
      expect(find.text('Вход и безопасность'), findsOneWidget);
      expect(find.byTooltip('Изменить никнейм'), findsNothing);
      await tester.tap(find.text('Фото и никнейм'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byType(TextFormField), 'Alex');
      await tester.ensureVisible(find.text('Сохранить'));
      await tester.pump();
      await tester.tap(find.text('Сохранить'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(user.displayName, 'Alex');
      expect(find.text('Alex'), findsNWidgets(2));
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Удалить аккаунт'));
      await tester.pump();
      expect(find.text('Подтвердить вход'), findsOneWidget);
      await tester.ensureVisible(find.text('Отмена'));
      await tester.pump();
      await tester.tap(find.text('Отмена'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('narrow phone supports scrolling and long names', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _page(_Profile()..displayName = 'Пользователь с длинным именем'),
    );
    expect(find.text('Настройки').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Назад'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, -1000));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Управление аккаунтом'), findsOneWidget);
    expect(find.text('Настройки').hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
