import 'dart:convert';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/network/app_http.dart';
import '../../../design_system/tokens.dart';
import '../../../l10n/strings.dart';
import '../../../providers/contract/cloud_provider.dart';
import '../../downloads/application/downloads_controller.dart';
import '../../library/application/library_controller.dart';
import '../../settings/application/settings_controller.dart';

/// Просмотр фото: чёрный фон без хрома, оверлей-панель с плавным скрытием,
/// двойной тап — зум 2,5× в точку касания, повтор после ошибки. Медиа не
/// перезапускается при обычной смене экрана: байты держатся в состоянии
/// экрана.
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

class _PhotoViewerScreenState extends ConsumerState<PhotoViewerScreen>
    with TickerProviderStateMixin {
  CloudItem? _item;
  bool _loading = false;
  Uint8List? _bytes;
  String? _errorCode;
  bool _chromeHidden = false;

  final TransformationController _transform = TransformationController();
  late final AnimationController _zoomCtrl =
      AnimationController(vsync: this, duration: Ds.animFast)..addListener(() {
        final anim = _zoomAnim;
        if (anim != null) _transform.value = anim.value;
      });
  Animation<Matrix4>? _zoomAnim;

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

  @override
  void dispose() {
    _zoomCtrl.dispose();
    _transform.dispose();
    super.dispose();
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
          _transform.value = Matrix4.identity();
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

  void _toggleChrome() => setState(() => _chromeHidden = !_chromeHidden);

  /// Двойной тап: зум 2,5× с центром в точке касания (стандарт медиа-вьюверов).
  void _handleDoubleTap(TapDownDetails d) {
    final current = _transform.value.getMaxScaleOnAxis();
    final Matrix4 end;
    if (current > 1.5) {
      end = Matrix4.identity();
    } else {
      // При масштабе s центр в точке p: translate(-(s-1)·p), затем scale(s).
      end = Matrix4.identity()
        ..translateByDouble(
          -d.localPosition.dx * 1.5,
          -d.localPosition.dy * 1.5,
          0,
          1,
        )
        ..scaleByDouble(2.5, 2.5, 2.5, 1);
    }
    _zoomAnim = Matrix4Tween(
      begin: _transform.value,
      end: end,
    ).animate(CurvedAnimation(parent: _zoomCtrl, curve: Ds.easeOut));
    _zoomCtrl.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);

    // Светлые системные значки на чёрном фоне просмотрщика.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleChrome,
                child: Center(child: _buildContent(s)),
              ),
            ),
            Positioned(left: 0, right: 0, top: 0, child: _topBar(s)),
          ],
        ),
      ),
    );
  }

  /// Верхняя панель-оверлей: плавный уход вместе с хромом, как в системном
  /// просмотрщике; раньше панель исчезала мгновенно.
  Widget _topBar(Strings s) {
    return AnimatedSlide(
      duration: Ds.animNormal,
      curve: Ds.emphasized,
      offset: _chromeHidden ? const Offset(0, -1.4) : Offset.zero,
      child: AnimatedOpacity(
        duration: Ds.animFast,
        opacity: _chromeHidden ? 0 : 1,
        child: IgnorePointer(
          ignoring: _chromeHidden,
          child: SafeArea(
            child: Container(
              color: Colors.black.withValues(alpha: 0.45),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                children: [
                  IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).backButtonTooltip,
                    color: Colors.white,
                    icon: const Icon(Icons.arrow_back_outlined),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  Expanded(
                    child: Text(
                      _item?.name ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  if (_item != null)
                    IconButton(
                      tooltip: s.downloadFile,
                      color: Colors.white,
                      icon: const Icon(Icons.download_outlined),
                      onPressed: _download,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(Strings s) {
    if (_loading) {
      return const CircularProgressIndicator(color: Colors.white);
    }
    if (_errorCode != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.image_not_supported_outlined, size: 48),
          const SizedBox(height: Ds.s12),
          Text(
            s.photoLoadFailed,
            style: const TextStyle(color: Colors.white),
            textAlign: TextAlign.center,
          ),
          // v0.1.32 (исправление): при неразбираемом item (_item == null)
          // «Повторить» была мёртвой — _load рано выходил по null. Кнопка
          // показывается только там, где повтор имеет смысл.
          if (_item != null) ...[
            const SizedBox(height: Ds.s16),
            FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_outlined),
              label: Text(s.retry),
            ),
          ],
        ],
      );
    }
    final bytes = _bytes;
    if (bytes == null) return const SizedBox.shrink();

    // Плавное появление кадра + зум по двойному тапу внутри вьювера
    // (координаты касания — координаты содержимого).
    return AnimatedSwitcher(
      duration: Ds.animNormal,
      child: InteractiveViewer(
        key: const ValueKey('photo'),
        transformationController: _transform,
        maxScale: 5,
        child: GestureDetector(
          onDoubleTapDown: _handleDoubleTap,
          onDoubleTap: () {},
          child: Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => Text(s.photoLoadFailed),
          ),
        ),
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
