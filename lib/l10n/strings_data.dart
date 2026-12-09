/// Единый источник строк локализации (R-07, итерация «Качество кода»).
///
/// Зачем: прежде строки жили в strings.dart рядом с геттерами, и
/// целостность ключей RU/EN контролировалась только smoke-тестом. Теперь
/// карты — единственный источник: геттеры генерируются из них
/// (tool/gen_strings.dart -> lib/l10n/strings_keys.g.dart), а тесты
/// проверяют полноту обоих языков и актуальность генерации.
library;

const Map<String, String> kStringsRu = {
  'appName': 'Dazed',
  'cancel': 'Отмена',
  'delete': 'Удалить',
  'save': 'Сохранить',
  'retry': 'Повторить',
  'close': 'Закрыть',
  'open': 'Открыть',
  'later': 'Позже',
  'ok': 'ОК',
  'loading': 'Загрузка…',
  'notNow': 'Не сейчас',

  'libraryTitle': 'Библиотека',
  'libraryEmptyTitle': 'Добавьте первую публичную ссылку',
  'libraryEmptyBody':
      'Вставьте публичную ссылку Яндекс Диска или Облака Mail.ru — приложение покажет содержимое и скачает файлы. Аккаунт не требуется.',
  'libraryEmptyCta': 'Добавить ссылку',
  'addLinkTooltip': 'Добавить ссылку',
  'searchSourcesHint': 'Поиск по источникам',
  'favoritesSection': 'Избранное',
  'downloadsTitle': 'Загрузки',
  'settingsTooltip': 'Настройки',
  'deleteSourceTitle': 'Удалить источник?',
  'deleteSourceBody':
      'Ссылка и заметка будут удалены из библиотеки. Уже скачанные файлы останутся на устройстве — удаляйте их отдельно в разделе «Загрузки».',
  'lastOpened': 'Последнее открытие',
  'neverOpened': 'Не открывался',
  'openProviderPage': 'Открыть у провайдера',
  'providerYandex': 'Яндекс Диск',
  'providerMail': 'Облако Mail.ru',
  'tagExperimental': 'экспериментально',

  'addTitle': 'Добавить ссылку',
  'addUrlHint': 'Публичная ссылка (https://…)',
  'addNameHint': 'Название (необязательно)',
  'addNoteHint': 'Заметка (необязательно)',
  'addButton': 'Добавить',
  'addChecking': 'Проверяем ссылку…',
  'addInvalid':
      'Не похоже на публичную ссылку Яндекс Диска или Облака Mail.ru. Ссылка должна начинаться с https://',
  'addAlreadyExists': 'Эта ссылка уже есть в библиотеке.',
  'addExistsTitle': 'Ссылка уже добавлена',
  'addExistsBody':
      'Дубликат не создаётся без подтверждения. Добавить ещё одну копию?',
  'addAnyway': 'Всё равно добавить',
  'addSuccess': 'Источник добавлен',
  'pasteTooltip': 'Вставить',
  'folderName': 'публичная папка',
  'fileKind': 'файл',

  'errorTitle': 'Ошибка',
  'errInvalidLinkTitle': 'Ссылка не распознана',
  'errInvalidLinkBody':
      'Поддерживаются публичные ссылки Яндекс Диска (yadi.sk, disk.yandex.ru) и Облака Mail.ru (cloud.mail.ru/public/…).',
  'errNotFoundTitle': 'Ресурс недоступен',
  'errNotFoundBody':
      'Ссылка не найдена: возможно, она отозвана владельцем или истекла.',
  'errAccessDeniedTitle': 'Доступ запрещён',
  'errAccessDeniedBody':
      'Провайдер не разрешает открыть этот ресурс без входа в аккаунт. Dazed не обходит ограничения доступа.',
  'errPasswordTitle': 'Ссылка защищена паролем',
  'errPasswordBody':
      'Штатный способ ввода пароля без входа в аккаунт для этого провайдера недоступен. Откройте ссылку на сайте провайдера.',
  'errRateLimitedTitle': 'Слишком много запросов',
  'errRateLimitedBody':
      'Провайдер ограничил частоту. Попробуйте позже — повтор выполнится автоматически.',
  'errNetworkTitle': 'Проблема с сетью',
  'errNetworkBody':
      'Сеть недоступна или сервис не отвечает. Проверьте соединение и повторите.',
  'errUnsupportedTitle': 'Не поддерживается',
  'errUnsupportedBody':
      'Формат или возможность не поддерживаются этой версией Dazed.',
  'errProviderChangedTitle': 'Провайдер изменил ответы',
  'errProviderChangedBody':
      'Сервис отвечает нестандартно — возможно, изменился интерфейс. Мы уже обрабатываем такие случаи в новых версиях.',
  'errGenericBody': 'Что-то пошло не так. Повторите попытку позже.',
  'errStorageTitle': 'Проблема с хранилищем',
  'errStorageBody':
      'Недостаточно места или хранилище недоступно. Проверьте свободное место в настройках.',

  'folderSearchHint': 'Поиск в папке',
  'folderSearchScope':
      'Поиск работает только по уже загруженным элементам папки, а не по всему облаку.',
  'folderEmpty': 'Папка пуста',
  'folderEmptyFiltered': 'Ничего не найдено в загруженной части папки',
  'sortMenu': 'Сортировка',
  'sortName': 'По имени',
  'sortDate': 'По дате',
  'sortSize': 'По размеру',
  'sortAscending': 'По возрастанию',
  'listTooltip': 'Список',
  'gridTooltip': 'Сетка',
  'loadMore': 'Загрузить ещё',
  'itemsLoadedCount': 'Загружено элементов',
  'partialNotice': 'Показана часть папки — используйте «Загрузить ещё»',

  'downloadsEmptyTitle': 'Нет загрузок',
  'downloadsEmptyBody':
      'Файлы, скачанные из публичных ссылок, появятся здесь. Хранение локальное, без облака.',
  'statusQueued': 'В очереди',
  'statusRunning': 'Загрузка',
  'statusPaused': 'Пауза',
  'statusCompleted': 'Готово',
  'statusFailed': 'Ошибка',
  'statusCancelled': 'Отменено',
  'statusWaitingWifi': 'Ожидание Wi-Fi',
  'pauseTooltip': 'Пауза',
  'resumeTooltip': 'Продолжить',
  'cancelTooltip': 'Отменить',
  'retryTaskTooltip': 'Повторить',
  'exportTooltip': 'Сохранить в…',
  'shareTooltip': 'Поделиться',
  'removeTooltip': 'Убрать из списка',

  // v0.1.16 (волна 1 аудита): приём ссылки на главном, мультивыбор,
  // место сохранения, офлайн-баннер, онбординг.
  'libLinkHint': 'Ссылка на облако…',
  'libLinkExample': 'Яндекс Диск или Облако Mail.ru — без аккаунта',
  'libLinkPaste': 'Вставить из буфера',
  'libLinkOpen': 'Открыть содержимое',
  'libLinkInvalid': 'Это не похоже на публичную ссылку облака',
  'libLinkReady': 'Публичная папка готова к просмотру',
  'quickOpenLabel': 'Быстрое открытие по ссылке',
  'quickOpenNoAccount': 'Без аккаунта',
  'savedSourcesTitle': 'Сохранённые источники',
  'selEnter': 'Выбрать файлы',
  'selTitle': 'Выбрано: {n}',
  'selDownload': 'Скачать ({n})',
  'selDownloadAll': 'Скачать всё ({n})',
  'selSelectAll': 'Выбрать все файлы',
  'selExit': 'Отменить выбор',
  // Волна 3 (аудит 6.8): динамическая озвучка FAB мультивыбора.
  'selFabSemantic': 'Скачать выбранные файлы: {n}',
  'selFabSemanticSize': 'Скачать выбранные файлы: {n}, {size}',
  'selQueued': 'В очередь добавлено: {n}',
  'downloadedBadge': 'Скачано',
  'selectedLabel': 'Выбрано',
  'downloadAllTooltip': 'Скачать все файлы из загруженной части папки',
  'saveLocationTitle': 'Место сохранения',
  'saveLocationApp': 'Папка приложения (приватная)',
  'saveLocationTree': 'Выбранная папка',
  'saveLocationHint':
      'Готовые файлы автоматически копируются в выбранную папку. Копия остаётся и в приложении — для быстрого просмотра.',
  'saveLocationPick': 'Выбрать папку…',
  'saveLocationReset': 'Вернуть в папку приложения',
  'saveLocationSet': 'Файлы будут копироваться в выбранную папку',
  'saveLocationSetFail': 'Не удалось использовать выбранную папку',
  'downloadsStorageNote':
      'Файлы хранятся в папке приложения. Открывайте, делитесь или сохраняйте их в любые папки отсюда.',
  'downloadsStorageTree':
      'Готовые файлы копируются в выбранную папку. Изменить: Настройки — Место сохранения.',
  'obTitle1': 'Вставьте ссылку',
  'obBody1':
      'Публичная ссылка на облако — Dazed сам распознает провайдера. Без входа в аккаунт.',
  'obTitle2': 'Смотрите содержимое',
  'obBody2':
      'Папки, фото и видео открываются сразу: посмотрите, что внутри, до скачивания.',
  'obTitle3': 'Скачивайте',
  'obBody3':
      'Выберите файлы или всю папку — прогресс и результат видны всегда. Файлы остаются на устройстве.',
  'obStart': 'Начать',
  'obNext': 'Далее',
  'obSkip': 'Пропустить',
  'obSemantic1': 'Шаг 1 из 3: вставка ссылки',
  'obSemantic2': 'Шаг 2 из 3: просмотр содержимого',
  'obSemantic3': 'Шаг 3 из 3: скачивание файлов',
  // Волна 3 (аудит 5.7): карточка первого запуска над пустой библиотекой.
  'obCardText':
      'Вставьте публичную ссылку — приложение покажет и скачает файлы. Без аккаунта.',
  'obCardGotIt': 'Понятно',
  'obCardHow': 'Как это работает',
  'exportSuccess': 'Файл сохранён в выбранное место',
  'exportFailed':
      'Не удалось сохранить: место недоступно или отказано в доступе',
  'wifiOnlyBanner': 'Загрузки ждут Wi-Fi (включён режим «только Wi-Fi»)',
  'downloadedFilesTitle': 'Скачанные файлы',
  'downloadFile': 'Скачать',
  'openExternally': 'Открыть во внешнем приложении',
  'externalOpenWarning':
      'Внешнее приложение получит копию файла. Временные ссылки не передаются.',
  'speedOf': 'Скорость',

  'playerCodecError': 'Кодек или формат не поддерживается устройством',
  'playerUrlExpired': 'Временная ссылка истекла — обновляем адрес…',
  'playerPlay': 'Воспроизвести',
  'playerPause': 'Пауза',
  'playerFullscreen': 'Полноэкранный режим',
  'playerSpeed': 'Скорость',
  // Макет CloudBox: нижний док плеера — mute / PiP / доп. параметры.
  'playerPip': 'Картинка в картинке',
  'playerMute': 'Выключить звук',
  'playerUnmute': 'Включить звук',
  'playerMore': 'Дополнительные параметры',
  // Волна 3 (аудит 6.7): DoubleTap-зоны ±10 с и «Продолжаем с 12:34».
  'playerSeekBack10': 'Перемотать на 10 секунд назад',
  'playerSeekForward10': 'Перемотать на 10 секунд вперёд',
  'playerResume': 'Продолжаем с {t}',
  'photoLoadFailed': 'Не удалось загрузить изображение',
  'videoUnsupported':
      'Формат видео не поддерживается. Попробуйте открыть во внешнем приложении.',

  'settingsTitle': 'Настройки',
  'sectionAppearance': 'Внешний вид',
  'themeLabel': 'Тема',
  // Макет CloudBox: сегмент темы «Авто» (прежде «Системная»).
  'themeAuto': 'Авто',
  'themeSystem': 'Системная',
  'themeLight': 'Светлая',
  'themeDark': 'Тёмная',
  'languageLabel': 'Язык',
  'languageSystem': 'Авто',
  'sectionNetwork': 'Сеть',
  'wifiOnly': 'Загрузки только по Wi-Fi',
  'wifiOnlyDesc': 'Мобильный трафик не расходуется: задачи ждут Wi-Fi.',
  'sectionStorage': 'Хранилище',
  'cacheLimit': 'Лимит кеша предпросмотров',
  'cacheLimitDesc': 'Старые превью удаляются автоматически (LRU).',
  'clearCache': 'Очистить кеш',
  'cacheCleared': 'Кеш очищен',
  'cacheSizeLabel': 'Кеш сейчас',
  'clearCacheDesc': 'Размер кеша — справа. Нажмите, чтобы очистить.',
  'filterAll': 'Все',
  'filterActive': 'Активные',
  'filterDone': 'Готовые',
  'filterFailed': 'С ошибками',
  'clearSearchTooltip': 'Очистить поиск',
  'snackbarOpen': 'Открыть',
  'notifDownloadDoneTitle': 'Загрузка завершена',
  'diagTitle': 'Проверка соединения',
  'diagChecking': 'Проверяем…',
  'diagHint':
      'Разрешение INTERNET выдаётся приложению при установке — запрашивать его в рантайме Android не позволяет. Если хост ниже недоступен, его блокирует сеть: VPN, частный DNS или оператор.',
  'diagLastError': 'Последняя ошибка',
  'diagAction': 'Проверить соединение',
  'diagHostYandex': 'Яндекс Диск',
  'diagHostMail': 'Облако Mail.ru',
  'diagHostGitHub': 'GitHub (обновления)',
  'diagDnsFail': 'DNS не отвечает',
  'diagHttpsFail': 'HTTPS',
  'diagPlainOk':
      'без фабрики подключений: OK ({status}) — причина была в приложении, оно уже переключилось на прямой клиент',
  'diagPlainFail':
      'без фабрики подключений: та же ошибка — хост блокирует сеть, а не приложение',
  'diagCopyReport': 'Скопировать отчёт',
  'diagCopied': 'Отчёт скопирован — вставьте его в чат с разработчиком',
  'diagTlsHint':
      'TLS-рукопожатие отклонено при рабочей сети. Это признак HTTPS-фильтрации: антивирус, «частный DNS» с фильтром, корпоративный профиль или DPI перехватывают соединения. Браузер может работать, потому что доверяет сертификату фильтра, а приложение — нет. Отключите фильтрацию для Dazed или попробуйте другую сеть (мобильную вместо Wi-Fi).',
  'sectionDiagnostics': 'Диагностика',
  // Макет CloudBox: единая секция библиотеки и диагностики.
  'sectionLibraryDiagnostics': 'Библиотека и диагностика',
  'logTitle': 'Журнал приложения',
  'logDesc': 'Полный лог: HTTP-запросы, провайдеры, загрузки, ошибки',
  'logEntryCount': 'Записей: {n}',
  'logTruncated': 'Буфер полон, старые записи вытеснены (потеряно: {n})',
  'logFileUnavailable': 'Запись журнала на диск недоступна',
  'logCopyAll': 'Копировать всё',
  'logExport': 'Экспорт в файл',
  'logClear': 'Очистить журнал',
  'logCleared': 'Журнал очищен',
  'logCopied': 'Скопировано записей: {n}',
  'logExportSaved': 'Журнал сохранён в выбранный файл',
  'logExportFailed': 'Не удалось сохранить журнал',
  'logSearchHint': 'Поиск по журналу',
  'logFilterAll': 'Все',
  'logLevelDebug': 'Отладочные записи (D)',
  'logLevelInfo': 'Информация (I)',
  'logLevelWarn': 'Предупреждения (W)',
  'logLevelError': 'Ошибки (E)',
  'logEmpty': 'Журнал пуст',
  'logNewEntries': '{n} новых',
  'logClearTitle': 'Очистить журнал?',
  'logClearBody':
      'Буфер в памяти и файл на диске будут очищены. Восстановить записи нельзя.',
  'logCopyEntry': 'Копировать запись',
  'logPrivacyNote':
      'Журнал содержит адреса ссылок и подробности запросов — это нужно для диагностики. Он остаётся на устройстве и передаётся наружу только по вашему действию: «Копировать» или «Экспорт».',
  'sectionAbout': 'О приложении',
  'versionLabel': 'Версия',
  'checkUpdates': 'Проверить обновления',
  'autoUpdateTitle': 'Обновлять автоматически',
  'updatesDesc':
      'Проверяется последний релиз на GitHub. Установка только с вашего согласия.',
  'privacyNote':
      'Без аккаунта, аналитики и телеметрии. Публичные ссылки хранятся только на устройстве и не отправляются никуда, кроме самого провайдера.',
  'licensesLabel': 'Лицензии',

  'updateAvailableTitle': 'Доступна новая версия',
  'updateAction': 'Обновить',
  'updateUpToDate': 'Установлена последняя версия',
  'updateChecking': 'Проверяем обновления…',
  'updateFailed':
      'Не удалось проверить обновления (нет сети или GitHub недоступен)',
  'updateDownloading': 'Скачиваем обновление…',
  'updateInstallPermission': 'Нужно разрешение на установку',
  'updateInstallPermissionDesc':
      'Android требует явно разрешить установку из Dazed. Это системная настройка для приложения, не вход в аккаунт.',
  'updateGrantPermission': 'Разрешить',
  'updateIntegrityFailed':
      'Проверка целостности обновления не пройдена — установка отменена',
  'updateNotes': 'Что нового',
  'updateSize': 'Размер',

  // R-15: офлайн-режим
  'offlineBanner': 'Нет сети — библиотека и сохранённые папки доступны',
  'backToLibrary': 'В библиотеку',
  'etaSec': '~{n} с',
  'etaMin': '~{n} мин',
  'etaHour': '~{n} ч',
  'shownOfTotal': 'Показано: {n} из {m}',
  'shownCount': 'Показано: {n}',
  'sortSheetTitle': 'Сортировка',
  'sortSheetAsc': 'По возрастанию',
  'sortSheetDesc': 'По убыванию',
  'clearCacheConfirmTitle': 'Очистить кеш?',
  'clearCacheConfirmBody':
      'Предпросмотры и миниатюры будут удалены — они загрузятся заново при просмотре. Скачанные файлы останутся.',
  'dohListDesc':
      'Пресеты: Cloudflare (1.1.1.1), Google (8.8.8.8) или свой адрес (только https).',
  'skeletonGridSemantic': 'Загрузка содержимого папки',
  'offlineSnapshot': 'Показан сохранённый снимок папки — сеть недоступна',
  'folderRefreshedOffline': 'Обновление отложено: нет сети',

  // R-16: pull-to-refresh
  'libraryRefreshed': 'Библиотека обновлена',
  'folderRefreshed': 'Папка обновлена',

  // R-17: DNS-over-HTTPS
  'dohLabel': 'DNS-over-HTTPS',
  'dohDesc': 'Имена резолвит доверенный сервер; при сбое — системный DNS',
  'dohOff': 'Выключен',
  // Макет CloudBox: короткая метка сегмента (трёхстрочный перенос
  // «Выключен» в 4 колонках не влезает).
  'dohOffShort': 'Выкл',
  'dohCloudflare': 'Cloudflare',
  'dohGoogle': 'Google',
  'dohCustom': 'Свой',
  'dohCustomHint': 'https://example.com/dns-query',
  'dohCustomInvalid': 'Нужен корректный https-адрес',
  'diagDohFallback': 'DoH недоступен — использован системный DNS',

  // R-24: экспорт/импорт библиотеки
  'exportLibrary': 'Экспорт библиотеки',
  'exportLibraryDesc': 'Сохранить источники в JSON-файл',
  'importLibrary': 'Импорт библиотеки',
  'importLibraryDesc': 'Добавить источники из файла экспорта',
  'exportSaved': 'Экспорт сохранён',
  'exportSaveFailed': 'Не удалось сохранить файл',
  'importDone': 'Импорт: добавлено {n}, дубликатов {d}',
  'importFailed': 'Не удалось импортировать: это не файл экспорта Dazed',

  // R-06: семантика жестов
  'semanticsDownload': 'Скачать',

  'unitBytes': 'Б',
  'unitKb': 'КБ',
  'unitMb': 'МБ',
  'unitGb': 'ГБ',
  'unitTb': 'ТБ',
  'perSecond': '/с',
};

