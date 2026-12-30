import 'package:cached_network_image/cached_network_image.dart';
import '../../navigation/main_bar.dart';
import '../settings/detail.dart';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/firebase/flowly_firebase.dart';
import '../../core/version.dart';
import '../../design_system/style.dart' as ui;
import '../player/player_controller.dart';
import '../profile/listening_stats.dart';
import 'black_hole.dart';

part 'account_actions.dart';

String? googlePhoto(User user) {
  for (final profile in user.providerData) {
    final url = profile.photoURL?.trim();
    if (profile.providerId == 'google.com' &&
        url != null &&
        url.startsWith('https://')) {
      return url;
    }
  }
  return null;
}

const settingsHeading = Padding(
  padding: EdgeInsets.fromLTRB(21, 16, 21, 8),
  child: Text('Настройки', style: ui.pageHeading),
);

class AccountScreen extends StatefulWidget {
  const AccountScreen({
    super.key,
    required this.user,
    required this.googleCredential,
    required this.signOut,
    this.sections = const [],
  });
  final List<Widget> sections;
  final User user;
  final Future<AuthCredential> Function() googleCredential;
  final Future<void> Function() signOut;
  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

const _muted = Color(0xffaaaaaa);
const _border = Color(0xff262626);

class _AccountScreenState extends State<AccountScreen>
    with WidgetsBindingObserver {
  User get user => widget.user;
  String get name => user.displayName?.trim().isNotEmpty == true
      ? user.displayName!.trim()
      : 'Слушатель';
  bool get password => user.providerData.any((p) => p.providerId == 'password');
  bool get google => user.providerData.any((p) => p.providerId == 'google.com');
  File? _avatar;
  bool? _mfa;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAvatar();
    _checkProtection();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_working) _reload();
  }

  Future<void> _reload() async {
    try {
      await user.reload();
      if (mounted) await _checkProtection();
    } catch (_) {
      // Keep the last known profile while offline.
    }
  }

  Future<void> _checkProtection() async {
    bool? enabled;
    try {
      enabled = (await user.multiFactor.getEnrolledFactors()).isNotEmpty;
    } catch (_) {
      // This provider or Firebase project may not offer MFA.
    }
    if (mounted) setState(() => _mfa = enabled);
  }

  Future<void> _loadAvatar() async {
    try {
      final file = await _avatarFile();
      if (await file.exists() && mounted) setState(() => _avatar = file);
    } catch (_) {
      // Fall back to the provider's picture.
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await action();
    } on FormatException catch (e) {
      _notice(e.message);
    } on FirebaseAuthException catch (e) {
      _notice(switch (e.code) {
        'invalid-credential' ||
        'wrong-password' ||
        'user-mismatch' => 'Не удалось подтвердить аккаунт.',
        'requires-recent-login' =>
          'Войдите в аккаунт заново и повторите действие.',
        'too-many-requests' => 'Слишком много запросов. Попробуйте позже.',
        'email-already-in-use' ||
        'credential-already-in-use' => 'Этот аккаунт уже используется.',
        'invalid-email' => 'Проверьте адрес электронной почты.',
        'network-request-failed' => 'Проверьте соединение с интернетом.',
        _ => 'Не удалось обновить аккаунт. Попробуйте ещё раз.',
      });
    } on GoogleSignInException catch (e) {
      if (e.code != GoogleSignInExceptionCode.canceled) {
        _notice('Google не подтвердил вход.');
      }
    } catch (_) {
      _notice('Не удалось выполнить действие. Попробуйте ещё раз.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  ImageProvider? _profileImage(File? local) {
    if (local != null) return FileImage(local);
    final url = googlePhoto(user) ?? user.photoURL;
    return url != null && url.startsWith('https://')
        ? CachedNetworkImageProvider(url)
        : null;
  }

  Widget _hero() {
    final photo = _profileImage(_avatar);
    return LayoutBuilder(
      builder: (_, box) {
        final w = box.maxWidth;
        final side = w.clamp(0.0, 480.0).toDouble();
        final radius = w < 350 ? 32.0 : 38.0;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: (w - side) / 2 + side * .058,
              top: 136 - side * .52,
              width: side,
              height: side,
              child: const IgnorePointer(child: BlackHole()),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.transparent,
                      Colors.black54,
                      Colors.black,
                    ],
                    stops: [0, .42, .75, 1],
                  ),
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                settingsHeading,
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 72, 14, 5),
                  child: Row(
                    children: [
                      Semantics(
                        button: true,
                        label: 'Изменить фото',
                        child: InkResponse(
                          onTap: () => _run(_editProfile),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                width: radius * 2,
                                height: radius * 2,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xff090909),
                                  border: Border.all(color: Colors.white54),
                                ),
                                child: ClipOval(
                                  child: photo == null
                                      ? _person()
                                      : Image(
                                          image: photo,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => _person(),
                                        ),
                                ),
                              ),
                              Positioned(
                                right: -2,
                                bottom: -4,
                                child: Container(
                                  width: 29,
                                  height: 29,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.black,
                                      width: 2.5,
                                    ),
                                  ),
                                  child: const Icon(
                                    CupertinoIcons.camera,
                                    size: 15,
                                    color: Colors.black,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: w < 350 ? 22 : 26,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -.75,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Личный аккаунт',
                              style: TextStyle(fontSize: 13, color: _muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _person() => const Center(
    child: Icon(CupertinoIcons.person, size: 33, color: Colors.white),
  );

  Widget _row(
    IconData icon,
    String label,
    Future<void> Function() action, {
    String? value,
    String? detail,
  }) => accountItem(
    context,
    icon,
    label,
    () => _run(action),
    value: value,
    detail: detail,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            IgnorePointer(
              ignoring: _working,
              child: ListView(
                key: const ValueKey('settings-list'),
                padding: EdgeInsets.only(
                  bottom: 22 + MainTabs.insetOf(context),
                ),
                children: [
                  _hero(),
                  accountGroup('Личные данные', [
                    _row(
                      CupertinoIcons.person,
                      'Фото и никнейм',
                      _editProfile,
                      value: name,
                    ),
                  ], gap: 10),
                  ...widget.sections,
                  accountGroup('Безопасность', [
                    _row(
                      CupertinoIcons.checkmark_shield,
                      'Вход и безопасность',
                      _security,
                      detail: 'Почта, пароль и двухфакторная аутентификация',
                    ),
                    _row(CupertinoIcons.link, 'Устройства и сеансы', _devices),
                  ], gap: 8),
                  accountGroup('Синхронизация', [
                    _row(
                      CupertinoIcons.cloud,
                      'Данные и история',
                      _data,
                      detail: 'Треки, исполнители, история',
                    ),
                  ], gap: 8),
                  accountGroup('Конфиденциальность', [
                    _row(
                      CupertinoIcons.arrow_down_to_line,
                      'Скачать свои данные',
                      _export,
                    ),
                    _row(
                      Icons.history_rounded,
                      'Управление историей',
                      _history,
                    ),
                  ]),
                  accountGroup('Поддержка проекта', [
                    _row(
                      CupertinoIcons.heart,
                      'Поддержать FlowLy',
                      _support,
                      detail: 'Добровольный вклад в серверы',
                    ),
                  ]),
                  accountGroup('Управление аккаунтом', [
                    _row(
                      CupertinoIcons.arrow_right_square,
                      'Выйти из аккаунта',
                      _logout,
                    ),
                    _row(
                      CupertinoIcons.trash,
                      'Удалить аккаунт',
                      _delete,
                      detail: 'Безвозвратное удаление данных',
                    ),
                  ]),
                  const SizedBox(height: 26),
                  const Center(
                    child: Text(
                      'FlowLy',
                      style: TextStyle(
                        color: Colors.white38,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_working) const LinearProgressIndicator(minHeight: 2),
          ],
        ),
      ),
    );
  }
}

Widget accountGroup(String title, List<Widget> rows, {double gap = 19}) =>
    Padding(
      padding: EdgeInsets.fromLTRB(21, gap, 21, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              title,
              style: const TextStyle(
                color: Color(0xff999999),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Material(
            color: const Color(0xff0c0c0c),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: _border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, row) in rows.indexed) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: _border,
                      indent: 44,
                      endIndent: 8,
                    ),
                  row,
                ],
              ],
            ),
          ),
        ],
      ),
    );

Widget accountItem(
  BuildContext context,
  IconData icon,
  String label,
  VoidCallback? action, {
  String? value,
  String? detail,
}) => InkWell(
  onTap: action,
  child: ConstrainedBox(
    constraints: BoxConstraints(minHeight: detail == null ? 48 : 55),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 20, color: const Color(0xffbbbbbb)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -.18,
                    height: 1.24,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: const TextStyle(
                      fontSize: 12,
                      color: _muted,
                      letterSpacing: -.18,
                      height: 1.2,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (value != null)
            Padding(
              padding: const EdgeInsets.only(left: 5),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .24,
                ),
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
              ),
            ),
          const SizedBox(width: 10),
          if (action != null)
            const Icon(
              CupertinoIcons.chevron_right,
              size: 13,
              color: Colors.white38,
            ),
        ],
      ),
    ),
  ),
);
