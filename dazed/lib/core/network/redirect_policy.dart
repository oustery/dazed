import '../errors/app_error.dart';

/// Решение политики редиректов (R-09, итерация «Качество кода»).
sealed class RedirectDecision {
  const RedirectDecision();
}

/// Переход разрешён: на [target] — резолвнутый и проверенный адрес.
class RedirectFollow extends RedirectDecision {
  const RedirectFollow(this.target);
  final Uri target;
}

/// Переход запрещён: [error] уходит наружу вместо сетевого запроса.
class RedirectStop extends RedirectDecision {
  const RedirectStop(this.error);
  final NetworkError error;
}

/// Чистая политика переходов по редиректам (R-09): выделена из
/// AppHttpClient, чтобы правила переходов имели собственные табличные
/// тесты без сети. Транспорт и HTTP-клиент сюда не входят.
///
/// Правила (без изменений с v0.1.0):
///  - переход только на https (схема проверяется независимо от валидатора);
///  - целевой хост обязан проходить [hostAllowed] (белый список данных);
///  - [location] обязателен; относительные Location резолвятся от текущего
///    URL и нормализуются;
///  - лимит [maxRedirects]: последний разрешённый хоп с 3xx — ошибка
///    «too-many-redirects» (число фактических запросов: maxRedirects + 1).
class RedirectPolicy {
  const RedirectPolicy({required this.maxRedirects, required this.hostAllowed});

  final int maxRedirects;
  final bool Function(Uri uri) hostAllowed;

  /// Решение по ответу со статусом [status] (3xx) и заголовком Location.
  /// [hop] — номер уже выполненного запроса (0-базированный).
  RedirectDecision next(Uri from, int status, String? location, int hop) {
    if (hop >= maxRedirects) {
      return const RedirectStop(NetworkError('too-many-redirects'));
    }
    if (location == null || location.isEmpty) {
      return RedirectStop(NetworkError('redirect-without-location:$status'));
    }
    final Uri next;
    try {
      next = from.resolveUri(Uri.parse(location)).normalizePath();
    } on FormatException {
      return const RedirectStop(NetworkError('bad-redirect-location'));
    }
    // HTTPS обязателен на каждом хопе независимо от валидатора хостов.
    if (next.scheme.toLowerCase() != 'https' || !hostAllowed(next)) {
      return const RedirectStop(NetworkError('redirect-to-disallowed-host'));
    }
    return RedirectFollow(next);
  }
}
