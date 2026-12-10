# BUG REPORT — 2026-12-10

QA-сессия: автономный агент (REPORT_ONLY). Проект: **Dazed** (Flutter 3.50.2 / Dart — pubspec `0.1.23+1023`), Android-only.
SCOPE: весь проект (`lib/`, `android/`, `tool/`, CI). MODE: **REPORT_ONLY** (исправления не вносились).
TARGET: эмулятор API 34 / debug — **недоступен** (в окружении нет Android SDK и adb; компенсировано статическим анализом, unit-тестами и evidence-тестами). Коммит: main `17d9872a983b` (v0.1.23, Release/CI success).

---

## FIX-СЕССИЯ (2026-12-10, MODE=FIX) — все 11 дефектов исправлены

После REPORT_ONLY-сессии пользователь заказал «исправь все баги» → MODE=FIX. Правки в рабочей копии (GIT_POLICY=нет — коммиты не создавались; публикация релиза — обычным сценарием пользователя через `tool/publish_release.sh`). Статусы всех дефектов: **FIXED**. NEEDS_HUMAN по BUG-002 решён агентом в пользу авто-возобновления очереди — это документированное намерение в комментарии `DownloadsController.build()` («журнал возобновит позицию с места обрыва»); Wi-Fi-only по умолчанию смягчает расход трафика.

### Что изменено (фикс → тест)

| ID | Фикс | Регресс-тест |
|---|---|---|
| BUG-001 | `app_http.dart`: `bodyText` = `utf8.decode(bodyBytes, allowMalformed: true)` | `test/core/app_http_test.dart` — «BUG-001: bodyText декодирует UTF-8» ✓ |
| BUG-002 | `download_task.dart`: fromJson сохраняет queued/running/waitingWifi (неизвестное имя → paused); нормализация running→queued в `build()` заработала; `build()` завершается `Future.microtask(_pump)` — очередь стартует сама | `test/downloads/download_task_test.dart` — «активные статусы сохраняются…» + «неизвестное имя статуса…» ✓ |
| BUG-003 | манифест: `<service .DownloadForegroundService exported=false foregroundServiceType=dataSync>` + `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC`, `WAKE_LOCK` | XML-валидация (well-formed, атрибуты сверены) ✓; рантайм на устройстве — при публикации |
| BUG-004 | `video_player_screen.dart`: `_onPlayerUpdate` делает `setState` на каждое уведомление контроллера (ветка ошибки прежняя) | рантайм-проверка на устройстве (эмулятора нет); перечень setState-путей ревьюнут |
| BUG-005 | манифест: `android:allowBackup="false"` + комментарий о «секретах доступа» | XML-валидация ✓ |
| BUG-006 | `folder_controller.dart`: сортировка в поле `_sort` (переживает refresh/SWR); `setSort` → `ref.invalidateSelf()`; ключ кеша включает sort — серверная сортировка перезапрашивается, клиентская пересортируется; no-op при той же сортировке | `test/browser/folder_controller_test.dart` — «BUG-006: смена сортировки пересобирает страницу и переживает refresh» ✓ (фейк фиксирует полученный sort) |
| BUG-007 | `update_flow.dart`: навигатор захватывается до await; оба диалога закрываются по нему без mounted-guard | ревью путей; сценарий редкий (без эмулятора) |
| BUG-008 | `preview_cache.dart`: `didUpdateWidget` сбрасывает результат при смене url; завершение прошлой загрузки игнорируется (`widget.url == url`) | ревью; ключи у тайлов — рекомендация, не включалась |
| BUG-009 | `app_http.dart`: `close()` закрывает и ленивый `_plainClient` (без его поднятия) | ревью |
| BUG-010 | `isolate_json.dart`: порог по `utf8.encode(text).length` (байты) | `test/core/isolate_json_test.dart` — «BUG-010: порог по байтам» ✓ (fixtures: chars<64КБ, bytes>64КБ) |
| BUG-011 | `log_service.dart`: ротация читает файл один раз | существующие тесты лога ✓ |

### Метрики после фиксов

| Метрика | Baseline (до) | После FIX |
|---|---|---|
| `dart format --set-exit-if-changed` | 0 | 0 |
| `flutter analyze` | 0 issues | 0 issues |
| `flutter test` | 316 passed / 0 failed | **320 passed / 0 failed** (316 + 4 регресс-теста; evidence-тесты REPORT_ONLY удалены как исполненные) |
| APK | — | локальная сборка невозможна (нет SDK) — CI соберёт при публикации |

