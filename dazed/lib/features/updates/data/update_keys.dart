/// Ключи и константы обновлений — чистый Dart (без Flutter-зависимостей),
/// чтобы инструменты CLI и приложение использовали одно значение.
library;

/// Публичный ключ подписи update manifest (Ed25519, raw 32 байта, base64).
/// Приватный ключ хранится ТОЛЬКО в защищённых секретах CI (раздел 9 плана).
/// Ротация: ключ заменяется в новом релизе приложения до смены в CI.
const String kManifestPublicKeyBase64 =
    '40kHv9r7dxtsDQD0WDkhyGzBV6HO2W5eyZYhYwjt1VM=';

/// Пакет приложения для проверки манифеста.
const String kExpectedPackageId = 'io.github.oustery.dazed';

/// GitHub-репозиторий релизов.
const String kRepositoryApi =
    'https://api.github.com/repos/oustery/dazed/releases/latest';
