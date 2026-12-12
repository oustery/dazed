import 'dart:async';
import 'dart:io';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/app_http.dart';
import '../security/url_guard.dart';
import '../../features/settings/application/settings_controller.dart';

/// Управляемый дисковый кеш предпросмотров: LRU, лимит из настроек
/// (стартовое значение 512 МБ, раздел 6 плана).
///
/// Ключ — стабильный URL превью (не временная ссылка загрузки); при
/// очистке ничего «старого» не показывается как актуальное. Кеш плеера
/// отдельно и не смешивается с этим кешем.
class PreviewCache {
  PreviewCache({required this.dir, required this.limitBytes});

  final Directory dir;
  final int limitBytes;
  final AppHttpClient _http = AppHttpClient();
  final UrlGuard _guard = const UrlGuard();

  /// Файл превью из кеша; при отсутствии — загрузка. null при ошибке.
  Future<File?> fetch(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !_guard.isAllowedDataHost(uri)) return null;

    final key = _keyFor(url);
    final file = File('${dir.path}${Platform.pathSeparator}$key');
    if (await file.exists()) {
      // Обновляем mtime как отметку использования (LRU).
      try {
        await file.setLastModified(DateTime.now());
      } on FileSystemException {
        // ignore
      }
      return file;
    }

    try {
      final resp = await _http.get(uri, timeout: const Duration(seconds: 15));
      if (resp.status != 200) return null;
      if (resp.bodyBytes.isEmpty) return null;
      await file.writeAsBytes(resp.bodyBytes, flush: true);
      unawaitedEnforce();
      return file;
    } catch (_) {
      return null;
    }
  }

  String _keyFor(String url) {
    final bytes = url.codeUnits;
    var hash = 0xcbf29ce484222325;
    for (final b in bytes) {
      hash ^= b & 0xff;
      hash = (hash * 0x100000001b3) & 0x7fffffffffffffff;
    }
    return 'p_${hash.toRadixString(36)}';
  }

  /// Время файла без исключений: гонка с очисткой давала
  /// FileSystemException прямо в компараторе сортировки.
  DateTime _mtimeSafe(File f) {
    try {
      return f.lastModifiedSync();
    } on FileSystemException {
      return DateTime.fromMillisecondsSinceEpoch(0);
    }
  }

  /// Поддержка лимита: удаляем самые старые, пока кеш не впишется.
  Future<void> enforceLimit() async {
    final files = await _files();
    var total = 0;
    for (final f in files) {
      total += await f.length();
    }
    if (total <= limitBytes) return;
    final sorted = [...files]
      // v0.1.32 (исправление): lastModifiedSync() в компараторе бросал,
      // если файл удалялся параллельной чисткой — необработанная ошибка
      // зоны из unawaited enforceLimit. Безопасное время файла.
      ..sort((a, b) => _mtimeSafe(a).compareTo(_mtimeSafe(b)));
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
    unawaited(enforceLimit());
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
  return PreviewCache(dir: dir, limitBytes: limitMb * 1024 * 1024);
});

/// Виджет превью: файл из кеша или иконка-заглушка. Ошибки сети не
/// ломают список — показывается иконка типа файла.
class PreviewImage extends ConsumerStatefulWidget {
  const PreviewImage({
    super.key,
    required this.url,
    this.icon,
    this.borderRadius,
  });

  final String? url;
  final IconData? icon;
  final BorderRadius? borderRadius;

  @override
  ConsumerState<PreviewImage> createState() => _PreviewImageState();
}

class _PreviewImageState extends ConsumerState<PreviewImage> {
  File? _file;
  bool _loading = false;
  String? _loadedUrl;

  @override
  void didUpdateWidget(PreviewImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // BUG-008: ListView.builder без ключей переиспользует state при смене
    // url — сбрасываем результат, иначе под новым элементом до конца
    // загрузки показывалось превью прежнего элемента.
    if (oldWidget.url != widget.url) {
      _file = null;
      _loading = false;
      _loadedUrl = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.url != null && _loadedUrl != widget.url && !_loading) {
      _loading = true;
      _loadedUrl = widget.url;
      _load();
    }

    final theme = Theme.of(context);
    Widget content;
    if (_file != null) {
      content = ClipRRect(
        borderRadius: widget.borderRadius ?? BorderRadius.circular(8),
        child: Image.file(
          _file!,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _icon(theme),
        ),
      );
    } else if (_loading) {
      // Волна 2: пока превью грузится — skeleton-плейс (без иконки типа
      // файла), чтобы сетка не «мигала» иконками.
      content = Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: widget.borderRadius ?? BorderRadius.circular(8),
        ),
      );
    } else {
      content = _icon(theme);
    }

    return AspectRatio(aspectRatio: 1, child: content);
  }

  Widget _icon(ThemeData theme) => Container(
    color: theme.colorScheme.surfaceContainerHighest,
    alignment: Alignment.center,
    child: Icon(
      widget.icon ?? Icons.image_outlined,
      color: theme.colorScheme.outline,
    ),
  );

  Future<void> _load() async {
    final url = widget.url!;
    try {
      final cache = await ref.read(previewCacheProvider.future);
      final file = await cache.fetch(url);
      // BUG-008: ответ устарел, если url элемента уже сменился — чужой файл
      // не должен попадать в переиспользованный state.
      if (mounted && file != null && widget.url == url) {
        setState(() => _file = file);
      }
    } catch (_) {
      // Тишина: превью не критично.
    } finally {
      if (mounted && widget.url == url) {
        setState(() => _loading = false);
      }
    }
  }
}
