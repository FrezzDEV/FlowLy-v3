# История решений по 45 PR

Таблица фиксирует происхождение функций. Статус PR приведён на момент аудита. При конфликте применено поведение последнего среза. Заголовки воспроизведены из GitHub. Исторические решения не считаются обязательными функциями новой версии.

## FlowLy-v2

| PR | Статус | Изменение | Решение |
|---|---|---|---|
| [#1](https://github.com/FrezzDEV/FlowLy-v2/pull/1) | Закрыт | Add playlist editing and profile customization | Сохранено редактирование плейлистов. Старый редактор профиля исключён. |
| [#2](https://github.com/FrezzDEV/FlowLy-v2/pull/2) | Закрыт | mini player: full width, no gap, square bottom corners | В Classic мини-плеер занимает всю ширину без зазора. Другие версии получают боковые поля. |
| [#3](https://github.com/FrezzDEV/FlowLy-v2/pull/3) | Закрыт | Playlist editing, profile banner/avatar, faster settings | Плейлисты и отдельный переход настроек сохранены. Загрузка баннера и аватара исключена. |
| [#4](https://github.com/FrezzDEV/FlowLy-v2/pull/4) | Закрыт | Refine profile cropping, accent colors, and track playback | Сохранился акцент и выбор воспроизведения. Кадрирование фотографии осталось в истории. |
| [#5](https://github.com/FrezzDEV/FlowLy-v2/pull/5) | Закрыт | Улучшить профиль, анимации плеера и загрузку APK | Проверены плеер и сборка. Подписание теперь настраивается в новом репозитории. |
| [#6](https://github.com/FrezzDEV/FlowLy-v2/pull/6) | Закрыт | Polish profile styling and player text/cover animations | Смена названия и исполнителя по вертикали остаётся. Круговую смену самой обложки не возвращали. |
| [#7](https://github.com/FrezzDEV/FlowLy-v2/pull/7) | Закрыт | Fix slider contrast, accent persistence, and profile preview editing | Сохранены контраст ползунка и хранение акцента. Старый предпросмотр профиля исключён. |
| [#8](https://github.com/FrezzDEV/FlowLy-v2/pull/8) | Закрыт | Redesign profile showcase sections | Витрина профиля заменена статистикой и итогами года в поздней версии. |
| [#9](https://github.com/FrezzDEV/FlowLy-v2/pull/9) | Закрыт | Remove duplicated profile editor controls and showcase | Исключены дубли управления профилем и старая витрина. |
| [#10](https://github.com/FrezzDEV/FlowLy-v2/pull/10) | Закрыт | Unify FlowLy UI across screens | За основу Classic взяты общие отступы, тёмная тема, жесты и оболочка из последнего состояния. |
| [#11](https://github.com/FrezzDEV/FlowLy-v2/pull/11) | Закрыт | Restore designed profile sections (run #229) | Вариант витрины из сборки 229 остаётся историческим. |
| [#12](https://github.com/FrezzDEV/FlowLy-v2/pull/12) | Закрыт | Polish profile layout and expanded player | Сохранён развёрнутый плеер. Раздел профиля взят из последнего среза. |
| [#13](https://github.com/FrezzDEV/FlowLy-v2/pull/13) | Закрыт | Fix playback/API reliability audit findings | Сохранена обработка сетевых ошибок. Клиент переведён на контракт v2. |
| [#14](https://github.com/FrezzDEV/FlowLy-v2/pull/14) | Закрыт | Fix player text, library loading, search completion and next-track preload | Сохранены переходы подписей, загрузка библиотеки, поиск и предварительная подготовка следующего трека. |
| [#15](https://github.com/FrezzDEV/FlowLy-v2/pull/15) | Закрыт | Fix Android 10 media notification icons | Ресурсы медиапанели Android присутствуют в проекте и защищены от удаления при оптимизации. |
| [#16](https://github.com/FrezzDEV/FlowLy-v2/pull/16) | Закрыт | Improve lyrics, recommendations and media notification | Сохранены тексты, подборки и медиасессия. |
| [#17](https://github.com/FrezzDEV/FlowLy-v2/pull/17) | Закрыт | Prevent big player collapse while lyrics are open | Вертикальный жест закрытия заблокирован при открытом тексте. |
| [#18](https://github.com/FrezzDEV/FlowLy-v2/pull/18) | Закрыт | Integrate anonymous identity and personalized recommendations | Гостевое устройство и персонализация сохранены. Добавлен обмен Firebase ID token. |
| [#19](https://github.com/FrezzDEV/FlowLy-v2/pull/19) | Закрыт | Fix player lyrics transitions and metadata layout | Отдельная шкала движения текста песни и компоновка метаданных сохранены. |
| [#20](https://github.com/FrezzDEV/FlowLy-v2/pull/20) | Закрыт | Fix Android media notification controls and artwork | Сохранены кнопки медиасессии и изображение для Android. |
| [#21](https://github.com/FrezzDEV/FlowLy-v2/pull/21) | Закрыт | Add artist profiles, saved albums and player transition fixes | Профили артистов, альбомы и переходы к коллекциям сохранены. |
| [#22](https://github.com/FrezzDEV/FlowLy-v2/pull/22) | Закрыт | Fix lyrics screen top spacing and Text label | Заголовок, отступы и кнопка текста используют последнюю реализацию. |
| [#23](https://github.com/FrezzDEV/FlowLy-v2/pull/23) | Закрыт | Add timed lyric highlighting and reveal parenthetical vocals | Временная подсветка строк, слогов и вокала в скобках сохранена. |
| [#24](https://github.com/FrezzDEV/FlowLy-v2/pull/24) | Открыт | Add personalized discovery, multi-source search and AI reports | Подбор, источники поиска и жалобы на ИИ сохранены. |
| [#25](https://github.com/FrezzDEV/FlowLy-v2/pull/25) | Закрыт | Use API-backed catalog for reliable next-track playback | При наличии URL сервера клиент использует его каталог и идентификаторы. |
| [#26](https://github.com/FrezzDEV/FlowLy-v2/pull/26) | Закрыт | Restore latest FlowLy UI and keep API-first playback | Для Classic эталон — последующее состояние PR 29. |
| [#27](https://github.com/FrezzDEV/FlowLy-v2/pull/27) | Закрыт | Fix recommendation playback queue and next-track refill | Сохранены пополнение очереди и отбрасывание устаревших ответов. |
| [#28](https://github.com/FrezzDEV/FlowLy-v2/pull/28) | Закрыт | Integrate PR #24 UI on top of PR #21 | Промежуточное объединение интерфейсов. Самостоятельной ветки в v3 нет. |
| [#29](https://github.com/FrezzDEV/FlowLy-v2/pull/29) | Открыт | Исправить очередь из одного трека и автовоспроизведение | Эталон. Одна песня, автопродолжение, очередь, комнаты, таймер, импорт, статистика, итоги, первый запуск, связанное движение мини-плеера и панели. |

## FlowLy-API

| PR | Статус | Изменение | Решение |
|---|---|---|---|
| [#1](https://github.com/FrezzDEV/FlowLy-API/pull/1) | Открыт | Prevent duplicate stream matching and correct client rate limits | Защита от повторного поиска источника и лимит запросов работают в пределах процесса. Блокировки разбиты на группы. |
| [#2](https://github.com/FrezzDEV/FlowLy-API/pull/2) | Открыт | Add app-wide track popularity statistics | Популярность по событиям приложения сохранена. |
| [#3](https://github.com/FrezzDEV/FlowLy-API/pull/3) | Закрыт | Add anonymous profiles and personalized recommendation engine | Гости, объединение событий и модель вкуса сохранены. |
| [#4](https://github.com/FrezzDEV/FlowLy-API/pull/4) | Закрыт | Improve regional and Russian-language recommendations | Сохранены региональные и языковые веса. |
| [#5](https://github.com/FrezzDEV/FlowLy-API/pull/5) | Закрыт | Apply regional ranking to per-track radio | Сохранено региональное ранжирование радио. |
| [#6](https://github.com/FrezzDEV/FlowLy-API/pull/6) | Закрыт | Add artist-based discovery, track labels, YouTube search and AI reports | Поиск артистов, метки, альтернативный каталог и жалобы сохранены. |
| [#7](https://github.com/FrezzDEV/FlowLy-API/pull/7) | Закрыт | Fix repeated tracks in personalized radio | Устранение повторов в радио сохранено. |
| [#8](https://github.com/FrezzDEV/FlowLy-API/pull/8) | Закрыт | Stabilize stream ID lookups during rapid track switching | Сохранён кэш идентификаторов при быстром переключении. |
| [#9](https://github.com/FrezzDEV/FlowLy-API/pull/9) | Закрыт | Fix recommendation DB races and cache radio tracks before playback | Перед выдачей рекомендаций треки сохраняются в каталоге. |
| [#10](https://github.com/FrezzDEV/FlowLy-API/pull/10) | Закрыт | Throttle Deezer requests and prevent upstream quota bursts | Сохранено ограничение частоты запросов к Deezer. |
| [#11](https://github.com/FrezzDEV/FlowLy-API/pull/11) | Закрыт | Make YouTube Music an independent catalog fallback | Сохранён альтернативный поиск при недоступности основного каталога. |
| [#12](https://github.com/FrezzDEV/FlowLy-API/pull/12) | Закрыт | Fix YouTube Music search identity and recommendation fallback | Поле источника и внешний идентификатор теперь хранятся отдельно. |
| [#13](https://github.com/FrezzDEV/FlowLy-API/pull/13) | Закрыт | Improve search fallback and prevent empty radio queues | Добавлено сохранение частичного ответа при ошибке второго источника. |
| [#14](https://github.com/FrezzDEV/FlowLy-API/pull/14) | Открыт | Prepare Oracle Cloud Always Free deployment | Эксперимент с Oracle не определяет окружение новой версии. Есть Docker Compose и описание Render. |
| [#15](https://github.com/FrezzDEV/FlowLy-API/pull/15) | Открыт | Радио трека не должно быть пустым при недоступном Deezer | Сохранены резервные кандидаты радио. |
| [#16](https://github.com/FrezzDEV/FlowLy-API/pull/16) | Закрыт | Listening rooms and AI flags | Эталон. Сохранены комнаты, сообщения об ИИ и проверка меток. |