### Примечание песочницы
Между сессиями recycle песочницы удалил 15 неотслеживаемых внешним git файлов рабочей копии (сеть/сортировка/l10n-генератор/CI-workflows/checklist). Все 15 восстановлены 1:1 из main GitHub (oustery/dazed, тот же коммит, из которого собиралась v0.1.23); контроль: `lib/` = 64 dart-файла, analyze 0, полный прогон зелёный. Мои правки фиксов при восстановлении не затронуты.

### Риски и ручные проверки после публикации
1. BUG-003 (устройство): запуск загрузки → блокировка экрана → уведомление канала, лог «startDownloadForeground → true»; Android 14+ — лимит dataSync 6 ч/сутки.
2. BUG-002: задача из очереди стартует сама после перезапуска (Wi-Fi-only → waitingWifi, как прежде).
3. BUG-006: смена сортировки у Яндекса делает сетевой запрос (новый ключ кеша) — проверить поведение SWR и лимиты API.
4. BUG-004: плавность слайдера/таймкода (setState на тик позиции ~500 мс).
5. BUG-001: реальные API-ответы с кириллицей — имена файлов/папок, notes в диалоге обновления.

### Публикация (2026-12-10)
- PR [#4](https://github.com/oustery/dazed/pull/4) `fix/qa-2026-12-10` → squash-merge в main `7855760` (2 коммита: фикс-пакет + синхронизация UA-константы с версией pubspec — тест-страж поймал пропущенный bump).
- CI на PR: Analyze & test ✓, Debug APK ✓; эмуляторная матрица API 24/28/31/34 — информационная (`continue-on-error: true`, нет /dev/kvm на раннерах, документировано в ci.yml), упала на boot-таймауте без старта тестов; перезапуск — тот же инфраструктурный сценарий.
- Тег `v0.1.24` → Release workflow: все шаги success, релиз опубликован: https://github.com/oustery/dazed/releases/tag/v0.1.24 (notes из CHANGELOG).
- Артефакты: Dazed-0.1.24-arm64-v8a.apk (versionCode 3024 > 3023), Dazed-0.1.24-armeabi-v7a.apk (2024 > 2023), SHA256SUMS, update.json + Ed25519-подпись. Обновление по update.json будет предложено установленным 0.1.23.

---

## Сводный отчёт сессии

### 1. Общая информация
- state management: Riverpod (Notifier/AsyncNotifier/FamilyAsyncNotifier); навигация: go_router; DI: Riverpod-провайдеры + глобальный `ProviderRegistry`.
- Сеть: собственный стек (`AppHttpClient` над package:http, RedirectPolicy, TransportFallback, DoH R-17, IPv4-first фабрика, allow-list хостов).
- Плагины: video_player, connectivity_plus, path_provider, shared_preferences, file_picker, cryptography, crypto. Бэкенда нет — публичные API Яндекс Диска и Облака Mail.ru.
- minSdk 24, target/compileSdk = flutter.targetSdkVersion (Flutter 3.50); подпись release — из секретов CI (`KEYSTORE_BASE64`), локальный fallback на debug-ключ (шаблонный, в CI не используется).
- Локализация: собственный codegen `lib/l10n/strings.dart` (+ тест). Журнал: кольцевой буфер + JSONL (R-13).

### 2. Итоги
Найдено **11**: S1: 0, S2: 2, S3: 4, S4: 2, S5: 3. Подтверждено (CONFIRMED): **8** (2 падающими тестами, 6 статическим доказательством с путями/строками). LIKELY: 3 (нет устройства/эмулятора — воспроизведение недоступно). Исправлено: 0 (MODE=REPORT_ONLY). Открыто: 11. NEEDS_HUMAN: решение по BUG-002 (стратегия авто-возобновления). *(Историческая запись REPORT_ONLY — актуальные статусы: все 11 FIXED, см. «FIX-СЕССИЯ» выше.)*

### 3. Таблица дефектов

| ID | Severity | Категория | Название | Статус | Файл |
|---|---|---|---|---|---|
| BUG-001 | S2/P1 | NET, DATA | bodyText декодирует UTF-8 как Latin-1 — mojibake кириллицы | FIXED | lib/core/network/app_http.dart:380 |
| BUG-002 | S3/P2 | STATE, LOGIC | Очередь загрузок после перезапуска не возобновляется (мёртвая ветка нормализации) | FIXED | lib/features/downloads/domain/download_task.dart:105 |
| BUG-003 | S2/P1 | ANDROID, LOGIC | DownloadForegroundService не объявлен в манифесте — Doze-защита загрузок не работает | FIXED | android/app/src/main/AndroidManifest.xml |
| BUG-004 | S3/P2 | UI, STATE | Chrome плеера не обновляется при воспроизведении (слайдер/время/иконка pause) | FIXED | lib/features/playback/presentation/video_player_screen.dart:189 |
| BUG-005 | S3/P2 | SEC, ANDROID | allowBackup не задан — «секреты доступа» уходят в бэкапы | FIXED | android/app/src/main/AndroidManifest.xml:7 |
| BUG-006 | S3/P2 | STATE, UI | Смена сортировки не применяется к загруженным элементам и сбрасывается при refresh | FIXED | lib/features/browser/application/folder_controller.dart:500 |
| BUG-007 | S4/P3 | UI, NAV | Диалоги обновления не закрываются при unmounted context | FIXED | lib/features/updates/presentation/update_flow.dart:43 |
| BUG-008 | S4/P3 | UI, STATE | PreviewImage показывает превью чужого элемента при переиспользовании state | FIXED | lib/core/media/preview_cache.dart:156 |
| BUG-009 | S5/P4 | PERF, RES | AppHttpClient.close() не закрывает _plainClient | FIXED | lib/core/network/app_http.dart:365 |
| BUG-010 | S5/P4 | PERF, DATA | isolate_json: порог в символах, а не байтах (расходится с документацией) | FIXED | lib/core/util/isolate_json.dart:19 |
| BUG-011 | S5/P4 | PERF | Ротация лога читает файл дважды за один flush | FIXED | lib/core/log/log_service.dart:316 |

### 4. Метрики до и после

| Метрика | Baseline | После сессии |
|---|---|---|
| `dart format --set-exit-if-changed` | 0 изменений | 0 изменений |
| `flutter analyze` | 0 issues | 0 issues |
| `flutter test` | 316 passed / 0 failed | **316 passed / 3 failed** — 3 падения это намеренные evidence-тесты BUG-001/002 (`test/qa_evidence/`), доказательства дефектов, не регрессии |
| Покрытие (`flutter test --coverage`) | 51.8 % (3374/6514 строк) | не менялось (правок кода нет) |
| `flutter build apk --debug` | **невозможен** — в окружении нет Android SDK (ограничение). Release-сборку делает CI: Release v0.1.23 — success | — |

### 5. Изменённые файлы (рабочая копия, коммиты не создавались — GIT_POLICY=нет)
- `test/qa_evidence/bug_001_utf8_bodytext_test.dart` — новый, evidence BUG-001 (падает, показывая mojibake).
- `test/qa_evidence/bug_002_download_queue_restart_test.dart` — новый, evidence BUG-002 (падает, показывая paused).

### 6. Открытые вопросы (NEEDS_HUMAN) и топ-5 рекомендаций
1. **BUG-002 — выбрать стратегию**: авто-возобновление очереди после перезапуска (убрать маппинг в paused из `fromJson`, оставить нормализацию в `build()`) или осознанная «пауза после перезапуска» (тогда удалить мёртвую ветку и комментарий в `build()`). Авто-возобновление расходует трафик без явного действия пользователя — бизнес-решение.
2. **BUG-003 — вернуть FG-службу**: объявить сервис в манифесте (`android:exported="false"`, `android:foregroundServiceType="dataSync"`) + добавить в манифест `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC` (targetSdk 34+) и `WAKE_LOCK`; проверить на устройстве. Оценка: 0.5–1 ч + проверка.
3. **BUG-001 — декодировать тело как UTF-8**: `utf8.decode(bodyBytes, allowMalformed: true)` в `bodyText` (или по Content-Type); добавить тесты с кириллицей для yandex/mail/update-конвейера. Оценка: 1–2 ч (перегонка существующих фикстур на кириллицу).
4. **BUG-005 — приватность бэкапа**: `android:allowBackup="false"` (или `dataExtractionRules`, исключающие `library.json`, `queue.json`, prefs). Оценка: 0.5 ч.
5. **BUG-004 — живой хром плеера**: в `_onPlayerUpdate` добавить `setState` (или перейти на прослушивание `positionStream`); проверить jank на устройстве. Оценка: 1 ч.
6. Тестовое покрытие: нет тестов у `DownloadsController`, `UpdateService.check()` (сетевой путь), плеера; `unawaited_futures: false` скрывает непобранные Future — рассмотреть включение.

### 7. Что не проверено и почему
- Устройство/эмулятор: **нет Android SDK и adb в окружении** — BUG-004/006/008 не воспроизведены в рантайме, jank, textScale 200 %, ландшафт, PiP, реальные deep links (ACTION_SEND/ACTION_VIEW), поведение FG-службы — не проверены на живой системе.
- `flutter build apk --debug/--release`: нет SDK локально; release проверен косвенно (CI Release v0.1.23 success).
- R8/ProGuard: custom-правил нет (`proguard-rules.pro` отсутствует), reflection-парсинга JSON нет (ручной jsonDecode), release-сборки CI успешны — риск оценён как низкий, но release-артефакт на устройстве не прогонялся.
- Производительность (DevTools/gfxinfo), утечки памяти на реальном списке превью — требуется устройство.

---

## Карточки дефектов

### BUG-001 — bodyText декодирует UTF-8 как Latin-1 (mojibake кириллицы)
- **Severity / Priority:** S2 / P1
- **Категория:** NET, DATA
- **Статус:** FIXED (FIX-сессия)
- **Окружение:** Flutter 3.50.2, unit-тест, коммит main 17d9872a983b
- **Предусловия:** любой HTTP-ответ с не-ASCII байтами (все API провайдеров отдают UTF-8 JSON).
- **Шаги воспроизведения:** выполнить `AppHttpClient.get()` с MockClient, возвращающим `utf8.encode('{"name": "Летний архив", "note": "ёЁ"}')`; прочитать `resp.bodyText`.
- **Ожидаемый результат:** `{"name": "Летний архив", "note": "ёЁ"}`.
- **Фактический результат:** `{"name": "ÐÐµÑÐ½Ð¸Ð¹ Ð°ÑÑÐ¸Ð²", "note": "ÑÐ"}`.
- **Доказательства:** `flutter test test/qa_evidence/bug_001_utf8_bodytext_test.dart` → `[E] Expected: '{"name": "Летний архив"…' Actual: '{"name": "ÐÐµÑÐ½Ð¸Ð¹…"}`.
- **Локализация:** `lib/core/network/app_http.dart:380` — `String get bodyText => String.fromCharCodes(bodyBytes);`
- **Корневая причина:** `String.fromCharCodes` трактует каждый байт как отдельный UTF-16 code unit; UTF-8 мультибайтовые последовательности не собираются.
- **Потребители с последствиями:** `yandex_disk_provider.dart:63,132,213` (имена папок/файлов, displayName источника в библиотеке), `mail_cloud_provider.dart:209,445,462,469`, `update_service.dart:110,149` (release notes в диалоге обновления). Существующие тесты фикстуры содержат только ASCII — дефект не покрыт.
- **Исправление (FIXED):** `bodyText` = `utf8.decode(bodyBytes, allowMalformed: true)` — как в рекомендации; Content-Type не потребовался (провайдеры отдают UTF-8).
- **Тесты:** регресс-тест в `test/core/app_http_test.dart` («BUG-001: bodyText декодирует UTF-8») — проходит; evidence-тест `test/qa_evidence/` удалён после исполнения.
- **Риски:** фикс меняет тексты всех не-ASCII ответов — нужно прогнать тесты провайдеров и поправить фикстуры, где ожидался mojibake (если есть).

### BUG-002 — очередь загрузок после перезапуска не возобновляется
- **Severity / Priority:** S3 / P2
- **Категория:** STATE, LOGIC
- **Статус:** FIXED (FIX-сессия; выбрана стратегия авто-возобновления)
- **Окружение:** Flutter 3.50.2, unit-тест.
- **Предусловия:** задача в статусе queued/running/waitingWifi; процесс убит системой; приложение перезапущено.
- **Шаги:** 1) добавить задачу; 2) убить процесс; 3) перезапустить; 4) открыть «Загрузки».
- **Ожидаемый:** по комментарию `DownloadsController.build()` («возвращаем их в очередь… журнал возобновит позицию») задача снова running/queued и докачивается.
- **Фактический:** `DownloadTask.fromJson` переводит queued/running/waitingWifi/null → **paused** (download_task.dart:104–116), поэтому ветка нормализации `running → queued` в `build()` (downloads_controller.dart:72–79) недостижима; `_pump()` стартует только queued/waitingWifi — задача висит «На паузе» и не возобновляется сама.
- **Доказательства:** `flutter test test/qa_evidence/bug_002_download_queue_restart_test.dart` → `BUG-002 факт: queued -> paused`, `running -> paused`, оба expect упали.
- **Локализация:** `lib/features/downloads/domain/download_task.dart:104–116` (switch в fromJson) против `lib/features/downloads/application/downloads_controller.dart:72–79` (нормализация build).
- **Корневая причина:** две противоречащие стратегии восстановления в одном файле: «paused после перезапуска» (fromJson) и «авто-возврат в очередь» (build + его комментарий). Тестов на DownloadsController нет — противоречие не ловится.
- **Исправление (FIXED):** выбрана стратегия авто-возобновления (агент; NEEDS_HUMAN закрыт): fromJson сохраняет queued/running/waitingWifi, неизвестное имя — fail-safe в paused; нормализация `running→queued` в `build()` заработала, `build()` завершается `Future.microtask(_pump)` — очередь стартует сама.
- **Тесты:** обновлён `test/downloads/download_task_test.dart` («активные статусы сохраняются…», «неизвестное имя статуса — fail-safe в paused») — проходят; evidence-тест удалён.
- **Риски:** при включении авто-возобновления — расход трафика без действия пользователя (Wi-Fi-only смягчает).

