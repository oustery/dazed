import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/network/app_http.dart';
import '../../../design_system/tokens.dart';
import '../../../l10n/strings.dart';
import '../../settings/application/settings_controller.dart';
import '../../../providers/contract/cloud_provider.dart';
import '../../downloads/application/downloads_controller.dart';
import '../../library/application/library_controller.dart';

/// Просмотр фото: минимум хрома, InteractiveViewer, повтор после ошибки.
/// Медиа не перезапускается при обычной смене экрана: байты держатся в
/// состоянии экрана.
class PhotoViewerScreen extends ConsumerStatefulWidget {
  const PhotoViewerScreen({
    super.key,
    required this.sourceId,
    required this.itemJson,
  });

  final String sourceId;
  final String itemJson;

  @override
  ConsumerState<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends ConsumerState<PhotoViewerScreen> {
  CloudItem? _item;
  bool _loading = false;
  Uint8List? _bytes;
  String? _errorCode;
  bool _chromeHidden = false;

  @override
  void initState() {
    super.initState();
    try {
      final decoded = jsonDecode(widget.itemJson);
      if (decoded is Map<String, dynamic>) {
        _item = CloudItem.fromJson(decoded);
      }
    } on FormatException {
      _errorCode = 'invalidLink';
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final item = _item;
    if (item == null || _loading) return;
    setState(() {
      _loading = true;
      _errorCode = null;
    });

    try {
      final registry = ref.read(providerRegistryProvider);
      final library = ref.read(libraryControllerProvider).value;
      final source = library?.sources
          .where((s) => s.id == widget.sourceId)
          .firstOrNull;
      if (source == null) throw const NotFoundError('source-missing');

      final target = registry.guard.detect(source.url);
      if (target == null) throw const InvalidLinkError('source-url');
      final provider = registry.providerFor(target);
      final link = await provider.resolve(target);

      // Для полноразмерного просмотра берём временный download URL; для
      // экономии трафика при большом изображении используется превью,
      // если провайдер его даёт и оно достаточно большое — здесь просто
      // выбираем download URL (единый код пути, как у плеера).
      final url = await provider.resolveDownloadUrl(
        link,
        identity: item.identity,
      );
      final client = AppHttpClient();
      try {
        final resp = await client.get(
          Uri.parse(url),
          headers: provider.downloadHeaders(),
        );
        if (resp.status == 200 || resp.status == 206) {
          if (!mounted) return;
          setState(() {
            _bytes = resp.bodyBytes;
            _loading = false;
          });
        } else {
          throw errorFromHttpStatus(resp.status);
        }
      } finally {
        client.close();
      }
    } on AppError catch (e) {
      if (!mounted) return;
      setState(() {
        _errorCode = e.code;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorCode = 'network';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: _chromeHidden
          ? null
          : AppBar(
              title: Text(
                _item?.name ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                if (_item != null)
                  IconButton(
                    tooltip: s.downloadFile,
                    icon: const Icon(Icons.download_outlined),
                    onPressed: _download,
                  ),
              ],
            ),
      body: GestureDetector(
        onTap: () => setState(() => _chromeHidden = !_chromeHidden),
        child: Center(child: _buildContent(context, s, theme)),
      ),
    );
  }

  Widget _buildContent(BuildContext context, Strings s, ThemeData theme) {
    if (_loading) {
      return const CircularProgressIndicator();
    }
    if (_errorCode != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.image_not_supported_outlined, size: 48),
          const SizedBox(height: Ds.s12),
          Text(
            s.photoLoadFailed,
            style: theme.textTheme.titleSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Ds.s16),
          FilledButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_outlined),
            label: Text(s.retry),
          ),
        ],
      );
    }
    final bytes = _bytes;
    if (bytes == null) return const SizedBox.shrink();

    return InteractiveViewer(
      maxScale: 5,
      child: Image.memory(
        bytes,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Text(s.photoLoadFailed),
      ),
    );
  }

  Future<void> _download() async {
    final item = _item;
    if (item == null) return;
    final library = ref.read(libraryControllerProvider).value;
    final source = library?.sources
        .where((s) => s.id == widget.sourceId)
        .firstOrNull;
    if (source == null) return;
    await ref
        .read(downloadsControllerProvider.notifier)
        .addDownload(source, item);
    if (mounted) {
      context.push('/downloads');
    }
  }
}
