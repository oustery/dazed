import '../errors/app_error.dart';

/// Распознавание публичных ссылок поддерживаемых провайдеров и фильтр
/// небезопасных адресов (раздел 8 плана).
///
/// Принимаются ТОЛЬКО HTTPS-ссылки известных хостов. Запрещены: userinfo,
/// нестандартные порты, IP-литералы, loopback, сегменты '..' и прочие
/// неоднозначные пути. Query сохраняется в нормализованном URL, но не входит
/// в идентификатор ресурса.
enum ProviderId { yandexDisk, mailCloud, mega }

enum LinkKind { file, folder, unknown }

/// Результат распознавания ссылки: провайдер и его идентификатор ресурса.
class LinkTarget {
  const LinkTarget({
    required this.provider,
    required this.publicId,
    required this.normalizedUrl,
    required this.kind,
  });

  final ProviderId provider;

  /// Идентификатор публичного ресурса у провайдера.
  /// Яндекс: полный публичный URL (допустимое значение public_key).
  /// Mail.ru: weblink вида 'seg1/seg2[/...]'.
  final String publicId;

  final String normalizedUrl;
  final LinkKind kind;
}

class UrlGuard {
  const UrlGuard();

  static const Set<String> _yandexHosts = {
    'yadi.sk',
    'disk.yandex.ru',
    'disk.yandex.com',
    'disk.yandex.by',
    'disk.yandex.kz',
    'disk.yandex.uz',
  };

  static const Set<String> _mailHosts = {'cloud.mail.ru'};

  /// Фидбек 2026-12-10 (п.6): Mega.nz — публичные ФАЙЛОВЫЕ ссылки
  /// (/file/{handle}#{key}); папки — v2 (нужны ключи шаринга дерева узлов).
  static const Set<String> _megaHosts = {'mega.nz'};

  /// Хосты, на которые разрешено уходить за данными (API и download/CDN).
  static const List<String> _allowedDataHostSuffixes = [
    '.yandex.ru',
    'yadi.sk',
    '.yandex.net',
    '.cloud.mail.ru',
    '.datacloudmail.ru',
    'cloud.mail.ru',
    // Mega: API (g.api.mega.co.nz / g.api.mega.nz) и storage-узлы
    // (gfs*.storage.mega.nz); megad.nz — новый CDN-домен выдачи. Новые
    // домены требуют расширения allow-list (v0.1.28, фидбек п.6).
    '.mega.nz',
    'mega.nz',
    '.mega.co.nz',
    'mega.co.nz',
    '.megad.nz',
    'megad.nz',
  ];

  static bool _isIpLiteral(String host) {
    final h = host.startsWith('[') ? host.substring(1, host.length - 1) : host;
    final v4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');
    if (v4.hasMatch(h)) return true;
    return h.contains(':'); // IPv6-литерал
  }

  static bool _isPrivateHost(String host) {
    final h = host.toLowerCase();
    return h == 'localhost' ||
        h.endsWith('.localhost') ||
        h == '0.0.0.0' ||
        h.endsWith('.local');
  }

  /// Распознать публичную ссылку. Возвращает null, если ссылка не относится
  /// к поддерживаемым провайдерам или не прошла проверки безопасности.
  LinkTarget? detect(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > 2048) return null;

    Uri uri;
    try {
      uri = Uri.parse(trimmed);
    } on FormatException {
      return null;
    }

    final host = uri.host.toLowerCase();
    if (uri.scheme.toLowerCase() != 'https') return null;
    if (host.isEmpty || _isIpLiteral(host) || _isPrivateHost(host)) return null;
    if (uri.userInfo.isNotEmpty) return null;
    if (uri.hasPort && uri.port != 443) return null;
    // Фрагмент — часть ключа расшифровки у Mega (п.6): для остальных
    // провайдеров фрагменты запрещены.
    final isMega = _megaHosts.contains(host);
    if (uri.fragment.isNotEmpty && !isMega) return null;

    final path = uri.path;
    if (path.isEmpty || path.length > 1024) return null;