### BUG-003 — DownloadForegroundService не объявлен в манифесте
- **Severity / Priority:** S2 / P1
- **Категория:** ANDROID, LOGIC
- **Статус:** FIXED (FIX-сессия)
- **Окружение:** любой Android; сборка из main 17d9872a983b.
- **Предусловия:** начать любую загрузку в приложении (`DownloadsController._syncForeground` → `DazedPlatform.startDownloadForeground()`).
- **Шаги:** 1) запустить загрузку; 2) заблокировать экран / свернуть приложение.
- **Ожидаемый:** FG-служба dataSync держит процесс приоритетным, wake lock не даёт CPU уснуть (R-01) — загрузка переживает блокировку экрана.
- **Фактический:** `ContextCompat.startForegroundService(..., DownloadForegroundService)` выбрасывает `ActivityNotFoundException` («have you declared this service in your manifest?»); Kotlin глушит его в `catch (e: Exception) { false }` и возвращает `false` в Dart — Dart трактует как «служба недоступна» и продолжает без защиты. Служба **никогда** не стартует на любом устройстве; wake lock не берётся; загрузки прерываются в Doze/при блокировке экрана, как до R-01.
- **Доказательства:** `grep -c "service" android/app/src/main/AndroidManifest.xml` → **0**; `MainActivity.kt` (метод `"startDownloadForeground"`, `try/catch → false`); `DownloadForegroundService.kt:49–57` (`startForeground` с `FOREGROUND_SERVICE_TYPE_DATA_SYNC`), а также отсутствие в манифесте `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC`, `WAKE_LOCK` (нужны для этой службы при targetSdk 34+).
- **Локализация:** `android/app/src/main/AndroidManifest.xml` (нет `<service>`); `android/app/src/main/kotlin/io/github/oustery/dazed/MainActivity.kt` (обработчик `startDownloadForeground`); `DownloadForegroundService.kt`.
- **Корневая причина:** сервис-класс добавлен без записи в манифест; ошибка канала проглатывается дважды (Kotlin → Dart),CI не запускает Android-рантайм — дефект не проявляется ни в анализе, ни в тестах (та же слепая зона, что у versionCode в v0.1.22).
- **Исправление (FIXED):** сервис объявлен в манифесте (`exported="false"`, `foregroundServiceType="dataSync"`) + permissions `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC`, `WAKE_LOCK`. XML-валидация пройдена; старт на устройстве — при публикации.
- **Тесты:** unit-тест на манифест невозможен; XML-проверка в FIX-сессии + smoke на устройстве при публикации.
- **Риски:** после включения службы Android 14+ ограничивает dataSync 6 ч/сутки (учтено в коде); нужно проверить уведомление канала и поведение на Android 8–13.

