/// Локализация RU/EN без кодогенерации (решение зафиксировано в README).
/// Язык по умолчанию — русский; выбирается в настройках или берётся системный.
library;

enum AppLanguage { system, russian, english }

class Strings {
  const Strings._(this._values, {required this.isEn});

  final Map<String, String> _values;

  /// Нужен для локализованного форматирования дат и множественных чисел
  /// (fmtDateTime, filesCount) без зависимости от intl.
  final bool isEn;

  static const Strings ru = Strings._(_ru, isEn: false);
  static const Strings en = Strings._(_en, isEn: true);

  static Strings resolve(AppLanguage language, {String? systemLocaleCode}) {
    switch (language) {
      case AppLanguage.russian:
        return ru;
      case AppLanguage.english:
        return en;
      case AppLanguage.system:
        final code = (systemLocaleCode ?? '').toLowerCase();
        return code.startsWith('ru') ? ru : en;
    }
  }

  String get(String key) => _values[key] ?? key;

  // Общие
  String get appName => get('appName');
  String get cancel => get('cancel');
  String get delete => get('delete');
  String get save => get('save');
  String get retry => get('retry');
  String get close => get('close');
  String get open => get('open');
  String get later => get('later');
  String get ok => get('ok');
  String get loading => get('loading');
  String get notNow => get('notNow');

  // Библиотека
  String get libraryTitle => get('libraryTitle');
  String get libraryEmptyTitle => get('libraryEmptyTitle');
  String get libraryEmptyBody => get('libraryEmptyBody');
  String get libraryEmptyCta => get('libraryEmptyCta');
  String get addLinkTooltip => get('addLinkTooltip');
  String get searchSourcesHint => get('searchSourcesHint');
  String get favoritesSection => get('favoritesSection');
  String get downloadsTitle => get('downloadsTitle');
  String get settingsTooltip => get('settingsTooltip');
  String get deleteSourceTitle => get('deleteSourceTitle');
  String get deleteSourceBody => get('deleteSourceBody');
  String get lastOpened => get('lastOpened');
  String get neverOpened => get('neverOpened');
  String get openProviderPage => get('openProviderPage');
  String get providerYandex => get('providerYandex');
  String get providerMail => get('providerMail');
  String get tagExperimental => get('tagExperimental');

  // Добавление ссылки
  String get addTitle => get('addTitle');
  String get addUrlHint => get('addUrlHint');
  String get addNameHint => get('addNameHint');
  String get addNoteHint => get('addNoteHint');
  String get addButton => get('addButton');
  String get addChecking => get('addChecking');
  String get addInvalid => get('addInvalid');
  String get addAlreadyExists => get('addAlreadyExists');
  String get addExistsTitle => get('addExistsTitle');
  String get addExistsBody => get('addExistsBody');
  String get addAnyway => get('addAnyway');
  String get addSuccess => get('addSuccess');
  String get pasteTooltip => get('pasteTooltip');
  String get folderName => get('folderName');
  String get fileKind => get('fileKind');

  // Ошибки (титулы и описания)
  String get errorTitle => get('errorTitle');
  String get errInvalidLinkTitle => get('errInvalidLinkTitle');
  String get errInvalidLinkBody => get('errInvalidLinkBody');
  String get errNotFoundTitle => get('errNotFoundTitle');
  String get errNotFoundBody => get('errNotFoundBody');
  String get errAccessDeniedTitle => get('errAccessDeniedTitle');
  String get errAccessDeniedBody => get('errAccessDeniedBody');
  String get errPasswordTitle => get('errPasswordTitle');
  String get errPasswordBody => get('errPasswordBody');
  String get errRateLimitedTitle => get('errRateLimitedTitle');
  String get errRateLimitedBody => get('errRateLimitedBody');
  String get errNetworkTitle => get('errNetworkTitle');
  String get errNetworkBody => get('errNetworkBody');
  String get errUnsupportedTitle => get('errUnsupportedTitle');
  String get errUnsupportedBody => get('errUnsupportedBody');
  String get errProviderChangedTitle => get('errProviderChangedTitle');
  String get errProviderChangedBody => get('errProviderChangedBody');
  String get errStorageTitle => get('errStorageTitle');
  String get errStorageBody => get('errStorageBody');
  String get errNoNetworkTitle => get('errNoNetworkTitle');
  String get errNoNetworkBody => get('errNoNetworkBody');

