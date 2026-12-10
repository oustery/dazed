import 'search_normalizer.dart';

/// Естественное сравнение имён файлов: «Серия 2» раньше «Серия 10».
///
/// Числовые фрагменты сравниваются как числа (сравнение длин после
/// отбрасывания ведущих нулей — без переполнения int.parse), текстовые —
/// нормализованно (регистр, «ё/е» и диакритика не влияют, R-21).
/// Функция используется клиентской сортировкой папки
/// (FolderSortField.natural, фидбек 2026-12-10 п.2).
int compareNaturalNames(String a, String b) {
  var i = 0;
  var j = 0;
  while (i < a.length && j < b.length) {
    final aDigit = _isDigit(a.codeUnitAt(i));
    final bDigit = _isDigit(b.codeUnitAt(j));
    if (aDigit && bDigit) {
      final endA = _digitEnd(a, i);
      final endB = _digitEnd(b, j);
      final rawA = a.substring(i, endA);
      final rawB = b.substring(j, endB);
      final valA = _stripLeadingZeros(rawA);
      final valB = _stripLeadingZeros(rawB);
      // Одинаковая длина значений — лексикографическое сравнение цифр.
      if (valA.length != valB.length) {
        return valA.length.compareTo(valB.length);
      }
      final byValue = valA.compareTo(valB);
      if (byValue != 0) return byValue;
      // Равные значения: «02» после «2» — более короткая запись раньше.
      if (rawA.length != rawB.length) {
        return rawA.length.compareTo(rawB.length);
      }
      i = endA;
      j = endB;
      continue;
    }
    if (aDigit != bDigit) {
      // Цифра против буквы: сравниваем по коду символа (цифры раньше
      // букв, как в ASCII) — смешанные имена остаются детерминированными.
      return a.codeUnitAt(i).compareTo(b.codeUnitAt(j));
    }
    final cmp = normalizeForSearch(a[i]).compareTo(normalizeForSearch(b[j]));
    if (cmp != 0) return cmp;
    i++;
    j++;
  }
  if (i < a.length) return 1;
  if (j < b.length) return -1;
  return 0;
}

bool _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;

int _digitEnd(String s, int start) {
  var end = start;
  while (end < s.length && _isDigit(s.codeUnitAt(end))) {
    end++;
  }
  return end;
}

String _stripLeadingZeros(String digits) {
  var start = 0;
  while (start < digits.length - 1 && digits.codeUnitAt(start) == 0x30) {
    start++;
  }
  return digits.substring(start);
}
