# Firebase Authentication для FlowLy с телефона

Все действия можно выполнить в браузере. Если элементы консоли скрыты, включите «Версия для ПК» в меню браузера.

1. В [Firebase Console](https://console.firebase.google.com/) откройте свой проект или создайте его. В настройках проекта на вкладке General выберите Android-приложение с именем пакета `com.frezzdev.flowly`. Если такого приложения нет, добавьте его через Add app → Android.
2. В разделе Authentication → Sign-in method включите Email/Password и сохраните изменения. Для этого способа входа отпечаток SHA не требуется.
3. В Project settings → General → Your apps скачайте **google-services.json** для Android. Откройте его как текст на телефоне и скопируйте содержимое целиком. Не используйте сторонние онлайн-конвертеры или приватный ключ сервисного аккаунта.
4. В [GitHub Actions Secrets](https://github.com/FrezzDEV/FlowLy-v3/settings/secrets/actions/new) создайте секрет с именем `GOOGLE_SERVICES_JSON`. Вставьте содержимое файла в Secret и нажмите Add secret. Настройки действуют для следующих сборок. Изменение секрета само по себе сборку не запускает.
5. Откройте [Android](https://github.com/FrezzDEV/FlowLy-v3/actions/workflows/android-apk.yml) → Run workflow → main. Отметьте Require Firebase Android configuration и запустите сборку. Поле API можно оставить пустым для проверки входа по почте без сервера FlowLy.
6. В Summary проверьте строку «Firebase Android configuration: validated». Она подтверждает проверку формата и выбор пакета. Скачайте новый FlowLy.apk из Artifacts, установите его и проверьте регистрацию и повторный вход в настройках аккаунта. В Firebase → Authentication → Users должен появиться новый пользователь.

Если сборка сообщает об ошибке, проверьте имя пакета и скопируйте JSON ещё раз. При наличии `GOOGLE_SERVICES_JSON` он имеет приоритет над четырьмя старыми параметрами. При отсутствии всех параметров обычные сборки остаются гостевыми.

В APK попадают только клиентские параметры Firebase. Права на данные задаются правилами Firebase. Настройка Authentication не разворачивает Hosting, комнаты или сервер API v2.
