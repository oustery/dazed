/// Унифицированные ошибки приложения (раздел 5 плана).
///
/// Ни одна ошибка не содержит полный URL публичной ссылки — только
/// провайдер и обезличенная деталь (URL является секретом доступа).
sealed class AppError implements Exception {
  const AppError([this.detail]);

  /// Обезличенная деталь для диагностики (без ссылок и токенов).
  final String? detail;

  String get code;

  @override
  String toString() =>
      '$runtimeType($code${detail == null ? '' : ', $detail'})';
}

/// Ссылка не распознана или не принадлежит поддерживаемым провайдерам.
class InvalidLinkError extends AppError {
  const InvalidLinkError([super.detail]);
  @override
  String get code => 'invalidLink';
}

/// Ресурс не существует, ссылка отозвана или истекла.
class NotFoundError extends AppError {
  const NotFoundError([super.detail]);
  @override
  String get code => 'notFound';
}

/// Доступ запрещён провайдером (не путать с паролем: 403 не всегда означает пароль).
class AccessDeniedError extends AppError {
  const AccessDeniedError([super.detail]);
  @override
  String get code => 'accessDenied';
}

/// Провайдер требует пароль к публичной ссылке; штатного поддерживаемого
/// пути без входа в аккаунт нет — предлагается открыть ссылку у провайдера.
class PasswordRequiredError extends AppError {
  const PasswordRequiredError([super.detail]);
  @override
  String get code => 'passwordRequired';
}

/// Слишком много запросов (HTTP 429 или явный лимит).
class RateLimitedError extends AppError {
  const RateLimitedError([super.detail, this.retryAfter]);
  final Duration? retryAfter;
  @override
  String get code => 'rateLimited';
}

/// Сеть недоступна, таймаут или недоступность сервиса.
class NetworkError extends AppError {
  const NetworkError([super.detail]);
  @override
  String get code => 'network';
}

/// Формат/кодек/возможность не поддерживаются (подтверждённая информация).
class UnsupportedError extends AppError {
  const UnsupportedError([super.detail]);
  @override
  String get code => 'unsupported';
}

/// Поведение провайдера изменилось: ответы больше не соответствуют контракту.
class ProviderChangedError extends AppError {
  const ProviderChangedError([super.detail]);
  @override
  String get code => 'providerChanged';
}

/// Недостаточно места, отказ хранилища, ошибка записи.
class StorageError extends AppError {
  const StorageError([super.detail]);
  @override
  String get code => 'storage';
}

/// Операция отменена пользователем.
class CancelledError extends AppError {
  const CancelledError([super.detail]);
  @override
  String get code => 'cancelled';
}

/// Проверка целостности обновления (подпись/SHA-256/размер) не пройдена.
class IntegrityError extends AppError {
  const IntegrityError([super.detail]);
  @override
  String get code => 'integrity';
}

/// Маппинг HTTP-статуса в унифицированную ошибку.
///
/// Важно: 403 НЕ интерпретируется как пароль автоматически — пароль
/// определяется только по явному признаку провайдера.
AppError errorFromHttpStatus(
  int status, {
  String? providerDetail,
  Duration? retryAfter,
}) {
  switch (status) {
    case 400:
      return InvalidLinkError(providerDetail);
    case 403:
      return AccessDeniedError(providerDetail);
    case 404:
    case 410:
      return NotFoundError(providerDetail);
    case 429:
      return RateLimitedError(providerDetail, retryAfter);
    case 413:
      return UnsupportedError('quota:$providerDetail');
    case 401:
      return AccessDeniedError(providerDetail);
    default:
      if (status >= 500) return NetworkError('http-$status');
      return NetworkError(
        'http-$status${providerDetail == null ? '' : ':$providerDetail'}',
      );
  }
}

/// Безопасное извлечение сообщения для UI.
String errorLocalizedMessage(AppError error) => error.code;
