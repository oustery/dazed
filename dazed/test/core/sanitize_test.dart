import 'package:flutter_test/flutter_test.dart';
import 'package:dazed/core/security/sanitize.dart';

void main() {
  const sanitizer = FileNameSanitizer();

  group('sanitize', () {
    test('path traversal нейтрализуется', () {
      expect(sanitizer.sanitize('../../etc/passwd'), isNot(contains('/')));
      expect(
        sanitizer.sanitize('..\\..\\windows\\system32'),
        isNot(contains('\\')),
      );
      expect(sanitizer.sanitize('....//etc/passwd').startsWith('.'), isFalse);
    });

    test('пустые и мусорные имена -> fallback', () {
      expect(sanitizer.sanitize(''), 'file');
      expect(sanitizer.sanitize('   '), 'file');
      expect(sanitizer.sanitize('.....'), 'file');
      expect(sanitizer.sanitize('\x00\x01\x02'), 'file');
    });

    test('запрещённые символы заменяются', () {
      final out = sanitizer.sanitize('a*b?c<d>e|f:g"');
      expect(out, 'a_b_c_d_e_f_g_');
    });

    test('резервные имена Windows получают префикс', () {
      expect(sanitizer.sanitize('CON.txt'), '_CON.txt');
      expect(sanitizer.sanitize('com1'), '_com1');
    });

    test('длинные имена обрезаются с сохранением расширения', () {
      final long = '${'a' * 200}.tar.gz';
      final narrow = FileNameSanitizer(maxLength: 120);
      final out = narrow.sanitize(long);
      expect(out.length, 120);
      // Сохраняется последнее расширение (.gz), а не весь суффикс
      expect(out.endsWith('.gz'), isTrue);
    });
  });

  group('uniqueName', () {
    test('без конфликта возвращается исходное имя', () {
      expect(sanitizer.uniqueName('a.txt', (_) => false), 'a.txt');
    });

    test('конфликт даёт счётчик', () {
      final taken = <String>{'a.txt', 'a (1).txt', 'a (2).txt'};
      expect(sanitizer.uniqueName('a.txt', taken.contains), 'a (3).txt');
    });

    test('имя без расширения', () {
      final taken = <String>{'video', 'video (1)'};
      expect(sanitizer.uniqueName('video', taken.contains), 'video (2)');
    });
  });
}