  // Папка
  String get filterAll => get('filterAll');
  String get filterFolders => get('filterFolders');
  String get filterImages => get('filterImages');
  String get filterVideos => get('filterVideos');
  String get filterAudio => get('filterAudio');
  String get filterOther => get('filterOther');
  String get folderLoadedScope => get('folderLoadedScope');
  String get folderSearchHint => get('folderSearchHint');
  String get folderSearchScope => get('folderSearchScope');
  String get folderEmpty => get('folderEmpty');
  String get folderEmptyFiltered => get('folderEmptyFiltered');
  String get sortMenu => get('sortMenu');
  String get sortName => get('sortName');
  String get sortDate => get('sortDate');
  String get sortSize => get('sortSize');
  String get sortAscending => get('sortAscending');
  String get listTooltip => get('listTooltip');
  String get gridTooltip => get('gridTooltip');
  String get loadMore => get('loadMore');
  String get itemsLoadedCount => get('itemsLoadedCount');
  String get partialNotice => get('partialNotice');

  // Загрузки
  String get downloadsEmptyTitle => get('downloadsEmptyTitle');
  String get downloadsEmptyBody => get('downloadsEmptyBody');
  String get statusQueued => get('statusQueued');
  String get statusRunning => get('statusRunning');
  String get statusPaused => get('statusPaused');
  String get statusCompleted => get('statusCompleted');
  String get statusFailed => get('statusFailed');
  String get statusCancelled => get('statusCancelled');
  String get statusWaitingWifi => get('statusWaitingWifi');
  String get pauseTooltip => get('pauseTooltip');
  String get resumeTooltip => get('resumeTooltip');
  String get cancelTooltip => get('cancelTooltip');
  String get retryTaskTooltip => get('retryTaskTooltip');
  String get exportTooltip => get('exportTooltip');
  String get shareTooltip => get('shareTooltip');
  String get removeTooltip => get('removeTooltip');
  String get exportSuccess => get('exportSuccess');
  String get exportFailed => get('exportFailed');
  String get wifiOnlyBanner => get('wifiOnlyBanner');
  String get downloadedFilesTitle => get('downloadedFilesTitle');
  String get downloadFile => get('downloadFile');
  String get openExternally => get('openExternally');
  String get externalOpenWarning => get('externalOpenWarning');
  String get speedOf => get('speedOf');

  // Плеер и фото
  String get playerCodecError => get('playerCodecError');
  String get playerUrlExpired => get('playerUrlExpired');
  String get playerPlay => get('playerPlay');
  String get playerPause => get('playerPause');
  String get playerFullscreen => get('playerFullscreen');
  String get playerSpeed => get('playerSpeed');
  String get photoLoadFailed => get('photoLoadFailed');
  String get videoUnsupported => get('videoUnsupported');

  // Настройки
  String get settingsTitle => get('settingsTitle');
  String get sectionAppearance => get('sectionAppearance');
  String get themeLabel => get('themeLabel');
  String get themeSystem => get('themeSystem');
  String get themeLight => get('themeLight');
  String get themeDark => get('themeDark');
  String get languageLabel => get('languageLabel');
  String get languageSystem => get('languageSystem');
  String get sectionNetwork => get('sectionNetwork');
  String get wifiOnly => get('wifiOnly');
  String get wifiOnlyDesc => get('wifiOnlyDesc');
  String get sectionStorage => get('sectionStorage');
  String get cacheLimit => get('cacheLimit');
  String get cacheLimitDesc => get('cacheLimitDesc');
  String get clearCache => get('clearCache');
  String get cacheCleared => get('cacheCleared');
  String get cacheSizeLabel => get('cacheSizeLabel');
  String get clearCacheDesc => get('clearCacheDesc');
  String get autoUpdateTitle => get('autoUpdateTitle');
  String get errGenericBody => get('errGenericBody');
  String get filterAll => get('filterAll');
  String get filterActive => get('filterActive');
  String get filterDone => get('filterDone');
  String get filterFailed => get('filterFailed');
  String get clearSearchTooltip => get('clearSearchTooltip');
  String get snackbarOpen => get('snackbarOpen');
  String get notifDownloadDoneTitle => get('notifDownloadDoneTitle');
  String get diagTitle => get('diagTitle');
  String get diagChecking => get('diagChecking');
  String get diagHint => get('diagHint');
  String get diagLastError => get('diagLastError');
  String get diagAction => get('diagAction');
  String get diagHostYandex => get('diagHostYandex');
  String get diagHostMail => get('diagHostMail');
  String get diagHostGitHub => get('diagHostGitHub');
  String get diagDnsFail => get('diagDnsFail');
  String get diagHttpsFail => get('diagHttpsFail');
  String get sectionAbout => get('sectionAbout');
  String get versionLabel => get('versionLabel');
  String get checkUpdates => get('checkUpdates');
  String get updatesDesc => get('updatesDesc');
  String get privacyNote => get('privacyNote');
  String get licensesLabel => get('licensesLabel');