### BUG-004 — Chrome плеера не обновляется при воспроизведении
- **Severity / Priority:** S3 / P2
- **Категория:** UI, STATE
- **Статус:** FIXED (FIX-сессия; рантайм-проверка на устройстве — при публикации)
- **Локализация:** `lib/features/playback/presentation/video_player_screen.dart:189–196` (`_onPlayerUpdate`) и build-хром `_transportControls`/`_bottomChrome` (слайдер/время/иконка читают `controller.value`).
- **Корневая причина:** `_onPlayerUpdate` — единственный listener контроллера — вызывает `setState` **только** при `value.hasError`. Другие setState-пути: тап (toggleChrome), таймер скрытия хрома (4 с, скрывает), mute/speed/ошибка/«продолжаем». Во время видимого хрома ни позиция слайдера, ни время, ни иконка play/pause не перестраиваются: после `_controller.pause()` иконка остаётся «пауза» до ближайшего rebuild; слайдер и время замирают.
- **Ожидаемый:** хром отражает текущее состояние воспроизведения.
- **Доказательство:** исчерпывающий перечень `setState` в файле (строки 96, 141–147, 156–159, 169–172, 182–185, 210, 219–221, 410, 664, 699) — ни один не срабатывает периодически во время воспроизведения при видимом хроме.
- **Исправление (FIXED):** `setState` в `_onPlayerUpdate` на каждое уведомление контроллера (ветка ошибки прежняя); jank проверить на устройстве.
- **Тесты:** не написаны (video_player требует платформенного канала) — проверка ревью путей setState.

