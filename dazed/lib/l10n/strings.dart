/// Локализация RU/EN (R-07): геттеры генерируются из единого источника
/// lib/l10n/strings_data.dart (tool/gen_strings.dart). Язык по умолчанию —
/// русский; выбирается в настройках или берётся системный. Логика
/// форматирования (даты, множественные числа) остаётся рукописной.
library;

import 'strings_data.dart';
import 'strings_keys.g.dart';

enum AppLanguage { system, russian, english }

class Strings with StringsKeysMixin {
  const Strings._(this._values, {required this.isEn});

  final Map<String, String> _values;

  /// Нужен для локализованного форматирования дат и множественных чисел
  /// (fmtDateTime, filesCount) без зависимости от intl.
  final bool isEn;

  static const Strings ru = Strings._(kStringsRu, isEn: false);
  static const Strings en = Strings._(kStringsEn, isEn: true);

  static Strings resolve(AppLanguage language, {String? systemLocaleCode}) {
    switch (language) {
      case AppLanguage.russian:
        return ru;
      case AppLanguage.english:
        return en;
      case AppLanguage.system:
        final code = (systemLocaleCode ?? '').toLowerCase();
        return code.startsWith('ru') ? ru : en;
    }
  }

  @override
  String get(String key) => _values[key] ?? key;

  static const List<String> _monthsRu = [
    'янв',
    'фев',
    'мар',
    'апр',
    'мая',
    'июн',
    'июл',
    'авг',
    'сен',
    'окт',
    'ноя',
    'дек',
  ];
  static const List<String> _monthsEn = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// «6 дек 2025, 13:47» — человекочитаемая дата вместо сырого substring.
  String fmtDateTime(DateTime d) {
    final month = isEn ? _monthsEn[d.month - 1] : _monthsRu[d.month - 1];
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return isEn
        ? '$month ${d.day}, ${d.year}, $hh:$mm'
        : '${d.day} $month ${d.year}, $hh:$mm';
  }

  /// «1 файл / 2 файла / 5 файлов» — русские правила множественного числа.
  String filesCount(int n) {
    if (isEn) return '$n ${n == 1 ? 'file' : 'files'}';
    final mod10 = n % 10;
    final mod100 = n % 100;
    final word = (mod10 == 1 && mod100 != 11)
        ? 'файл'
        : (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14))
        ? 'файла'
        : 'файлов';
    return '$n $word';
  }
}

(String, String) errorMessageByCode(String code, Strings s) => switch (code) {
  'invalidLink' => (s.errInvalidLinkTitle, s.errInvalidLinkBody),
  'notFound' => (s.errNotFoundTitle, s.errNotFoundBody),
  'accessDenied' => (s.errAccessDeniedTitle, s.errAccessDeniedBody),
  'passwordRequired' => (s.errPasswordTitle, s.errPasswordBody),
  'rateLimited' => (s.errRateLimitedTitle, s.errRateLimitedBody),
  'network' => (s.errNetworkTitle, s.errNetworkBody),
  'unsupported' => (s.errUnsupportedTitle, s.errUnsupportedBody),
  'providerChanged' => (s.errProviderChangedTitle, s.errProviderChangedBody),
  'storage' => (s.errStorageTitle, s.errStorageBody),
  _ => (s.errorTitle, s.errGenericBody),
};
