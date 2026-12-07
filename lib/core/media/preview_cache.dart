import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/app_http.dart';
import '../security/url_guard.dart';
import '../../features/settings/application/settings_controller.dart';

/// Управляемый дисковый кеш предпросмотров: LRU, лимит из настроек
/// (стартовое значение 512 МБ, раздел 6 плана).
///
/// Ключ — SHA-256 URL; временные адреса могут создавать новые записи после
/// истечения. Кеш плеера отдельно и не смешивается с этим кешем.
class PreviewCache {
  PreviewCache({
    required this.dir,
    required this.limitBytes,
    AppHttpClient? httpClient,
  }) : _http = httpClient ?? AppHttpClient();

  final Directory dir;
  final int limitBytes;
  final AppHttpClient _http;
  final Map<String, Future<File?>> _inFlight = {};
  static const int _maxPreviewBytes = 5 * 1024 * 1024;
  final UrlGuard _guard = const UrlGuard();

  /// A bounded preview download. Identical concurrent requests share one write.
  Future<File?> fetch(String url, {Map<String, String>? headers}) {
    return _inFlight.putIfAbsent(url, () async {
      try {
        return await _fetch(url, headers: headers);
      } finally {
        _inFlight.remove(url);
      }
    });
  }

  Future<File?> _fetch(String url, {Map<String, String>? headers}) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !_guard.isAllowedDataHost(uri)) return null;
    final key = sha256.convert(utf8.encode(url)).toString();
    final file = File('${dir.path}${Platform.pathSeparator}p_$key');
    try {
      if (await file.exists()) {
        await file.setLastModified(DateTime.now());
        return file;
      }
      final response = await _http.getStream(
        uri,
        headers: headers,
        timeout: const Duration(seconds: 15),
      );
      if (response.statusCode != 200 ||
          (response.contentLength != null &&
              response.contentLength! > _maxPreviewBytes)) {
        await response.stream.listen((_) {}).cancel();
        return null;
      }
      final bytes = BytesBuilder(copy: false);
      var size = 0;
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 15),
      )) {
        size += chunk.length;
        if (size > _maxPreviewBytes) return null;
        bytes.add(chunk);
      }
      if (size == 0) return null;
      await dir.create(recursive: true);
      await file.writeAsBytes(bytes.takeBytes(), flush: true);
      unawaitedEnforce();
      return file;
    } catch (_) {
      return null;
    }
  }

  void close() => _http.close();

  /// Поддержка лимита: удаляем самые старые, пока кеш не впишется.
  Future<void> enforceLimit() async {
    final files = await _files();
    var total = 0;
    for (final f in files) {
      total += await f.length();
    }
    if (total <= limitBytes) return;
    final sorted = [...files]
      ..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    for (final f in sorted) {
      if (total <= limitBytes) break;
      try {
        total -= await f.length();
        await f.delete();
      } on FileSystemException {
        // ignore
      }
    }
  }

  void unawaitedEnforce() {
    unawaited(enforceLimit().catchError((_) {}));
  }

  Future<int> currentSize() async {
    var total = 0;
    for (final f in await _files()) {
      total += await f.length();
    }
    return total;
  }

  Future<void> clear() async {
    for (final f in await _files()) {
      try {
        await f.delete();
      } on FileSystemException {
        // ignore
      }
    }
  }

  Future<List<File>> _files() async {
    if (!await dir.exists()) return [];
    final list = <File>[];
    await for (final entity in dir.list()) {
      if (entity is File) list.add(entity);
    }
    return list;
  }
}

final previewCacheProvider = FutureProvider<PreviewCache>((ref) async {
  final dir = await ref.watch(previewCacheDirProvider.future);
  final limitMb = ref.watch(settingsControllerProvider).cacheLimitMb;
  final cache = PreviewCache(dir: dir, limitBytes: limitMb * 1024 * 1024);
  ref.onDispose(cache.close);
  return cache;
});

/// Виджет превью: файл из кеша или иконка-заглушка. Ошибки сети не
/// ломают список — показывается иконка типа файла.
class PreviewImage extends ConsumerStatefulWidget {
  const PreviewImage({
    super.key,
    required this.url,
    this.icon,
    this.borderRadius,
    this.headers,
  });

  final String? url;
  final IconData? icon;
  final BorderRadius? borderRadius;
  final Map<String, String>? headers;

  @override
  ConsumerState<PreviewImage> createState() => _PreviewImageState();
}

class _PreviewImageState extends ConsumerState<PreviewImage> {
  File? _file;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load(widget.url);
  }

  @override
  void didUpdateWidget(covariant PreviewImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _file = null;
      _load(widget.url);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = _file != null
        ? Image.file(
            _file!,
            fit: BoxFit.cover,
            width: double.infinity,
            errorBuilder: (_, _, _) => _icon(theme),
          )
        : _icon(theme);
    return ClipRRect(
      borderRadius: widget.borderRadius ?? BorderRadius.circular(8),
      child: SizedBox.expand(child: content),
    );
  }

  Widget _icon(ThemeData theme) => Container(
    color: theme.colorScheme.surfaceContainerHighest,
    alignment: Alignment.center,
    child: Icon(
      widget.icon ?? Icons.image_outlined,
      color: theme.colorScheme.outline,
    ),
  );

  Future<void> _load(String? url) async {
    final generation = ++_generation;
    if (url == null) return;
    try {
      final cache = await ref.read(previewCacheProvider.future);
      final file = await cache.fetch(url, headers: widget.headers);
      if (mounted && generation == _generation) setState(() => _file = file);
    } catch (_) {
      // A missing preview must not break the folder.
    }
  }
}