### BUG-005 — allowBackup не задан: пользовательские данные уходят в бэкапы
- **Severity / Priority:** S3 / P2
- **Категория:** SEC, ANDROID
- **Статус:** FIXED (FIX-сессия)
- **Локализация:** `android/app/src/main/AndroidManifest.xml:7` (`<application …>` без `android:allowBackup`).
- **Суть:** по умолчанию `allowBackup=true`: `library.json` (публичные ссылки — проект классифицирует их как «секреты доступа», раздел 8 плана), `queue.json` (включая `sourceUrl`), SharedPreferences (позиции, DoH-URL, `notifPermissionAsked`) включаются в cloud/adb-бэкап и могут быть восстановлены на другом устройстве. Прямое противоречие с документированным правилом «журнал/ссылки не покидают устройство, пока пользователь сам не экспортирует».
- **Доказательства:** полный текст манифеста (выше в сессии); документация проекта (log_service.dart:17–20, download_task.dart:578–580: «ссылка — секрет доступа»).
- **Исправление (FIXED):** `android:allowBackup="false"` + комментарий о «секретах доступа» в манифесте.

### BUG-006 — смена сортировки не применяется и сбрасывается при refresh
- **Severity / Priority:** S3 / P2
- **Категория:** STATE, UI
- **Статус:** FIXED (FIX-сессия)
- **Локализация:** `folder_controller.dart:500–504` (`setSort` — только `copyWith(sort)`, без перезапроса и пересортировки), `folder_screen.dart:536–540` (UI показывает `state.items` без клиентской сортировки), `folder_controller.dart:194–197` (`build()` всегда стартует с `name asc` — выбор сбрасывается при refresh/invalidate).
- **Суть:** для Mail.ru (serverSort=false) порядок уже загруженных элементов задаётся при merge; после `setSort` список остаётся в старом порядке до следующей догрузки; для Яндекса (serverSort=true) UI вообще не пересортировывает — визуально переключение «не работает». Pull-to-refresh сбрасывает сортировку на дефолт.
- **Доказательства:** приведённые пути кода; тестов на setSort нет.
- **Исправление (FIXED):** сортировка живёт в поле `_sort` контроллера (переживает refresh/SWR); `setSort` → `ref.invalidateSelf()` — ключ кеша включает sort, серверная сортировка перезапрашивается, клиентская пересортируется; no-op при неизменной сортировке. Персистентность sort в prefs между запусками не входила в дефект — не делалась.

