/// Санитизация имён файлов, приходящих из облака (раздел 8 плана):
/// предотвращение path traversal, конфликтов и перезаписи.
class FileNameSanitizer {
  const FileNameSanitizer({this.maxLength = 120});

  final int maxLength;

  static const Set<String> _reservedWindows = {
    'CON',
    'PRN',
    'AUX',
    'NUL',
    'COM1',
    'COM2',
    'COM3',
    'COM4',
    'COM5',
    'COM6',
    'COM7',
    'COM8',
    'COM9',
    'LPT1',
    'LPT2',
    'LPT3',
    'LPT4',
    'LPT5',
    'LPT6',
    'LPT7',
    'LPT8',
    'LPT9',
  };

  String sanitize(String rawName, {String fallback = 'file'}) {
    var name = rawName.trim();
    if (name.isEmpty) return fallback;

    // Управляющие символы
    name = name.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
    // Разделители путей и запрещённые символы Windows
    name = name.replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');
    // Схемы вида 'C:' и одиночные ':' после чистки остаются '_' — см. выше
    name = name.replaceAll(RegExp(r'\s+'), ' ');

    // Ведущие точки/пробелы — защита от '..' и скрытых файлов
    while (name.startsWith('.') || name.startsWith(' ')) {
      name = name.substring(1);
    }
    name = name.trim();

    if (name.isEmpty) return fallback;

    final stem = _stemOf(name).toUpperCase();
    if (_reservedWindows.contains(stem)) name = '_$name';

    if (name.length > maxLength) {
      final dot = name.lastIndexOf('.');
      if (dot > 0 && name.length - dot <= 12) {
        name =
            name.substring(0, maxLength - (name.length - dot)) +
            name.substring(dot);
      } else {
        name = name.substring(0, maxLength);
      }
    }
    return name;
  }

  String _stemOf(String name) {
    final dot = name.indexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  /// Уникальное имя в каталоге: 'name.ext' -> 'name (1).ext' при конфликте.
  String uniqueName(String baseName, bool Function(String) exists) {
    if (!exists(baseName)) return baseName;
    final dot = baseName.lastIndexOf('.');
    final stem = dot > 0 ? baseName.substring(0, dot) : baseName;
    final ext = dot > 0 ? baseName.substring(dot) : '';
    var i = 1;
    while (true) {
      final candidate = '$stem ($i)$ext';
      if (!exists(candidate)) return candidate;
      i++;
      if (i > 9999) {
        return '$stem (${DateTime.now().millisecondsSinceEpoch})$ext';
      }
    }
  }
}
