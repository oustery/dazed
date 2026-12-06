import 'dart:convert';
import 'dart:io';

import '../domain/link_source.dart';

/// Локальное JSON-хранилище библиотеки (v1).
///
/// Решение по хранению: вместо Drift/SQLite из предварительного плана
/// выбран файл JSON — нулевые нативные зависимости, тривиальная миграция.
/// Файл маленький (десятки/сотни ссылок), запись атомарная (tmp + rename).
/// Переезд на Drift, если потребуется индекс и запросы, не затронет
/// интерфейсы контроллера.
class LibraryStore {
  LibraryStore({required Directory directory})
    : _file = File('${directory.path}${Platform.pathSeparator}library.json');

  final File _file;

  Future<List<LinkSource>> load() async {
    if (!await _file.exists()) return const [];
    try {
      final text = await _file.readAsString();
      final decoded = jsonDecode(text);
      if (decoded is! List) return const [];
      // growable: true — контроллер сортирует список на месте; прежний
      // growable: false ронял build() с «Unsupported operation: Cannot
      // modify an unmodifiable list» (скриншот v0.1.4), а баннер при этом
      // выглядел как сетевая ошибка.
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(LinkSource.fromJson)
          .toList();
    } on FormatException {
      // Повреждённый файл не должен валить приложение: начинаем с пустой
      // библиотеки (пользовательские ссылки остаются в резервной копии ниже).
      try {
        await _file.copy('${_file.path}.corrupt.bak');
      } on IOException {
        // ignore
      }
      return const [];
    }
  }

  Future<void> save(List<LinkSource> sources) async {
    final json = jsonEncode(sources.map((s) => s.toJson()).toList());
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(json, flush: true);
    try {
      await tmp.rename(_file.path);
    } on FileSystemException {
      // Некоторые файловые системы не поддерживают rename поверх существующего
      await _file.writeAsString(json, flush: true);
      await tmp.delete();
    }
  }
}