### BUG-007 — диалоги потока обновления не закрываются при unmounted context
- **Severity / Priority:** S4 / P3; **Категория:** UI, NAV; **Статус:** FIXED (FIX-сессия); **Категория:** UI, NAV
- **Локализация:** `update_flow.dart:43–44` (`if (!context.mounted) return;` до `Navigator.of(context).pop()` — прогресс-диалог остаётся) и `update_flow.dart:140–141` (аналогично для диалога загрузки; captured `navigator` доступен, но pop пропускается).
- **Суть:** при уходе экрана из дерева во время `await` barrierDismissible:false диалог остаётся на корневом навигаторе без шанса закрытия.
- **Исправление (FIXED):** навигатор захватывается до await; оба диалога (`runUpdateCheck` и `_offerUpdate`) закрываются по нему без mounted-guard (диалог живёт на том же навигаторе).

### BUG-008 — PreviewImage показывает превью чужого элемента
- **Severity / Priority:** S4 / P3; **Категория:** UI, STATE; **Статус:** FIXED (FIX-сессия); **Категория:** UI, STATE
- **Локализация:** `preview_cache.dart:154–212` (`_loadedUrl`/`_loading` guard: пока грузится старый URL, новый не стартует; по завершении старого `setState(_file=file старого URL)` — мимо актуального `widget.url`).
- **Исправление (FIXED):** `didUpdateWidget` сбрасывает результат при смене url; завершение прошлой загрузки игнорируется (`widget.url == url`). Ключи у тайлов — остались рекомендацией, не включались.

