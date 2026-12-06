/// Сравнение версий semver (раздел 11 плана: unit-тесты обязательны).
class VersionCompare {
  /// Возвращает: -1 если a < b, 0 если равны, 1 если a > b.
  static int compare(String a, String b) {
    final pa = _parts(a);
    final pb = _parts(b);
    for (var i = 0; i < 3; i++) {
      if (pa[i] != pb[i]) return pa[i] < pb[i] ? -1 : 1;
    }
    return 0;
  }

  static bool isNewer(String candidate, String current) =>
      compare(candidate, current) > 0;

  static List<int> _parts(String version) {
    final core = version.split('-').first.split('+').first;
    final parts = core.split('.');
    final result = List<int>.filled(3, 0);
    for (var i = 0; i < 3 && i < parts.length; i++) {
      result[i] = int.tryParse(parts[i]) ?? 0;
    }
    return result;
  }
}
