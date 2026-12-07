import '../../core/text/search_normalizer.dart';
import 'cloud_provider.dart';

/// Сборка страницы папки (R-08, итерация «Качество кода»).
///
/// Зачем: арифметика пагинации (nextOffset, hasMore, total) дублировалась
/// между движками Яндекса и Mail.ru с вариациями при идентичном алгоритме:
/// у Яндекса total известен и hasMore считается сравнением, у Mail.ru total
/// не гарантирован и hasMore считается полнотой страницы. Теперь оба движка
/// собирают FolderPage через единый [FolderPaginator.build], а разница
/// выражается параметром [total] (null — «сервер не даёт total»).
class FolderPaginator {
  const FolderPaginator._();

  /// Страница из сырых элементов провайдера.
  ///
  /// [total] — число элементов во всей папке, если провайдер его отдаёт.
  /// Правило hasMore: при известном total — сравнение nextOffset < total;
  /// без total — полнота страницы (items.length == limit): неполная страница
  /// означает конец папки.
  static FolderPage build({
    required List<CloudItem> items,
    required int offset,
    required int limit,
    Object? total,
  }) {
    final nextOffset = offset + items.length;
    if (total is int) {
      return FolderPage(
        items: items,
        hasMore: nextOffset < total,
        nextOffset: nextOffset,
        total: total,
      );
    }
    return FolderPage(
      items: items,
      hasMore: items.length == limit,
      nextOffset: nextOffset,
    );
  }
}

/// Слияние загруженных страниц (R-08): выделено из контроллера папки в
/// контрактный слой — общий алгоритм для всех провайдеров с параметром
/// сравнения страниц [comparator].
class FolderMerger {
  const FolderMerger._();

  /// Склейка уже показанных элементов ([existing]) со свежей страницей
  /// ([fresh]). При [serverSorted] порядок задаёт сервер — страницы
  /// склеиваются как есть; иначе весь список сравнивается [comparator].
  ///
  /// Дубли по identity выбрасываются: провайдеры могут вернуть один элемент
  /// на стыке страниц, а кеш (R-10 первой итерации) и св-р обновление
  /// могут подсунуть уже показанную страницу.
  static List<CloudItem> merge({
    required List<CloudItem> existing,
    required List<CloudItem> fresh,
    required FolderSort sort,
    required bool serverSorted,
  }) {
    final seen = <String>{...existing.map((i) => i.identity)};
    final combined = [...existing];
    for (final item in fresh) {
      if (seen.add(item.identity)) combined.add(item);
    }
    if (serverSorted) return combined;
    combined.sort(comparator(sort));
    return combined;
  }

  /// Сравнение для клиентской сортировки (без изменений с v0.1.0):
  /// по имени — регистронезависимо и с папками впереди; по дате и размеру —
  /// отсутствующее значение считается минимальным.
  static int Function(CloudItem, CloudItem) comparator(FolderSort sort) {
    final dir = sort.direction == FolderSortDirection.ascending ? 1 : -1;
    return (a, b) {
      int r;
      switch (sort.field) {
        case FolderSortField.name:
          // R-21: сравнение инвариантно к регистру, «ё/е» и диакритике.
          r = normalizeForSearch(a.name).compareTo(normalizeForSearch(b.name));
          // Папки всегда впереди при сортировке по имени.
          if (a.isFolder != b.isFolder) {
            return a.isFolder ? -1 : 1;
          }
        case FolderSortField.date:
          final am = a.modified?.millisecondsSinceEpoch ?? 0;
          final bm = b.modified?.millisecondsSinceEpoch ?? 0;
          r = am.compareTo(bm);
        case FolderSortField.size:
          r = (a.size ?? 0).compareTo(b.size ?? 0);
      }
      return dir * r;
    };
  }
}