const Map<String, String> kStringsEn = {
  'appName': 'Dazed',
  'cancel': 'Cancel',
  'delete': 'Delete',
  'save': 'Save',
  'retry': 'Retry',
  'close': 'Close',
  'open': 'Open',
  'later': 'Later',
  'ok': 'OK',
  'loading': 'Loading…',
  'notNow': 'Not now',

  'libraryTitle': 'Library',
  'libraryEmptyTitle': 'Add your first public link',
  'libraryEmptyBody':
      'Paste a Yandex Disk or Mail.ru Cloud public link — the app shows the contents and downloads the files. No account required.',
  'libraryEmptyCta': 'Add link',
  'addLinkTooltip': 'Add link',
  'searchSourcesHint': 'Search sources',
  'favoritesSection': 'Favorites',
  'downloadsTitle': 'Downloads',
  'settingsTooltip': 'Settings',
  'deleteSourceTitle': 'Remove source?',
  'deleteSourceBody':
      'The link and note will be removed from the library. Already downloaded files stay on the device — remove them separately in Downloads.',
  'lastOpened': 'Last opened',
  'neverOpened': 'Never opened',
  'openProviderPage': 'Open at provider',
  'providerYandex': 'Yandex Disk',
  'providerMail': 'Mail.ru Cloud',
  'tagExperimental': 'experimental',

  'addTitle': 'Add link',
  'addUrlHint': 'Public link (https://…)',
  'addNameHint': 'Name (optional)',
  'addNoteHint': 'Note (optional)',
  'addButton': 'Add',
  'addChecking': 'Checking the link…',
  'addInvalid':
      'Does not look like a Yandex Disk or Mail.ru Cloud public link. The link must start with https://',
  'addAlreadyExists': 'This link is already in the library.',
  'addExistsTitle': 'Link already added',
  'addExistsBody':
      'Duplicates are not created without confirmation. Add another copy?',
  'addAnyway': 'Add anyway',
  'addSuccess': 'Source added',
  'pasteTooltip': 'Paste',
  'folderName': 'public folder',
  'fileKind': 'file',

  'errorTitle': 'Error',
  'errInvalidLinkTitle': 'Link not recognized',
  'errInvalidLinkBody':
      'Supported links are Yandex Disk (yadi.sk, disk.yandex.ru) and Mail.ru Cloud (cloud.mail.ru/public/…).',
  'errNotFoundTitle': 'Resource unavailable',
  'errNotFoundBody':
      'The link was not found: it may have been revoked or expired.',
  'errAccessDeniedTitle': 'Access denied',
  'errAccessDeniedBody':
      'The provider does not allow opening this resource without an account. Dazed does not bypass access restrictions.',
  'errPasswordTitle': 'Password-protected link',
  'errPasswordBody':
      'There is no supported way to enter a password without an account for this provider. Open the link on the provider site.',
  'errRateLimitedTitle': 'Too many requests',
  'errRateLimitedBody':
      'The provider limited the request rate. Try later — the retry happens automatically.',
  'errNetworkTitle': 'Network problem',
  'errNetworkBody':
      'Network unavailable or the service does not respond. Check the connection and retry.',
  'errUnsupportedTitle': 'Unsupported',
  'errUnsupportedBody':
      'The format or capability is not supported by this version of Dazed.',
  'errProviderChangedTitle': 'Provider changed its responses',
  'errProviderChangedBody':
      'The service responds in an unexpected way — the interface may have changed. Newer versions handle such cases.',
  'errGenericBody': 'Something went wrong. Please try again later.',
  'errStorageTitle': 'Storage problem',
  'errStorageBody':
      'Not enough space or storage unavailable. Check free space in settings.',
  'diagCopyReport': 'Copy report',
  'diagCopied': 'Report copied — paste it into the support chat',
  'diagTlsHint':
      'TLS handshake rejected on a working network. This is a sign of HTTPS filtering: antivirus, filtering «Private DNS», a corporate profile or DPI intercepting connections. A browser may work because it trusts the filter certificate; the app does not. Disable filtering for Dazed or try another network (mobile instead of Wi-Fi).',

  'folderSearchHint': 'Search in folder',
  'folderSearchScope':
      'Search works only over the folder items already loaded, not the whole cloud.',
  'folderEmpty': 'Folder is empty',
  'folderEmptyFiltered': 'Nothing found in the loaded part of the folder',
  'sortMenu': 'Sort',
  'sortName': 'By name',
  'sortDate': 'By date',
  'sortSize': 'By size',
  'sortAscending': 'Ascending',
  'listTooltip': 'List',
  'gridTooltip': 'Grid',
  'loadMore': 'Load more',
  'itemsLoadedCount': 'Items loaded',
  'partialNotice': 'Showing part of the folder — use “Load more”',

  'downloadsEmptyTitle': 'No downloads',
  'downloadsEmptyBody':
      'Files downloaded from public links appear here. Storage is local, no cloud.',
  'statusQueued': 'Queued',
  'statusRunning': 'Downloading',
  'statusPaused': 'Paused',
  'statusCompleted': 'Done',
  'statusFailed': 'Failed',
  'statusCancelled': 'Cancelled',
  'statusWaitingWifi': 'Waiting for Wi-Fi',
  'pauseTooltip': 'Pause',
  'resumeTooltip': 'Resume',
  'cancelTooltip': 'Cancel',
  'retryTaskTooltip': 'Retry',
  'exportTooltip': 'Save to…',
  'shareTooltip': 'Share',
  'removeTooltip': 'Remove from list',

  // v0.1.16 (audit wave 1): link field on library, multi-select,
  // save location, offline banner, onboarding.
  'libLinkHint': 'Cloud link…',
  'libLinkExample': 'Yandex Disk or Mail.ru Cloud — no account needed',
  'libLinkPaste': 'Paste from clipboard',
  'libLinkOpen': 'Open contents',
  'libLinkInvalid': 'This does not look like a public cloud link',
  'libLinkReady': 'Public folder is ready to browse',
  'quickOpenLabel': 'Quick open by link',
  'quickOpenNoAccount': 'No account',
  'savedSourcesTitle': 'Saved sources',
  'selEnter': 'Select files',
  'selTitle': 'Selected: {n}',
  'selDownload': 'Download ({n})',
  'selDownloadAll': 'Download all ({n})',
  'selSelectAll': 'Select all files',
  'selExit': 'Clear selection',
  // Wave 3 (audit 6.8): dynamic screen-reader label of the selection FAB.
  'selFabSemantic': 'Download selected files: {n}',
  'selFabSemanticSize': 'Download selected files: {n}, {size}',
  'selQueued': 'Queued: {n}',
  'downloadedBadge': 'Downloaded',
  'selectedLabel': 'Selected',
  'downloadAllTooltip': 'Download all files from the loaded part of the folder',
  'saveLocationTitle': 'Save location',
  'saveLocationApp': 'App folder (private)',
  'saveLocationTree': 'Chosen folder',
  'saveLocationHint':
      'Finished files are automatically copied to the chosen folder. A copy also stays in the app for quick viewing.',
  'saveLocationPick': 'Choose folder…',
  'saveLocationReset': 'Back to the app folder',
  'saveLocationSet': 'Files will be copied to the chosen folder',
  'saveLocationSetFail': 'Could not use the chosen folder',
  'downloadsStorageNote':
      'Files live in the app folder. Open, share or save them anywhere from here.',
  'downloadsStorageTree':
      'Finished files are copied to the chosen folder. Change it: Settings — Save location.',
  'obTitle1': 'Paste a link',
  'obBody1':
      'A public cloud link — Dazed detects the provider itself. No account needed.',
  'obTitle2': 'Browse contents',
  'obBody2':
      'Folders, photos and videos open right away: see what is inside before downloading.',
  'obTitle3': 'Download',
  'obBody3':
      'Pick files or the whole folder — progress and results are always visible. Files stay on your device.',
  'obStart': 'Get started',
  'obNext': 'Next',
  'obSkip': 'Skip',
  'obSemantic1': 'Step 1 of 3: paste a link',
  'obSemantic2': 'Step 2 of 3: browse contents',
  'obSemantic3': 'Step 3 of 3: download files',
  // Wave 3 (audit 5.7): first-launch card over the empty library.
  'obCardText':
      'Paste a public link — the app shows and downloads the files. No account.',
  'obCardGotIt': 'Got it',
  'obCardHow': 'How it works',
  'exportSuccess': 'File saved to the chosen location',
  'exportFailed':
      'Could not save: destination unavailable or permission denied',
  'wifiOnlyBanner': 'Downloads wait for Wi-Fi (Wi-Fi-only mode is on)',
  'downloadedFilesTitle': 'Downloaded files',
  'downloadFile': 'Download',
  'openExternally': 'Open in external app',
  'externalOpenWarning':
      'The external app receives a copy of the file. Temporary links are never shared.',
  'speedOf': 'Speed',

  'playerCodecError': 'Codec or format is not supported by this device',
  'playerUrlExpired': 'Temporary link expired — refreshing the address…',
  'playerPlay': 'Play',
  'playerPause': 'Pause',
  'playerFullscreen': 'Fullscreen',
  'playerSpeed': 'Speed',
  'playerPip': 'Picture-in-picture',
  'playerMute': 'Mute',
  'playerUnmute': 'Unmute',
  'playerMore': 'More options',
  // Wave 3 (audit 6.7): DoubleTap ±10 s zones and the resume hint.
  'playerSeekBack10': 'Rewind 10 seconds',
  'playerSeekForward10': 'Forward 10 seconds',
  'playerResume': 'Resuming at {t}',
  'photoLoadFailed': 'Could not load the image',
  'videoUnsupported':
      'Video format is not supported. Try opening in an external app.',

  'settingsTitle': 'Settings',
  'sectionAppearance': 'Appearance',
  'themeLabel': 'Theme',
  'themeAuto': 'Auto',
  'themeSystem': 'System',
  'themeLight': 'Light',
  'themeDark': 'Dark',
  'languageLabel': 'Language',
  'languageSystem': 'Auto',
  'sectionNetwork': 'Network',
  'wifiOnly': 'Download over Wi-Fi only',
  'wifiOnlyDesc': 'Mobile data is not used: tasks wait for Wi-Fi.',
  'sectionStorage': 'Storage',
  'cacheLimit': 'Preview cache limit',
  'cacheLimitDesc': 'Old previews are removed automatically (LRU).',
  'clearCache': 'Clear cache',
  'cacheCleared': 'Cache cleared',
  'cacheSizeLabel': 'Current cache',
  'clearCacheDesc': 'Cache size is on the right. Tap to clear.',
  'filterAll': 'All',
  'filterActive': 'Active',
  'filterDone': 'Done',
  'filterFailed': 'Failed',
  'clearSearchTooltip': 'Clear search',
  'snackbarOpen': 'Open',
  'notifDownloadDoneTitle': 'Download finished',
  'diagTitle': 'Connection check',
  'diagChecking': 'Checking…',
  'diagHint':
      'The INTERNET permission is granted at install time — Android has no runtime prompt for network access. If a host below is unreachable, your network blocks it: VPN, private DNS or the operator.',
  'diagLastError': 'Last error',
  'diagAction': 'Check connection',
  'diagHostYandex': 'Yandex Disk',
  'diagHostMail': 'Mail.ru Cloud',
  'diagHostGitHub': 'GitHub (updates)',
  'diagDnsFail': 'DNS not responding',
  'diagHttpsFail': 'HTTPS',
  'diagPlainOk':
      'without connection factory: OK ({status}) — the cause was in the app, which has already switched to a direct client',
  'diagPlainFail':
      'without connection factory: same failure — the network blocks the host, not the app',
  'sectionDiagnostics': 'Diagnostics',
  'sectionLibraryDiagnostics': 'Library and diagnostics',
  'logTitle': 'Application log',
  'logDesc': 'Full log: HTTP requests, providers, downloads, errors',
  'logEntryCount': 'Entries: {n}',
  'logTruncated': 'Buffer full, oldest entries dropped (lost: {n})',
  'logFileUnavailable': 'Log file writing is unavailable',
  'logCopyAll': 'Copy all',
  'logExport': 'Export to file',
  'logClear': 'Clear log',
  'logCleared': 'Log cleared',
  'logCopied': 'Copied entries: {n}',
  'logExportSaved': 'Log saved to the selected file',
  'logExportFailed': 'Could not save the log',
  'logSearchHint': 'Search the log',
  'logFilterAll': 'All',
  'logLevelDebug': 'Debug entries (D)',
  'logLevelInfo': 'Information (I)',
  'logLevelWarn': 'Warnings (W)',
  'logLevelError': 'Errors (E)',
  'logEmpty': 'Log is empty',
  'logNewEntries': '{n} new',
  'logClearTitle': 'Clear the log?',
  'logClearBody':
      'The in-memory buffer and the on-disk file will be cleared. Entries cannot be recovered.',
  'logCopyEntry': 'Copy entry',
  'logPrivacyNote':
      'The log contains link addresses and request details — that is what makes it useful for diagnostics. It stays on the device and leaves it only through your explicit action: Copy or Export.',
  'sectionAbout': 'About',
  'versionLabel': 'Version',
  'checkUpdates': 'Check for updates',
  'autoUpdateTitle': 'Auto check for updates',
  'updatesDesc':
      'Checks the latest GitHub release. Installation only with your consent.',
  'privacyNote':
      'No account, analytics or telemetry. Public links are stored on the device only and are sent nowhere except the provider itself.',
  'licensesLabel': 'Licenses',

  'updateAvailableTitle': 'New version available',
  'updateAction': 'Update',
  'updateUpToDate': 'You are on the latest version',
  'updateChecking': 'Checking for updates…',
  'updateFailed': 'Could not check updates (no network or GitHub unavailable)',
  'updateDownloading': 'Downloading the update…',
  'updateInstallPermission': 'Install permission required',
  'updateInstallPermissionDesc':
      'Android requires explicitly allowing installation from Dazed. It is a system setting for the app, not an account login.',
  'updateGrantPermission': 'Allow',
  'updateIntegrityFailed':
      'Update integrity check failed — installation cancelled',
  'updateNotes': 'What’s new',
  'updateSize': 'Size',

  // R-15: offline mode
  'offlineBanner': 'No network — library and saved folders stay available',
  'backToLibrary': 'Back to library',
  'etaSec': '~{n} s',
  'etaMin': '~{n} min',
  'etaHour': '~{n} h',
  'shownOfTotal': 'Showing: {n} of {m}',
  'shownCount': 'Showing: {n}',
  'sortSheetTitle': 'Sort',
  'sortSheetAsc': 'Ascending',
  'sortSheetDesc': 'Descending',
  'clearCacheConfirmTitle': 'Clear preview cache?',
  'clearCacheConfirmBody':
      'Previews and thumbnails will be deleted and re-fetched on view. Downloaded files stay.',
  'dohListDesc':
      'Presets: Cloudflare (1.1.1.1), Google (8.8.8.8), or a custom address (https only).',
  'skeletonGridSemantic': 'Loading folder contents',
  'offlineSnapshot': 'Showing a saved snapshot of this folder — offline',
  'folderRefreshedOffline': 'Refresh postponed: no network',

  // R-16: pull-to-refresh
  'libraryRefreshed': 'Library refreshed',
  'folderRefreshed': 'Folder refreshed',

  // R-17: DNS-over-HTTPS
  'dohLabel': 'DNS-over-HTTPS',
  'dohDesc': 'Names resolve via a trusted resolver; falls back to system DNS',
  'dohOff': 'Off',
  'dohOffShort': 'Off',
  'dohCloudflare': 'Cloudflare',
  'dohGoogle': 'Google',
  'dohCustom': 'Custom',
  'dohCustomHint': 'https://example.com/dns-query',
  'dohCustomInvalid': 'Enter a valid https URL',
  'diagDohFallback': 'DoH unreachable — system DNS used',

  // R-24: library export/import
  'exportLibrary': 'Export library',
  'exportLibraryDesc': 'Save sources to a JSON file',
  'importLibrary': 'Import library',
  'importLibraryDesc': 'Add sources from an export file',
  'exportSaved': 'Export saved',
  'exportSaveFailed': 'Could not save the file',
  'importDone': 'Import: {n} added, {d} duplicates',
  'importFailed': 'Import failed: not a Dazed export file',

  // R-06: gesture semantics
  'semanticsDownload': 'Download',

  'unitBytes': 'B',
  'unitKb': 'KB',
  'unitMb': 'MB',
  'unitGb': 'GB',
  'unitTb': 'TB',
  'perSecond': '/s',
};

/// Заголовок и текст ошибки по её коду — единый маппинг для экранов.
/// Неизвестные коды показываются как общая ошибка, не как «сеть».
