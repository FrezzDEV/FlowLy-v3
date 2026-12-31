import 'package:flowly/features/settings/glass_art.dart';
import 'package:flowly/app.dart';
import 'package:flowly/core/firebase/flowly_firebase.dart';
import 'package:flowly/features/player/draggable_player.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/core/settings/playback_settings.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:shared_preferences/shared_preferences.dart';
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
  List<UserInfo> get providerData => [_Login()];
  @override
  UserMetadata get metadata => UserMetadata(null, null);
  @override
  String get uid => 'demo';
  @override
  bool get isAnonymous => false;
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

class _Login extends Fake implements UserInfo {
  @override
  String get providerId => 'password';
  @override
  String get email => 'test@example.org';
  @override
  String? get photoURL => null;
}

class _Auth extends Fake implements FirebaseAuth {
  @override
  final currentUser = _Profile();
  @override
  Stream<User?> userChanges() => const Stream.empty();
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
}

void main() {
  testWidgets('settings keep main navigation and hide playback controls', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() {
      FlowLyFirebase.testAuth = null;
      return tester.binding.setSurfaceSize(null);
    });
    SharedPreferences.setMockInitialValues({});
    FlowLyFirebase.testAuth = _Auth();
    PlayerController.catalog = [
      const PlayerTrack(
        title: 'Midnight Flow',
        artist: 'Unknown Artist',
        color: Color(0xff954173),
        icon: Icons.music_note,
        duration: Duration(minutes: 3),
      ),
    ];
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(key: key, child: const FlowLyApp()),
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.settings_rounded),
      ),
    );
    Future<void> frame() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
    }

    await frame();
    expect(find.byType(AccountScreen), findsOneWidget);
    expect(find.text('Подключённые аккаунты'), findsNothing);
    expect(find.text('Синхронизировать сейчас'), findsNothing);
    final scroll = find
        .descendant(
          of: find.byKey(const ValueKey('settings-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    for (final label in [
      'Изменить фото',
      'Фото и никнейм',
      'Рекомендации',
      'Не рекомендовать',
      'Статистика',
      'Воспроизведение',
      'Офлайн',
      'Уведомления',
      'Внешний вид',
      'Язык',
      'Резервная копия',
      'О приложении',
      'Вход и безопасность',
      'Устройства и сеансы',
      'Данные и история',
      'Скачать свои данные',
      'Управление историей',
      'Выйти из аккаунта',
      'Удалить аккаунт',
    ]) {
      final target = label == 'Изменить фото'
          ? find.byIcon(CupertinoIcons.camera)
          : find.text(label);
      await tester.scrollUntilVisible(target, 150, scrollable: scroll);
      await frame();
      if (label == 'Выйти из аккаунта') {
        expect(find.text('Поддержка проекта'), findsNothing);
        expect(find.text('Поддержать FlowLy'), findsNothing);
      }
      await tester.tap(target);
      await frame();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget, reason: label);
      expect(find.byType(DraggableView), findsNothing, reason: label);
      expect(find.byTooltip('Назад'), findsOneWidget, reason: label);
      if ([
        'Изменить фото',
        'Фото и никнейм',
        'Выйти из аккаунта',
      ].contains(label)) {
        expect(find.byType(BlackHole), findsNothing);
      }
      if (label == 'Статистика' || label == 'О приложении') {
        final bounds = tester.getRect(find.byType(BlackHole));
        expect(bounds.left, 0);
        expect(bounds.right, 320);
        expect(bounds.height, greaterThanOrEqualTo(320 / 1.5));
        expect(find.text('Лицензии'), findsNothing);
      }
      if (label == 'Устройства и сеансы') {
        expect(tester.widget<GlassArt>(find.byType(GlassArt)).art, Glass.link);
        expect(find.text('Способы входа'), findsOneWidget);
        expect(find.text('Подключить Google'), findsOneWidget);
        expect(find.text('Выйти на этом устройстве'), findsOneWidget);
      }
      if (label == 'Данные и история') {
        expect(find.text('Синхронизировать сейчас'), findsNothing);
        expect(find.byTooltip('Обновить данные'), findsOneWidget);
      }
      if (label == 'Вход и безопасность') {
        for (final (tab, title) in [
          ('Пароль', 'Пароль аккаунта'),
          ('2FA', 'Двухфакторная аутентификация'),
          ('Почта', 'Текущий адрес'),
        ]) {
          await tester.ensureVisible(find.text(tab));
          await tester.tap(find.text(tab));
          await frame();
          if (tab != 'Пароль') {
            expect(find.text(title), findsOneWidget);
          } else {
            expect(
              find.text('Пароль аккаунта').evaluate().isNotEmpty ||
                  find.text('Сброс пароля').evaluate().isNotEmpty,
              isTrue,
            );
          }
        }
      }
      if (label == 'Внешний вид') {
        final previewHeight =
            tester.getTopLeft(find.text('Мини-плеер').last).dy -
            tester.getBottomLeft(find.text('Предпросмотр')).dy;
        expect(previewHeight, lessThan(190));
        await tester.ensureVisible(find.text('Отдельная карточка'));
        await tester.tap(find.text('Отдельная карточка'));
        await frame();
        expect(PlaybackSettings.instance.floating, isTrue);
        await tester.tap(find.text('Вместе с панелью'));
        await frame();
        expect(PlaybackSettings.instance.floating, isFalse);
      }
      await tester.binding.handlePopRoute();
      await frame();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(tester.takeException(), isNull, reason: label);
    }

    await tester.ensureVisible(find.text('Удалить аккаунт'));
    await tester.tap(find.text('Удалить аккаунт'));
    await frame();
    await tester.tap(
      find
          .descendant(
            of: find.byType(NavigationBar),
            matching: find.byIcon(Icons.home_rounded),
          )
          .first,
    );
    await frame();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(find.byType(DraggableView), findsOneWidget);
  });
}
