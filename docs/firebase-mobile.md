# Firebase Authentication для FlowLy с телефона

Все действия можно выполнить в браузере. Если элементы консоли скрыты, включите «Версия для ПК» в меню браузера.

1. В [Firebase Console](https://console.firebase.google.com/) откройте свой проект или создайте его. В настройках проекта на вкладке General выберите Android-приложение с именем пакета `com.blinkk.flowly`. Если такого приложения нет, добавьте его через Add app → Android.
2. В Authentication → Sign-in method включите Google, укажите адрес поддержки и сохраните. Email/Password можно включить отдельно по желанию. В Project settings → General → Your apps → Android добавьте SHA-1 сертификата APK из раздела Firebase Android на странице сборки GitHub Actions. При желании добавьте и SHA-256.
3. В Project settings → General → Your apps скачайте **google-services.json** для Android. Откройте его как текст на телефоне и скопируйте содержимое целиком. Не используйте сторонние онлайн-конвертеры или приватный ключ сервисного аккаунта.
4. В [GitHub Actions Secrets](https://github.com/FrezzDEV/FlowLy-v3/settings/secrets/actions/new) создайте секрет с именем `GOOGLE_SERVICES_JSON`. Вставьте содержимое файла в Secret и нажмите Add secret. Настройки действуют для следующих сборок. Изменение секрета само по себе сборку не запускает.
5. Откройте [Android](https://github.com/FrezzDEV/FlowLy-v3/actions/workflows/android-apk.yml) → Run workflow → main. Отметьте Require Firebase Android configuration и запустите сборку. Поле API можно оставить пустым для проверки входа через Google без сервера FlowLy.
6. В Summary проверьте строку «Firebase Android configuration: validated». Она подтверждает проверку формата и выбор пакета. Скачайте новый FlowLy.apk из Artifacts, установите его и проверьте вход через Google, выход и повторный вход в настройках аккаунта. В Firebase → Authentication → Users должен появиться новый пользователь.

Если сборка сообщает об ошибке, проверьте имя пакета и скопируйте JSON ещё раз. При наличии `GOOGLE_SERVICES_JSON` он имеет приоритет над четырьмя старыми параметрами. При отсутствии всех параметров обычные сборки остаются гостевыми.

В APK попадают только клиентские параметры Firebase. Права на данные задаются правилами Firebase. Настройка Authentication не разворачивает Hosting, комнаты или сервер API v2.

Для Google в Summary должно быть «Google web client: present». Если клиент отсутствует, скачайте обновлённый JSON после включения Google и добавления отпечатка. Затем обновите секрет и запустите сборку повторно.

Без KEYSTORE_BASE64 GitHub Actions использует временную подпись. Добавляйте SHA-1 именно установленного APK в Firebase, даже если уже добавляли отпечаток другой сборки. Для постоянной подписи предусмотрены секреты KEYSTORE_BASE64, KEYSTORE_PASSWORD, KEY_ALIAS, KEY_PASSWORD. Не публикуйте файлы подписи.

### Постоянная подпись с телефона

Если у приложения уже есть постоянный ключ, сохраняйте его. Для новой установки с пакетом `com.blinkk.flowly` откройте [Termux](https://f-droid.org/packages/com.termux/) и выполните по очереди:

```sh
pkg install openjdk-21 gh
gh auth login --hostname github.com --web --git-protocol https
gh api repos/FrezzDEV/FlowLy-v3/contents/tools/setup-android-signing.sh --jq .content | base64 -d > setup-signing.sh
bash setup-signing.sh
```

Скрипт создаёт ключ на телефоне, показывает отпечатки и после подтверждения сохраняет два секрета в GitHub. Для ключа flowly пароль ключа совпадает с паролем контейнера. Обязательно сделайте резервную копию файла `~/.flowly-signing/flowly.p12` и сохраните пароль отдельно до удаления Termux. Не отправляйте их в чат и не добавляйте в Git. Добавьте SHA-1 этого ключа в Firebase, обновите GOOGLE_SERVICES_JSON и запустите новую сборку. Устанавливайте обновления только с этой подписью.
