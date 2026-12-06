import 'package:flutter_test/flutter_test.dart';
import 'package:dazed/core/util/version.dart';

void main() {
  group('VersionCompare', () {
    test('меньше', () {
      expect(VersionCompare.compare('0.1.0', '0.2.0'), -1);
      expect(VersionCompare.compare('0.1.0', '1.0.0'), -1);
      expect(VersionCompare.compare('0.9.9', '0.10.0'), -1);
    });

    test('равны', () {
      expect(VersionCompare.compare('1.2.3', '1.2.3'), 0);
      expect(VersionCompare.compare('1.2', '1.2.0'), 0);
    });

    test('больше', () {
      expect(VersionCompare.compare('0.2.0', '0.1.9'), 1);
      expect(VersionCompare.compare('1.0.0', '0.99.99'), 1);
    });

    test('суффиксы игнорируются', () {
      expect(VersionCompare.compare('1.0.0-beta.1', '1.0.0'), 0);
      expect(VersionCompare.compare('1.0.0+42', '1.0.0'), 0);
    });

    test('isNewerThan', () {
      expect(VersionCompare.isNewer('0.2.0', '0.1.0'), isTrue);
      expect(VersionCompare.isNewer('0.1.0', '0.1.0'), isFalse);
      expect(VersionCompare.isNewer('0.1.0', '0.2.0'), isFalse);
    });
  });
}
