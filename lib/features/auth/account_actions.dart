part of 'account_screen.dart';

extension _AccountActions on _AccountScreenState {
  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<String?> _options(
    String title,
    String message,
    List<String> choices,
  ) async {
    if (!mounted) return null;
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        backgroundColor: const Color(0xff151515),
        title: Text(
          title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        content: Text(
          message,
          style: const TextStyle(color: Colors.white70, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(choices.isEmpty ? 'Закрыть' : 'Отмена'),
          ),
          for (final choice in choices)
            TextButton(
              onPressed: () => Navigator.pop(ctx, choice),
              child: Text(choice),
            ),
        ],
      ),
    );
  }

  Future<String?> _input(
    String title,
    String hint, {
    String initial = '',
    bool secret = false,
    String? explanation,
  }) async {
    if (!mounted) return null;
    var value = initial;
    final key = GlobalKey<FormState>();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        backgroundColor: const Color(0xff151515),
        title: Text(
          title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        content: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (explanation != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(explanation),
                ),
              TextFormField(
                initialValue: initial,
                autofocus: true,
                obscureText: secret,
                enableSuggestions: !secret,
                autocorrect: false,
                maxLength: secret ? null : 64,
                decoration: InputDecoration(labelText: hint),
                onChanged: (v) => value = v,
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Заполните поле' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate())
                Navigator.pop(ctx, secret ? value : value.trim());
            },
            child: Text(secret ? 'Подтвердить' : 'Продолжить'),
          ),
        ],
      ),
    );
  }

  Future<void> _rename() async {
    final result = await _input(
      'Никнейм',
      'Имя',
      initial: user.displayName ?? '',
      explanation: 'Это имя увидят другие слушатели при публикации плейлиста.',
    );
    if (result == null || result == user.displayName) return;
    if (result.contains('@'))
      throw const FormatException('Введите никнейм без адреса почты.');
    await user.updateDisplayName(result);
    _notice('Никнейм сохранён');
  }

  Future<File> _avatarFile() async {
    final folder = await getApplicationSupportDirectory();
    final key = base64Url.encode(utf8.encode(user.uid));
    return File('${folder.path}/profile-$key.jpg');
  }

  Future<void> _changeAvatar() async {
    final choice = await _options(
      'Фото профиля',
      'Выбранное фото хранится только на этом устройстве.',
      [if (_avatar != null) 'Сбросить фото', 'Выбрать фото'],
    );
    if (choice == null) return;
    final file = await _avatarFile();
    if (choice == 'Сбросить фото') {
      await file.delete();
      await FileImage(file).evict();
      if (mounted) _avatar = null;
      return;
    }
    final selected = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 640,
      maxHeight: 640,
      imageQuality: 90,
    );
    if (selected == null || !mounted) return;
    await selected.saveTo(file.path);
    await FileImage(file).evict();
    if (mounted) _avatar = file;
  }

  Future<void> _email() async {
    await _reload();
    if (!mounted) return;
    final choice =
        await _options('Электронная почта', user.email ?? 'Почта не указана', [
          if (!user.emailVerified && user.email != null)
            'Отправить подтверждение',
          if (password) 'Изменить адрес',
        ]);
    if (choice == null) return;
    if (choice == 'Изменить адрес') {
      final address = await _input('Изменить адрес', 'Новая почта');
      if (address == null || !mounted) return;
      await user.verifyBeforeUpdateEmail(address);
    } else {
      await user.sendEmailVerification();
    }
    _notice('Перейдите по ссылке в письме для подтверждения.');
  }

  Future<void> _password() async {
    if (!password || user.email == null) {
      await _options(
        'Изменить пароль',
        'Вход выполняется через внешний аккаунт. Изменить пароль можно у провайдера входа.',
        [],
      );
      return;
    }
    final choice = await _options(
      'Изменить пароль',
      'Отправить ссылку для смены пароля на ${user.email}?',
      ['Отправить'],
    );
    if (choice == null || !mounted) return;
    await FlowLyFirebase.auth!.sendPasswordResetEmail(email: user.email!);
    _notice('Ссылка отправлена на почту');
  }

  Future<void> _providers() async {
    final methods = user.providerData.map(
      (p) => switch (p.providerId) {
        'password' => 'Почта и пароль',
        'google.com' => 'Google',
        'apple.com' => 'Apple',
        _ => p.providerId,
      },
    );
    final choice = await _options('Подключённые аккаунты', methods.join('\n'), [
      if (!google) 'Подключить Google',
    ]);
    if (choice == null || !mounted) return;
    final credential = await widget.googleCredential();
    if (!mounted) return;
    await user.linkWithCredential(credential);
    _notice('Google подключён');
  }

  Future<void> _protection() async {
    await _checkProtection();
    await _options(
      'Двухфакторная защита',
      _mfa == true
          ? 'В Firebase подключён второй фактор.'
          : '${_mfa == false ? "Второй фактор не подключён." : "Не удалось проверить статус второго фактора."} Настройка через FlowLy пока недоступна. Для входа через Google можно включить двухэтапную аутентификацию в настройках Google.',
      [],
    );
  }

  Future<void> _devices() async {
    final last = user.metadata.lastSignInTime?.toLocal();
    final when = last == null
        ? ''
        : '\nПоследний вход в аккаунт — ${last.day}.${last.month}.${last.year}';
    final choice = await _options(
      'Устройства и сеансы',
      'Это устройство · ${Platform.isAndroid ? "Android" : Platform.operatingSystem} · FlowLy $flowLyVersion$when\n\nСписок других устройств пока недоступен.',
      ['Выйти на этом устройстве'],
    );
    if (choice != null && mounted) await widget.signOut();
  }

  Future<void> _sync() async {
    final library = AccountLibrary.instance;
    await library.refresh();
    _notice(
      library.status.value.isEmpty
          ? 'Синхронизация пока недоступна'
          : library.status.value,
    );
  }

  Future<void> _data() async {
    final status = AccountLibrary.instance.status.value;
    final choice = await _options(
      'Данные и история',
      'В аккаунте сохраняются избранные треки из каталога, любимые исполнители и до 20 недавних треков.\n\nЛичные плейлисты, настройки рекомендаций и файлы хранятся на телефоне. Сохранить их список можно через «Скачать свои данные».\n\n$status',
      ['Синхронизировать сейчас'],
    );
    if (choice != null && mounted) await _sync();
  }

  Future<void> _export() async {
    final ok = await _options(
      'Скачать свои данные',
      'В JSON-файл войдут имя, почта, библиотека и история на этом устройстве. Сохраните его в личную папку.',
      ['Создать файл'],
    );
    if (ok == null || !mounted) return;
    final player = PlayerController.instance;
    await ListeningStats.instance.load();
    final data = {
      ...jsonDecode(player.exportBackup()) as Map<String, dynamic>,
      'profile': {'nickname': user.displayName, 'email': user.email},
      'recent': player.recentlyPlayed
          .map((t) => {'title': t.title, 'artist': t.artist})
          .toList(),
      'queries': player.recentSearchQueries,
      'listening': {
        for (final e in ListeningStats.instance.months.entries)
          e.key: e.value.toJson(),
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
    final choice = await _options(
      'Управление историей',
      'Что очистить? Статистика за год и избранное сохранятся.',
      ['Историю поиска', 'Недавние треки'],
    );
    if (choice == null || !mounted) return;
    final search = choice == 'Историю поиска';
    final ok = await _options(
      'Очистить историю?',
      search
          ? 'Удалить запросы, исполнителей и треки из истории поиска на этом телефоне?'
          : 'Удалить список недавних треков на этом телефоне и в аккаунте?',
      ['Очистить'],
    );
    if (ok == null || !mounted) return;
    if (search) {
      await PlayerController.instance.clearSearchHistory();
    } else {
      await AccountLibrary.instance.clearAccountData(
        user.uid,
        deleteAccount: false,
      );
    }
    _notice('История очищена');
  }

  Future<void> _support() async {
    await _options(
      'Поддержать FlowLy',
      'Спасибо за поддержку! Приём взносов на серверы пока не открыт.',
      [],
    );
  }

  Future<void> _logout() async {
    if (await _options(
              'Выйти из аккаунта?',
              'Синхронизация на этом устройстве остановится.',
              ['Выйти'],
            ) !=
            null &&
        mounted) {
      await widget.signOut();
    }
  }

  Future<void> _delete() async {
    final ok = await _options(
      'Удалить аккаунт?',
      'Аккаунт Firebase, облачная библиотека и опубликованные плейлисты будут удалены навсегда. Личные плейлисты и скачанные файлы останутся на этом телефоне. Сначала подтвердите вход.',
      ['Подтвердить вход'],
    );
    if (ok == null || !mounted) return;
    final target = user;
    final logout = widget.signOut;
    final avatar = _avatar;
    final AuthCredential credential;
    if (google) {
      credential = await widget.googleCredential();
    } else if (password && target.email != null) {
      final value = await _input(
        'Подтвердите вход',
        'Текущий пароль',
        secret: true,
      );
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
    final finalChoice = await _options(
      'Удалить навсегда?',
      'Аккаунт «$name» нельзя будет восстановить.',
      ['Удалить навсегда'],
    );
    if (finalChoice == null || !mounted) return;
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