  // Обновления
  String get updateAvailableTitle => get('updateAvailableTitle');
  String get updateAction => get('updateAction');
  String get updateUpToDate => get('updateUpToDate');
  String get updateChecking => get('updateChecking');
  String get updateFailed => get('updateFailed');
  String get updateDownloading => get('updateDownloading');
  String get updateInstallPermission => get('updateInstallPermission');
  String get updateInstallPermissionDesc => get('updateInstallPermissionDesc');
  String get updateGrantPermission => get('updateGrantPermission');
  String get updateIntegrityFailed => get('updateIntegrityFailed');
  String get updateNotes => get('updateNotes');
  String get updateSize => get('updateSize');

  // Единицы
  String get unitBytes => get('unitBytes');
  String get unitKb => get('unitKb');
  String get unitMb => get('unitMb');
  String get unitGb => get('unitGb');
  String get unitTb => get('unitTb');
  String get perSecondSuffix => get('perSecond');
  static const List<String> _monthsRu = [
    'янв',
    'фев',
    'мар',
    'апр',
    'мая',
    'июн',
    'июл',
    'авг',
    'сен',
    'окт',
    'ноя',
    'дек',
  ];
  static const List<String> _monthsEn = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// «6 дек 2025, 13:47» — человекочитаемая дата вместо сырого substring.
  String fmtDateTime(DateTime d) {
    final month = isEn ? _monthsEn[d.month - 1] : _monthsRu[d.month - 1];
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return isEn
        ? '$month ${d.day}, ${d.year}, $hh:$mm'
        : '${d.day} $month ${d.year}, $hh:$mm';
  }

  /// «1 файл / 2 файла / 5 файлов» — русские правила множественного числа.
  String filesCount(int n) {
    if (isEn) return '$n ${n == 1 ? 'file' : 'files'}';
    final mod10 = n % 10;
    final mod100 = n % 100;
    final word = (mod10 == 1 && mod100 != 11)
        ? 'файл'
        : (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14))
        ? 'файла'
        : 'файлов';
    return '$n $word';
  }
}

const Map<String, String> _ru = {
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
      'Вставьте публичную ссылку Яндекс Диска или Облака Mail.ru, отправьте её через системное меню «Поделиться» или откройте ссылку прямо в браузере с установленным Dazed. Аккаунт не требуется.',
  'libraryEmptyCta': 'Добавить ссылку',
  'addLinkTooltip': 'Добавить ссылку',
  'searchSourcesHint': 'Поиск по сохранённым источникам',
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
  'errProviderChangedTitle': 'Не удалось обработать ответ сервиса',
  'errProviderChangedBody':
      'Сервис вернул неожиданный ответ. Возможны изменения API или ограничения доступа. Попробуйте позже или откройте ссылку у провайдера.',
  'errGenericBody': 'Что-то пошло не так. Повторите попытку позже.',
  'errStorageTitle': 'Проблема с хранилищем',
  'errStorageBody':
      'Недостаточно места или хранилище недоступно. Проверьте свободное место в настройках.',
  'errNoNetworkTitle': 'Нет сети',
  'errNoNetworkBody':
      'Для работы с облачными ссылками нужно интернет-соединение.',

  'filterAll': 'Все',
  'filterFolders': 'Папки',
  'filterImages': 'Фото',
  'filterVideos': 'Видео',
  'filterAudio': 'Аудио',
  'filterOther': 'Другие',
  'folderLoadedScope':
      'Поиск и фильтры — по загруженным файлам. Сортировка Mail.ru — тоже.',
  'folderSearchHint': 'Поиск по загруженным файлам',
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
  'photoLoadFailed': 'Не удалось загрузить изображение',
  'videoUnsupported':
      'Формат видео не поддерживается. Попробуйте открыть во внешнем приложении.',

  'settingsTitle': 'Настройки',
  'sectionAppearance': 'Внешний вид',
  'themeLabel': 'Тема',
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
      'Разрешение INTERNET выдаётся приложению при установке — запрашивать его в рантайме Android не позволяет. Ответ HTTPS подтверждает доступность хоста, но не работу API или ссылки. При сбое проверьте VPN, DNS и сеть.',
  'diagLastError': 'Последняя ошибка',
  'diagAction': 'Проверить соединение',
  'diagHostYandex': 'Яндекс Диск',
  'diagHostMail': 'Облако Mail.ru',
  'diagHostGitHub': 'GitHub (обновления)',
  'diagDnsFail': 'DNS не отвечает',
  'diagHttpsFail': 'HTTPS',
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

  'unitBytes': 'Б',
  'unitKb': 'КБ',
  'unitMb': 'МБ',
  'unitGb': 'ГБ',
  'unitTb': 'ТБ',
  'perSecond': '/с',
};