    if (_yandexHosts.contains(host)) return _detectYandex(host, path, uri);
    if (_mailHosts.contains(host)) return _detectMail(host, path, uri);
    if (isMega) return _detectMega(host, path, uri);
    return null;
  }

  LinkTarget? _detectYandex(String host, String path, Uri uri) {
    // Формы публичных ссылок: /d/<key> (папка), /i/<key> (файл).
    final segments = path
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    if (segments.length != 2) return null;
    final kindSeg = segments[0];
    final key = segments[1];
    if (kindSeg != 'd' && kindSeg != 'i') return null;
    if (!RegExp(r'^[A-Za-z0-9_-]{3,128}$').hasMatch(key)) return null;

    final kind = kindSeg == 'd' ? LinkKind.folder : LinkKind.file;
    final normalized = 'https://$host/$kindSeg/$key';
    // public_key принимает и полную публичную ссылку.
    return LinkTarget(
      provider: ProviderId.yandexDisk,
      publicId: normalized,
      normalizedUrl: normalized,
      kind: kind,
    );
  }

  LinkTarget? _detectMail(String host, String path, Uri uri) {
    // Форма публичной ссылки: /public/<seg1>/<seg2>[/<rest>...]
    final rawSegments = path
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    if (rawSegments.isEmpty || rawSegments.first != 'public') return null;
    if (rawSegments.length < 3) return null;

    final segments = <String>[];
    for (final seg in rawSegments.skip(1)) {
      String decoded;
      try {
        decoded = Uri.decodeComponent(seg);
      } on ArgumentError {
        return null;
      }
      if (decoded.isEmpty) return null;
      if (decoded == '.' || decoded == '..') return null;
      if (decoded.contains('/') || decoded.contains('\\')) return null;
      if (decoded.contains('\n') || decoded.contains('\r')) return null;
      segments.add(decoded);
    }
    if (segments.length < 2) return null;

    final weblink = segments.join('/');
    final normalized =
        'https://$host/public/${segments.map(Uri.encodeComponent).join('/')}';
    return LinkTarget(
      provider: ProviderId.mailCloud,
      publicId: weblink,
      normalizedUrl: normalized,
      kind: LinkKind.unknown,
    );
  }

  /// Mega.nz v0.1.30 (Mega v2): файловые и папочные ссылки, новые и
  /// legacy-форматы. Файл: /file/{h}#{key43} и /#!{h}!{key43}; папка:
  /// /folder/{h}#{key22} (вложенные /folder/{sub} игнорируются —
  /// листинг r:1 возвращает всё дерево), /#F!{h}!{key22} и /#N!{h}!{key22}.
  /// Ключ файла — 43 симв. base64url (32 байта: AES + nonce + MAC),
  /// папки — 22 симв. (share-ключ 16 байт).
  LinkTarget? _detectMega(String host, String path, Uri uri) {
    final hPattern = r'[A-Za-z0-9_-]';
    final segments = path
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    final fragment = uri.fragment;

    // Новые форматы: /file/<h>#<key> и /folder/<h>#<key>[/folder/<sub>…].
    if (segments.length >= 2 &&
        (segments.first == 'file' || segments.first == 'folder')) {
      final isFile = segments.first == 'file';
      final handle = segments[1];
      if (!RegExp('^$hPattern{8}\$').hasMatch(handle)) return null;
      if (!isFile) {
        // Вложенные сегменты — только /folder/<хендл>; игнорируем их
        // (листинг рекурсивный, подпапка доступна из дерева).
        for (var i = 2; i + 1 < segments.length; i += 2) {
          if (segments[i] != 'folder' ||
              !RegExp('^$hPattern{8}\$').hasMatch(segments[i + 1])) {
            return null;
          }
        }
        if (segments.length % 2 != 0) return null;
      } else if (segments.length != 2) {
        return null;
      }
      final keyLength = isFile ? 43 : 22;
      // Подпапка идёт в том же фрагменте: #<key>/folder/<sub> — берём
      // только ключ (листинг r:1 вернёт всё дерево).
      final keyMatch = RegExp(
        '^($hPattern{$keyLength})(/folder/$hPattern{8})*\$',
      ).firstMatch(fragment);
      if (keyMatch == null) return null;
      final key = keyMatch.group(1)!;
      final kind = isFile ? LinkKind.file : LinkKind.folder;
      return LinkTarget(
        provider: ProviderId.mega,
        publicId: '$handle#$key',
        normalizedUrl: 'https://mega.nz/${segments.first}/$handle#$key',
        kind: kind,
      );
    }

    // Legacy-форматы: /#!{h}!{key} (файл), /#F!{h}!{key} и
    // /#N!{h}!{key} (папки); весь идентификатор — во фрагменте.
    if (segments.isEmpty && fragment.isNotEmpty) {
      final fileLegacy = RegExp(
        '^!($hPattern{8})!($hPattern{43})\$',
      ).firstMatch(fragment);
      if (fileLegacy != null) {
        return LinkTarget(
          provider: ProviderId.mega,
          publicId: '${fileLegacy.group(1)!}#${fileLegacy.group(2)!}',
          normalizedUrl:
              'https://mega.nz/file/${fileLegacy.group(1)!}'
              '#${fileLegacy.group(2)!}',
          kind: LinkKind.file,
        );
      }
      final folderLegacy = RegExp(
        '^[FN]!($hPattern{8})!($hPattern{22})\$',
      ).firstMatch(fragment);
      if (folderLegacy != null) {
        return LinkTarget(
          provider: ProviderId.mega,
          publicId: '${folderLegacy.group(1)!}#${folderLegacy.group(2)!}',
          normalizedUrl:
              'https://mega.nz/folder/${folderLegacy.group(1)!}'
              '#${folderLegacy.group(2)!}',
          kind: LinkKind.folder,
        );
      }
      return null;
    }
    return null;
  }

  /// Строгая проверка распознанной ссылки: выбрасывает InvalidLinkError.
  LinkTarget requireLink(String raw) {
    final target = detect(raw);
    if (target == null) {
      throw const InvalidLinkError('not-a-supported-public-link');
    }
    return target;
  }

  /// Разрешён ли адрес для загрузки данных (API, CDN, превью).
  /// Каждый редирект проходит через эту же проверку.
  bool isAllowedDataHost(Uri uri) {
    if (uri.scheme.toLowerCase() != 'https') return false;
    final host = uri.host.toLowerCase();
    if (host.isEmpty || _isIpLiteral(host) || _isPrivateHost(host)) {
      return false;
    }
    if (uri.hasPort && uri.port != 443) return false;
    return _allowedDataHostSuffixes.any(
      (suffix) => host == suffix || host.endsWith(suffix),
    );
  }
}
