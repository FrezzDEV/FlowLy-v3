# FlowLy 3.0 · Android

Три варианта одного Flutter-клиента. Можно устанавливать одновременно. Каждое приложение начинает с пустой библиотеки и хранит свои настройки. [Сервер FastAPI](https://github.com/FrezzDEV/FlowLy-API-v2) использует отдельную БД и префикс /api/v2.

| | Classic | Refreshed | Reimagined |
|---|---|---|---|
| Ветка | [ui/classic](https://github.com/FrezzDEV/FlowLy-v3/tree/ui/classic) | [ui/refreshed](https://github.com/FrezzDEV/FlowLy-v3/tree/ui/refreshed) | [ui/reimagined](https://github.com/FrezzDEV/FlowLy-v3/tree/ui/reimagined) |
| Главная | ![Classic](docs/screens/classic-home.png) | ![Refreshed](docs/screens/refreshed-home.png) | ![Reimagined](docs/screens/reimagined-home.png) |
| Плеер | ![Classic](docs/screens/classic-player.png) | ![Refreshed](docs/screens/refreshed-player.png) | ![Reimagined](docs/screens/reimagined-player.png) |
| Проверенная сборка | [APK в ZIP](https://github.com/FrezzDEV/FlowLy-v3/actions/runs/52127887493/artifacts/17983039228) | [APK в ZIP](https://github.com/FrezzDEV/FlowLy-v3/actions/runs/52127887609/artifacts/17984180422) | [APK в ZIP](https://github.com/FrezzDEV/FlowLy-v3/actions/runs/52127887149/artifacts/17983014468) |

Снимки созданы тестом Flutter. Показаны пустой каталог и тестовые метаданные без аудио. Артефакты GitHub Actions имеют ограниченный срок хранения и могут требовать входа. [Контрольные суммы APK](docs/SHA256SUMS.txt) относятся к файлам после распаковки.

## Как попробовать

1. Распакуйте архив своей версии и установите APK. Все три пакета имеют префикс com.frezzdev.flowly и суффикс classic, refreshed или reimagined.
2. На первом запуске выберите любимых артистов или нажмите «Готово» без выбора. Нажмите значок импорта в библиотеке и выберите свои аудиофайлы. В двух новых вариантах кнопка есть и на главной.
3. Откройте «Скачанные», запустите трек. Потяните мини-плеер вверх. Проверьте перемотку, избранное, очередь и таймер. В Reimagined быстрый жест по развёрнутому плееру влево открывает текст, вправо — очередь.
4. Для проверки фонового воспроизведения сверните приложение. Дайте Android разрешение показывать уведомления, если система запросит его.

**Границы тестовых сборок.** В этих APK нет адреса нового сервера и конфигурации Firebase. Доступность прямых источников метаданных зависит от сети. Комнаты, серверный подбор и аккаунты требуют новой сборки с настройками. Ключи тестовой подписи временные. При смене подписи Android может потребовать удаление тестовой версии с потерей её локальных данных. Для постоянных обновлений задайте ключ до распространения.

## Разработка

Базовая ветка main собирается как Classic. Ветки ui/* наследуют общий код. Выбор версии хранится в [edition.dart](lib/design_system/edition.dart) и используется в Dart и Gradle. Общие изменения вносите в main и сливайте в три ветки. При сборке не меняйте тестовую переменную FLOWLY_TEST_EDITION.

Flutter 3.50.4, JDK 21 и Android SDK. В корне проекта выполните следующие команды.

```sh
flutter pub get
flutter analyze --fatal-infos
flutter test --reporter expanded
flutter build apk --release
```

Для сетевой сборки добавьте к последней команде `--dart-define=FLOWLY_API_BASE_URL=https://ваш-домен` без /api/v2. В GitHub Actions укажите переменную репозитория FLOWLY_API_BASE_URL или адрес при ручном запуске Android на каждой ветке. HTTPS-сервис должен отвечать на /health. API v1 к этим пакетам не подключайте.

Для Firebase зарегистрируйте три Android-приложения с указанными идентификаторами. В CI общие значения хранятся в FLOWLY_FIREBASE_API_KEY, FLOWLY_FIREBASE_MESSAGING_SENDER_ID и FLOWLY_FIREBASE_PROJECT_ID. Отдельные идентификаторы берутся из FIREBASE_CLASSIC, FIREBASE_REFRESHED и FIREBASE_REIMAGINED. Серверу нужен FIREBASE_PROJECT_ID. Для постоянной подписи предусмотрены KEYSTORE_BASE64, KEYSTORE_PASSWORD, KEY_ALIAS и KEY_PASSWORD. Не добавляйте файлы ключей в Git.

## Что изменилось

Новая Android-обвязка, выбор интерфейса, адаптивный плеер, локальный импорт, хранение коллекций Drift, разделение моделей, очереди, таймера и ранжирования, обмен токена Firebase. Существующие экраны, провайдеры, медиасессия, часть логики контроллера, эффекты и тесты портированы из [FlowLy-v2, PR 29](https://github.com/FrezzDEV/FlowLy-v2/pull/29). Полная замена монолитного контроллера ещё не завершена.

* [Сценарии, анимации, границы реализации и предложения](docs/AUDIT.md)
* [Решения по 45 PR](docs/HISTORY.md)
* [Построчный индекс механик и движения](docs/MOTION_INDEX.md)
* [Контракты сервера](https://github.com/FrezzDEV/FlowLy-API-v2/blob/main/ROUTES.md)
* [Лицензии сторонних компонентов](THIRD_PARTY_NOTICES.md)