const Map<String, String> _en = {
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
      'Paste a Yandex Disk or Mail.ru Cloud public link, share it to Dazed from any app, or open the link in a browser with Dazed installed. No account required.',
  'libraryEmptyCta': 'Add link',
  'addLinkTooltip': 'Add link',
  'searchSourcesHint': 'Search saved sources',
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
  'errProviderChangedTitle': 'Could not process the service response',
  'errProviderChangedBody':
      'The service returned an unexpected response. Its API may have changed or access may be restricted. Try again later or open the link with the provider.',
  'errGenericBody': 'Something went wrong. Please try again later.',
  'errStorageTitle': 'Storage problem',
  'errStorageBody':
      'Not enough space or storage unavailable. Check free space in settings.',
  'errNoNetworkTitle': 'No network',
  'errNoNetworkBody': 'An internet connection is required for cloud links.',

  'filterAll': 'All',
  'filterFolders': 'Folders',
  'filterImages': 'Photos',
  'filterVideos': 'Videos',
  'filterAudio': 'Audio',
  'filterOther': 'Other',
  'folderLoadedScope':
      'Search and filters cover loaded files. Mail.ru sorting does too.',
  'folderSearchHint': 'Search loaded files',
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
  'photoLoadFailed': 'Could not load the image',
  'videoUnsupported':
      'Video format is not supported. Try opening in an external app.',

  'settingsTitle': 'Settings',
  'sectionAppearance': 'Appearance',
  'themeLabel': 'Theme',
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
      'The INTERNET permission is granted at install time — Android has no runtime prompt for network access. An HTTPS response only confirms host reachability, not that the API or link works. If a check fails, verify your VPN, DNS and network.',
  'diagLastError': 'Last error',
  'diagAction': 'Check connection',
  'diagHostYandex': 'Yandex Disk',
  'diagHostMail': 'Mail.ru Cloud',
  'diagHostGitHub': 'GitHub (updates)',
  'diagDnsFail': 'DNS not responding',
  'diagHttpsFail': 'HTTPS',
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

  'unitBytes': 'B',
  'unitKb': 'KB',
  'unitMb': 'MB',
  'unitGb': 'GB',
  'unitTb': 'TB',
  'perSecond': '/s',
};

/// Заголовок и текст ошибки по её коду — единый маппинг для экранов.
/// Неизвестные коды показываются как общая ошибка, не как «сеть».
(String, String) errorMessageByCode(String code, Strings s) => switch (code) {
  'invalidLink' => (s.errInvalidLinkTitle, s.errInvalidLinkBody),
  'notFound' => (s.errNotFoundTitle, s.errNotFoundBody),
  'accessDenied' => (s.errAccessDeniedTitle, s.errAccessDeniedBody),
  'passwordRequired' => (s.errPasswordTitle, s.errPasswordBody),
  'rateLimited' => (s.errRateLimitedTitle, s.errRateLimitedBody),
  'network' => (s.errNetworkTitle, s.errNetworkBody),
  'unsupported' => (s.errUnsupportedTitle, s.errUnsupportedBody),
  'providerChanged' => (s.errProviderChangedTitle, s.errProviderChangedBody),
  'storage' => (s.errStorageTitle, s.errStorageBody),
  _ => (s.errorTitle, s.errGenericBody),
};
