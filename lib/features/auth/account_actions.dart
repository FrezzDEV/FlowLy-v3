part of 'account_screen.dart';

extension _AccountActions on _AccountScreenState {
  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<T?> _page<T>(
    String title,
    List<Widget> Function(BuildContext, StateSetter) body, {
    Glass? art,
  }) async {
    if (!mounted) return null;
    return openDetail<T>(
      context,
      StatefulBuilder(
        builder: (ctx, update) =>
            DetailPage(title, body(ctx, update), art: art),
      ),
    );
  }

  Future<File> _avatarFile() async {
    final folder = await getApplicationSupportDirectory();
    final key = base64Url.encode(utf8.encode(user.uid));
    return File('${folder.path}/profile-$key.jpg');
  }

  Widget _portrait(File? local, double size) {
    final url = googlePhoto(user) ?? user.photoURL;
    final ImageProvider? image = local != null
        ? FileImage(local)
        : url != null && url.startsWith('https://')
        ? NetworkImage(url)
        : null;
    final initial = Center(
      child: Text(
        name.characters.first.toUpperCase(),
        style: TextStyle(fontSize: size * .42, fontWeight: FontWeight.w500),
      ),
    );
    return Center(
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white24),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff424242), Color(0xff0c0c0c)],
          ),
        ),
        child: ClipOval(
          child: image == null
              ? initial
              : Image(
                  image: image,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => initial,
                ),
        ),
      ),
    );
  }

  Future<void> _editProfile() async {
    final key = GlobalKey<FormState>();
    final initial = user.displayName ?? '';
    var nickname = initial;
    File? preview = _avatar;
    XFile? chosen;
    final save = await _page<bool>(
      'Фото и никнейм',
      (ctx, update) => [
        gap,
        _portrait(preview, 188),
        gap,
        panel([
          choice(
            googlePhoto(user) != null ? 'Фото из Google' : 'По умолчанию',
            preview == null,
            () => update(() {
              preview = null;
              chosen = null;
            }),
            icon: CupertinoIcons.person_circle,
          ),
          line(
            'Выбрать из галереи',
            icon: CupertinoIcons.photo,
            tap: () async {
              try {
                final result = await ImagePicker().pickImage(
                  source: ImageSource.gallery,
                  maxWidth: 640,
                  maxHeight: 640,
                  imageQuality: 90,
                );
                if (ctx.mounted && result != null)
                  update(() {
                    chosen = result;
                    preview = File(result.path);
                  });
              } catch (_) {
                _notice('Не удалось открыть галерею');
              }
            },
          ),
        ]),
        gap,
        const Text(
          'Выбранное вручную фото останется на этом устройстве.',
          style: subtle,
        ),
        gap,
        section('Никнейм'),
        Form(
          key: key,
          child: TextFormField(
            initialValue: initial,
            autocorrect: false,
            maxLength: 64,
            decoration: fieldStyle('Имя', CupertinoIcons.person),
            onChanged: (v) => nickname = v.trim(),
            validator: (_) => nickname == initial
                ? null
                : nickname.isEmpty
                ? 'Укажите имя'
                : nickname.contains('@')
                ? 'Введите никнейм без адреса почты'
                : null,
          ),
        ),
        const Text(
          'Это имя увидят слушатели в опубликованных плейлистах.',
          style: subtle,
        ),
        gap,
        primary('Сохранить', () {
          if (key.currentState!.validate()) Navigator.pop(ctx, true);
        }),
      ],
    );
    if (save != true || !mounted) return;
    if (nickname != initial) await user.updateDisplayName(nickname);
    if (!mounted || preview == _avatar) return;
    final file = await _avatarFile();
    if (chosen != null) {
      await chosen!.saveTo(file.path);
    } else if (await file.exists()) {
      await file.delete();
    }
    await FileImage(file).evict();
    if (mounted) _avatar = chosen == null ? null : file;
  }

  Future<String?> _confirmPassword() {
    var value = '';
    final key = GlobalKey<FormState>();
    return _page<String>(
      'Подтвердите вход',
      (ctx, _) => [
        gap,
        _portrait(_avatar, 108),
        gap,
        Form(
          key: key,
          child: TextFormField(
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: fieldStyle('Текущий пароль', CupertinoIcons.lock),
            onChanged: (v) => value = v,
            validator: (v) => v == null || v.isEmpty ? 'Заполните поле' : null,
          ),
        ),
        gap,
        primary('Подтвердить', () {
          if (key.currentState!.validate()) Navigator.pop(ctx, value);
        }),
      ],
    );
  }

  Future<void> _security() async {
    final canReset = password && user.email != null;
    var tab = 0;
    const labels = ['Почта', 'Пароль', '2FA'];
    const icons = [Glass.mail, Glass.lock, Glass.shield];
    final key = GlobalKey<FormState>();
    var address = '';
    final result = await _page<String>(
      'Вход и безопасность',
      (ctx, update) => [
        GlassArt(icons[tab]),
        gap,
        DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xff161616),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              children: [
                for (var i = 0; i < labels.length; i++)
                  Expanded(
                    child: Semantics(
                      selected: tab == i,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor: tab == i
                              ? Colors.white
                              : Colors.transparent,
                          foregroundColor: tab == i
                              ? Colors.black
                              : Colors.white70,
                        ),
                        onPressed: () {
                          FocusScope.of(ctx).unfocus();
                          update(() => tab = i);
                        },
                        child: FittedBox(child: Text(labels[i])),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (tab == 0) ...[
          section('Текущий адрес'),
          panel([
            line(
              user.email ?? 'Не указан',
              icon: CupertinoIcons.envelope,
              note: user.emailVerified ? 'Подтверждена' : 'Не подтверждена',
            ),
          ]),
          if (password) ...[
            section('Новый адрес'),
            Form(
              key: key,
              child: TextFormField(
                initialValue: address,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: fieldStyle('Введите почту', CupertinoIcons.at),
                onChanged: (v) => address = v.trim(),
                validator: (_) =>
                    !address.contains('@') || address == user.email
                    ? 'Укажите новый адрес'
                    : null,
              ),
            ),
            gap,
            const Text(
              'На новый адрес придёт письмо со ссылкой для подтверждения.',
              style: subtle,
            ),
            gap,
            primary('Отправить ссылку', () {
              if (key.currentState!.validate()) Navigator.pop(ctx, "change");
            }),
          ] else ...[
            gap,
            const Text('Адресом управляет провайдер входа.', style: subtle),
          ],
          if (!user.emailVerified && user.email != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'verify'),
              child: const Text('Подтвердить текущую почту'),
            ),
        ] else if (tab == 1) ...[
          section(canReset ? 'Сброс пароля' : 'Пароль аккаунта'),
          Text(
            canReset
                ? 'Мы отправим ссылку для смены пароля на вашу почту.'
                : 'Пароль можно изменить в настройках сервиса, через который вы вошли.',
            style: subtle,
          ),
          gap,
          panel([line(user.email ?? name, icon: CupertinoIcons.envelope)]),
          gap,
          if (canReset) ...[
            primary('Отправить письмо', () => Navigator.pop(ctx, 'reset')),
            gap,
            const Text(
              'Если письма нет, проверьте папку «Спам».',
              style: subtle,
            ),
          ],
        ] else ...[
          section('Двухфакторная аутентификация'),
          intro(
            _mfa == true
                ? 'Аутентификация включена'
                : _mfa == false
                ? 'Аутентификация выключена'
                : 'Статус недоступен',
            'Второй фактор помогает защитить аккаунт при входе.',
          ),
          panel([
            line(
              'Второй фактор FlowLy',
              icon: CupertinoIcons.lock_shield,
              note: 'Настройка в приложении пока недоступна.',
            ),
            if (google)
              line(
                'Аккаунт Google',
                icon: CupertinoIcons.link,
                note:
                    'Включите двухэтапную аутентификацию в разделе «Безопасность» аккаунта Google.',
              ),
          ]),
        ],
      ],
    );
    if (result == null || !mounted) return;
    if (result == 'reset' && canReset) {
      await FlowLyFirebase.auth!.sendPasswordResetEmail(email: user.email!);
      _notice('Ссылка отправлена на почту');
      return;
    }
    if (result == 'verify') {
      await user.sendEmailVerification();
    } else {
      await user.verifyBeforeUpdateEmail(address);
    }
    _notice('Перейдите по ссылке в письме для подтверждения.');
  }

  Future<void> _providers() async {
    final link = await _page<bool>(
      'Подключённые аккаунты',
      (ctx, _) => [
        section('Способы входа'),
        panel([
          for (final p in user.providerData)
            line(
              switch (p.providerId) {
                'password' => 'Электронная почта',
                'google.com' => 'Google',
                'apple.com' => 'Apple',
                _ => p.providerId,
              },
              note: p.email,
              icon: p.providerId == 'password'
                  ? CupertinoIcons.envelope
                  : CupertinoIcons.link,
              end: const Icon(CupertinoIcons.check_mark),
            ),
          if (!google)
            line(
              'Подключить Google',
              icon: CupertinoIcons.plus_circle,
              tap: () => Navigator.pop(ctx, true),
            ),
        ]),
        gap,
        const Text(
          'Все способы входа открывают один аккаунт FlowLy.',
          style: subtle,
        ),
      ],
      art: Glass.link,
    );
    if (link != true || !mounted) return;
    final credential = await widget.googleCredential();
    if (!mounted) return;
    await user.linkWithCredential(credential);
    _notice('Google подключён');
  }

  Future<void> _devices() async {
    final last = user.metadata.lastSignInTime?.toLocal();
    final ok = await _page<bool>(
      'Устройства и сеансы',
      (ctx, _) => [
        section('Это устройство'),
        panel([
          line(
            Platform.isAndroid ? 'Android' : Platform.operatingSystem,
            icon: CupertinoIcons.device_phone_portrait,
            note: 'FlowLy $flowLyVersion',
            end: const Icon(CupertinoIcons.check_mark),
          ),
          if (last != null)
            line(
              'Последний вход в аккаунт',
              icon: CupertinoIcons.clock,
              note: '${last.day}.${last.month}.${last.year}',
            ),
        ]),
        section('Другие устройства'),
        const Text('Список других сеансов пока недоступен.', style: subtle),
        gap,
        primary(
          'Выйти на этом устройстве',
          () => Navigator.pop(ctx, true),
          outline: true,
        ),
      ],
      art: Glass.devices,
    );
    if (ok == true && mounted) await _logout();
  }

  Future<void> _sync() async {
    final library = AccountLibrary.instance;
    final operation = library.refresh();
    await _page<void>(
      'Синхронизация',
      (ctx, _) => [
        FutureBuilder<void>(
          future: operation,
          builder: (_, snapshot) => ValueListenableBuilder<String>(
            valueListenable: library.status,
            builder: (_, status, _) {
              final busy =
                  snapshot.connectionState != ConnectionState.done ||
                  status == 'Синхронизация…';
              final done = !busy && status == 'Библиотека синхронизирована';
              final icon = busy
                  ? CupertinoIcons.clock
                  : done
                  ? CupertinoIcons.check_mark_circled
                  : CupertinoIcons.exclamationmark_circle;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  gap,
                  Center(
                    child: SizedBox.square(
                      dimension: 154,
                      child: Stack(
                        alignment: Alignment.center,
                        fit: StackFit.expand,
                        children: [
                          CircularProgressIndicator(
                            value: busy ? null : 1,
                            color: done || busy ? Colors.white : Colors.white24,
                            backgroundColor: Colors.white12,
                            strokeWidth: 6,
                          ),
                          Icon(
                            busy ? CupertinoIcons.arrow_2_circlepath : icon,
                            size: 54,
                          ),
                        ],
                      ),
                    ),
                  ),
                  gap,
                  gap,
                  intro(
                    busy
                        ? 'Обновляем медиатеку'
                        : status.isEmpty
                        ? 'Синхронизация недоступна'
                        : status,
                    '',
                  ),
                  panel([
                    for (final label in [
                      'Любимые треки',
                      'Исполнители',
                      'Недавние треки',
                    ])
                      line(label, end: Icon(icon, size: 20)),
                  ]),
                ],
              );
            },
          ),
        ),
        gap,
        primary('Вернуться в аккаунт', () => Navigator.pop(ctx), outline: true),
      ],
    );
  }

  Future<void> _data() async {
    final p = PlayerController.instance;
    final ok = await _page<bool>(
      'Данные и история',
      (ctx, _) => [
        section('В аккаунте'),
        panel([
          line(
            'Любимые треки',
            icon: CupertinoIcons.heart,
            end: Text(
              '${p.playlistById(PlayerController.favoritesPlaylistId)?.tracks.length ?? 0}',
            ),
          ),
          line(
            'Исполнители',
            icon: CupertinoIcons.person,
            end: Text('${p.favoriteArtists.length}'),
          ),
          line(
            'Недавние треки',
            icon: CupertinoIcons.clock,
            end: Text('${p.recentlyPlayed.length}'),
          ),
        ]),
        section('На этом устройстве'),
        panel([
          line('Личные плейлисты', icon: CupertinoIcons.music_note_list),
          line('Рекомендации', icon: CupertinoIcons.sparkles),
        ]),
        gap,
        const Text(
          'Синхронизируются треки из каталога и до 20 недавних прослушиваний.',
          style: subtle,
        ),
        gap,
        primary('Синхронизировать сейчас', () => Navigator.pop(ctx, true)),
      ],
      art: Glass.cloud,
    );
    if (ok == true && mounted) await _sync();
  }

  Future<void> _export() async {
    final included = {0, 1, 2, 3};
    const labels = [
      'Профиль',
      'Треки и исполнители',
      'Плейлисты',
      'История прослушиваний',
    ];
    const icons = [
      CupertinoIcons.person,
      CupertinoIcons.heart,
      CupertinoIcons.music_note_list,
      CupertinoIcons.clock,
    ];
    final ok = await _page<bool>(
      'Скачать свои данные',
      (ctx, update) => [
        section('Что включить в файл'),
        const Text('Выберите данные для экспорта в JSON.', style: subtle),
        gap,
        panel([
          for (final (i, title) in labels.indexed)
            choice(
              title,
              included.contains(i),
              () => update(() {
                if (!included.remove(i)) included.add(i);
              }),
              icon: icons[i],
            ),
        ]),
        gap,
        const Text(
          'Аудиофайлы не входят в экспорт. Сохраните файл в личную папку.',
          style: subtle,
        ),
        gap,
        primary(
          'Скачать файл',
          included.isEmpty ? null : () => Navigator.pop(ctx, true),
        ),
      ],
      art: Glass.file,
    );
    if (ok != true || !mounted) return;
    final p = PlayerController.instance;
    if (included.contains(3)) await ListeningStats.instance.load();
    final backup = jsonDecode(p.exportBackup()) as Map<String, dynamic>;
    final lists = (backup['playlists'] as List).whereType<Map>();
    final data = {
      if (included.contains(0))
        'profile': {'nickname': user.displayName, 'email': user.email},
      if (included.contains(1)) ...{
        'favoriteArtists': backup['favoriteArtists'],
        'favorites':
            lists
                .where(
                  (item) => item['id'] == PlayerController.favoritesPlaylistId,
                )
                .firstOrNull?['tracks'] ??
            [],
        'excludedTags': backup['excludedTags'],
      },
      if (included.contains(2))
        'playlists': lists
            .where((item) => item['id'] != PlayerController.favoritesPlaylistId)
            .toList(),
      if (included.contains(3)) ...{
        'recent': p.recentlyPlayed
            .map((t) => {'title': t.title, 'artist': t.artist})
            .toList(),
        'queries': p.recentSearchQueries,
        'listening': {
          for (final e in ListeningStats.instance.months.entries)
            e.key: e.value.toJson(),
        },
      },
    };
    if (!mounted) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            utf8.encode(jsonEncode(data)),
            mimeType: 'application/json',
          ),
        ],
        fileNameOverrides: ['FlowLy-data.json'],
      ),
    );
  }

  Future<void> _history() async {
    final p = PlayerController.instance;
    var recent = false, search = false, confirm = false;
    final ok = await _page<bool>(
      'Управление историей',
      (ctx, update) => [
        section(confirm ? 'Подтвердите очистку' : 'Что очистить'),
        panel([
          choice(
            'История прослушиваний',
            recent,
            confirm ? null : () => update(() => recent = !recent),
            icon: CupertinoIcons.music_note,
            note:
                'Недавние треки на устройстве и в аккаунте · ${p.recentlyPlayed.length}',
          ),
          choice(
            'История поиска',
            search,
            confirm ? null : () => update(() => search = !search),
            icon: CupertinoIcons.search,
            note: 'Запросы, исполнители и треки на этом устройстве',
          ),
        ]),
        gap,
        const Text(
          'Избранное, плейлисты и статистика за год сохранятся.',
          style: subtle,
        ),
        gap,
        primary(
          confirm ? 'Очистить историю' : 'Очистить выбранное',
          !recent && !search
              ? null
              : () {
                  if (confirm) {
                    Navigator.pop(ctx, true);
                  } else {
                    update(() => confirm = true);
                  }
                },
        ),
        if (confirm)
          TextButton(
            onPressed: () => update(() => confirm = false),
            child: const Text('Отмена'),
          ),
      ],
      art: Glass.history,
    );
    if (ok != true || !mounted) return;
    if (recent)
      await AccountLibrary.instance.clearAccountData(
        user.uid,
        deleteAccount: false,
      );
    if (search) await p.clearSearchHistory();
    _notice('История очищена');
  }

  Future<void> _support() async {
    await _page<void>(
      'Поддержать FlowLy',
      (ctx, _) => [
        intro(
          'Спасибо за поддержку!',
          'Добровольные взносы помогут оплачивать серверы FlowLy.',
        ),
        panel([
          line(
            'Разовый взнос',
            icon: CupertinoIcons.heart,
            note: 'Приём взносов пока не открыт.',
          ),
        ]),
      ],
      art: Glass.heart,
    );
  }

  Future<void> _logout() async {
    final ok = await _page<bool>(
      'Выход из аккаунта',
      (ctx, _) => [
        gap,
        gap,
        _portrait(_avatar, 138),
        gap,
        intro(name, user.email ?? ''),
        gap,
        intro(
          'Выйти на этом устройстве?',
          'Синхронизация остановится. Сохранённые в аккаунте треки и исполнители будут доступны после входа.',
        ),
        gap,
        primary('Остаться в аккаунте', () => Navigator.pop(ctx)),
        gap,
        primary('Выйти', () => Navigator.pop(ctx, true), outline: true),
      ],
    );
    if (ok == true && mounted) await widget.signOut();
  }

  Future<void> _delete() async {
    var confirmed = false;
    final ok = await _page<bool>(
      'Удаление аккаунта',
      (ctx, update) => [
        section('Это действие необратимо'),
        const Text(
          'Аккаунт, облачная библиотека и опубликованные плейлисты будут удалены навсегда. Личные плейлисты и скачанные файлы останутся на телефоне.',
          style: subtle,
        ),
        gap,
        panel([
          line(
            'Скачать свои данные',
            icon: CupertinoIcons.arrow_down_to_line,
            tap: () async {
              try {
                await _export();
              } catch (_) {
                _notice('Не удалось создать файл');
              }
            },
          ),
        ]),
        gap,
        choice(
          'Я понимаю, что данные нельзя восстановить',
          confirmed,
          () => update(() => confirmed = !confirmed),
        ),
        gap,
        primary(
          'Подтвердить вход',
          confirmed ? () => Navigator.pop(ctx, true) : null,
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Отмена'),
        ),
      ],
      art: Glass.delete,
    );
    if (ok != true || !mounted) return;
    final target = user;
    final logout = widget.signOut;
    final avatar = _avatar;
    final AuthCredential credential;
    if (google) {
      credential = await widget.googleCredential();
    } else if (password && target.email != null) {
      final value = await _confirmPassword();
      if (value == null) return;
      credential = EmailAuthProvider.credential(
        email: target.email!,
        password: value,
      );
    } else {
      throw const FormatException(
        'Подтверждение через этот способ входа недоступно.',
      );
    }
    if (!mounted) return;
    await target.reauthenticateWithCredential(credential);
    if (!mounted) return;
    final finalChoice = await _page<bool>(
      'Удаление аккаунта',
      (ctx, _) => [
        intro('Удалить аккаунт «$name»?', 'Восстановить его не получится.'),
        gap,
        primary('Отмена', () => Navigator.pop(ctx)),
        gap,
        primary(
          'Удалить навсегда',
          () => Navigator.pop(ctx, true),
          outline: true,
        ),
      ],
      art: Glass.delete,
    );
    if (finalChoice != true || !mounted) return;
    await AccountLibrary.instance.clearAccountData(
      target.uid,
      deleteAccount: true,
    );
    try {
      if (avatar != null && await avatar.exists()) await avatar.delete();
    } finally {
      await logout();
    }
  }
}
