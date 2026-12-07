// Генератор локализации (R-07, итерация «Качество кода»).
//
// Источник: lib/l10n/strings_data.dart (карты kStringsRu/kStringsEn).
// Результат: lib/l10n/strings_keys.g.dart — mixin с геттерами для каждого
// ключа. Запуск: dart run tool/gen_strings.dart
//
// Тест test/l10n/strings_codegen_test.dart проверяет:
//  - файл актуален (генерация воспроизводит его байт-в-байт);
//  - ключи RU и EN совпадают множественно;
//  - ключи — валидные идентификаторы Dart.
// В CI шаг «strings codegen is fresh» делает то же самое через git diff.
import 'dart:io';

final _entryPattern = RegExp(r"^  '(\w+)':");

/// Извлечь ключи карты из исходника данных.
List<String> extractKeys(String source, String mapName) {
  final start = source.indexOf('const Map<String, String> $mapName = {');
  if (start < 0) {
    throw StateError('карта $mapName не найдена в strings_data.dart');
  }
  final keys = <String>[];
  for (final line in source.substring(start).split('\n').skip(1)) {
    final m = _entryPattern.firstMatch(line);
    if (m == null) {
      if (line.startsWith('};')) break;
      continue;
    }
    keys.add(m.group(1)!);
  }
  return keys;
}

/// Проверка, что ключ — валидный идентификатор Dart (геттер).
bool isIdentifier(String key) =>
    RegExp(r'^[a-z_$][a-zA-Z0-9_$]*$').hasMatch(key);

/// Сгенерировать содержимое strings_keys.g.dart по ключам RU-карты.
String generateRegistry(List<String> keys) {
  final bad = keys.where((k) => !isIdentifier(k)).toList();
  if (bad.isNotEmpty) {
    throw StateError('ключи не являются валидными идентификаторами: $bad');
  }
  final buffer = StringBuffer()
    ..writeln('// ГЕНЕРИРУЕТСЯ ИЗ lib/l10n/strings_data.dart — не править.')
    ..writeln('// Запуск генератора: dart run tool/gen_strings.dart (R-07).')
    ..writeln('// Геттеры повторяют ключи карт локализации 1:1.')
    ..writeln()
    ..writeln('mixin StringsKeysMixin {')
    ..writeln('  /// Служебный доступ к карте текущего языка.')
    ..writeln('  String get(String key);')
    ..writeln();
  for (final key in keys) {
    buffer.writeln("  String get $key => get('$key');");
  }
  buffer.writeln('}');
  // Ровно один \n в конце файла — как оставляет dart format (проверено CI).
  return buffer.toString();
}

void main() {
  final data = File('lib/l10n/strings_data.dart').readAsStringSync();
  final keys = extractKeys(data, 'kStringsRu');
  File(
    'lib/l10n/strings_keys.g.dart',
  ).writeAsStringSync(generateRegistry(keys));
  stdout.writeln('strings_keys.g.dart: ${keys.length} геттеров');
}