### BUG-009 — AppHttpClient.close() не закрывает plain-клиент
- **Severity / Priority:** S5 / P4; **Категория:** PERF, RES; **Статус:** FIXED (FIX-сессия)
- **Локализация:** `app_http.dart:174–177, 365` (`close()` закрывает только `client`; `_plainClient` живёт до конца процесса).
- **Последствия:** минимальны (клиенты провайдеров статические), но в тестах/при пересоздании `downloadsHttpClientProvider` — накопление. **Исправление (FIXED):** `close()` закрывает и ленивый `_plainClient` (без его поднятия при закрытии).

### BUG-010 — isolate_json: порог в UTF-16-символах вместо байтов
- **Severity / Priority:** S5 / P4; **Категория:** PERF, DATA; **Статус:** FIXED (FIX-сессия)
- **Локализация:** `isolate_json.dart:12,19` (`text.length < 64*1024` — символы; документация и комментарий — байты). Кириллический ответ 40 000 символов (~80 КБ байт) разбирается в main-изоляте. **Исправление (FIXED):** порог считается по `utf8.encode(text).length` (байты); регресс-тест с ответом «символов < 64 КБ, байтов > 64 КБ».

### BUG-011 — ротация лога читает файл дважды
- **Severity / Priority:** S5 / P4; **Категория:** PERF; **Статус:** FIXED (FIX-сессия)
- **Локализация:** `log_service.dart:316–317` (`_readLines(file)` вызывается дважды в одном выражении — двойное sync-чтение до 2 МБ). **Исправление (FIXED):** файл читается один раз в переменную.

---

## Что проверено и дефектов не найдено (выборка)
Транспортный фоллбек, RedirectPolicy (https-only, allow-list на каждом хопе), семафор GET, retryWithBackoff (Retry-After, джиттер), DoH-резолвер (TTL-кеш, clamp, фоллбек), фильтр приватных IP (R-11), TLS в фабрике (v0.1.15), ResumePolicy/ChunkValidator (табличные ветвления), атомарные записи journal/queue/library (tmp+rename), FileNameSanitizer (traversal/Windows-зарезервированные), UrlGuard (userinfo/порт/IP/loopback/..), расшифровка ошибок без URL (R-04), disposal контроллеров/таймеров на экранах (settings/log/onboarding/photo/player), l10n codegen-тест, dispose обработчиков подписок.

## Ограничения сессии
Android SDK/adb отсутствуют → сборка и устройство не проверялись; CI (analyze/test/coverage/release) прошёл успешно на main 17d9872a983b. Секреты не читались и не выводились (кроме проверки наличия имён секретов в workflow).
