/// Извлечение публичных ссылок из текста (фидбек 2026-12-10, п.4 —
/// «анализ файла с ссылками, Regex + многопоточная проверка»).
///
/// Экстрактор чистый и провайдеро-независимый: собирает кандидатов-URL,
/// чистит окружение (скобки, кавычки, пунктуация), убирает дубликаты.
/// Классификацию «публичная ссылка провайдера или нет» выполняет
/// LibraryController.add через UrlGuard.detect — единая точка валидации
/// с ручным добавлением. Файл разбирается локально (приватность: наружу
/// уходят только сами ссылки — стандартная проверка, как при ручном вводе).
library;

/// Максимальное число кандидатов из одного файла (защита от файлов-гигантов;
/// превышение честно показывается в интерфейсе).
const int maxExtractedLinks = 5000;

/// Кандидат-ссылка после очистки окружения.
class ExtractedLink {
  const ExtractedLink(this.url, {required this.line});

  final String url;

  /// Номер строки (1-based) — для отчёта в интерфейсе.
  final int line;
}

/// Извлечь кандидатов-URL из текста: по одному на строку не требуется —
/// ссылки в файлах часто идут в списках, таблицах и markdown.
List<ExtractedLink> extractLinks(String text) {
  final result = <ExtractedLink>[];
  final seen = <String>{};
  // http/https URL до первого разделителя-пробела или закрывающей скобки.
  // Кавычки не входят в класс символов (r"..." — апостроф внутри),
  // хвостовая кавычка снимается в _clean.
  final urlRe = RegExp(r"https?://[^\s<>'{}|\\^]+", caseSensitive: false);
  final lines = text.split('\n');
  for (var i = 0; i < lines.length && result.length < maxExtractedLinks; i++) {
    for (final m in urlRe.allMatches(lines[i])) {
      if (result.length >= maxExtractedLinks) break;
      final cleaned = _clean(m.group(0)!);
      if (cleaned.isEmpty) continue;
      // Дедупликация по точному адресу: один URL в файле — одна запись.
      if (seen.add(cleaned.toLowerCase())) {
        result.add(ExtractedLink(cleaned, line: i + 1));
      }
    }
  }
  return result;
}

/// Снять хвостовую пунктуацию и непарные закрывающие скобки
/// («(https://disk.yandex.ru/d/abc),» → «https://disk.yandex.ru/d/abc»).
String _clean(String raw) {
  var url = raw;
  while (url.isNotEmpty) {
    final last = url[url.length - 1];
    const punctuation = '.,;:!?»"\'`';
    if (punctuation.contains(last)) {
      url = url.substring(0, url.length - 1);
      continue;
    }
    if (last == ')') {
      // Закрывающая скобка отбрасывается, только если открывающей нет —
      // иначе это часть адреса (Википедия-стайл).
      final opens = ')'.allMatches(url).length;
      final closes = '('.allMatches(url).length;
      if (closes < opens) {
        url = url.substring(0, url.length - 1);
        continue;
      }
    }
    if (last == ']') {
      final opens = ']'.allMatches(url).length;
      final closes = '['.allMatches(url).length;
      if (closes < opens) {
        url = url.substring(0, url.length - 1);
        continue;
      }
    }
    break;
  }
  return url;
}
