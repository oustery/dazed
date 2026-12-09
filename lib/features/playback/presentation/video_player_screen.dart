import 'dart:async';
import 'dart:convert';

// R-12: material.dart де-факто заменяется material_ui —
// отдельная задача миграции (см. README); подавление точечное.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';

import '../../../core/errors/app_error.dart';
import '../../../design_system/dazed_tokens.dart';
import '../../../design_system/frosted_glass.dart';
import '../../../design_system/tokens.dart';
import '../../../l10n/strings.dart';
import '../../../providers/contract/cloud_provider.dart';
import '../../downloads/application/downloads_controller.dart';
import '../../library/application/library_controller.dart';
import '../../settings/application/settings_controller.dart';
import '../application/position_store.dart';

/// Скорости плеера (аудит 6.7: выбор скорости 0.5–2×).
const List<double> playerSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// Цель перемотки двойным тапом ±10 с: зажим по границам файла.
/// Чистая функция — тестируется без видеоплеера.
Duration seekTarget(Duration current, Duration duration, int deltaSeconds) {
  final target = current + Duration(seconds: deltaSeconds);
  if (target < Duration.zero) return Duration.zero;
  if (target > duration) return duration;
  return target;
}

/// Встроенный видеоплеер: пауза, seek, скорость, полноэкранный режим,
/// сохранение позиции локально, явные ошибки кодека/сети, обновление
/// истёкшего URL с безопасным восстановлением позиции (раздел 3 и 6 плана).
///
/// Волна 3 (аудит 6.7): контролы — Frosted Glass (blur 20 + tint surface
/// 70%, зоны 56 dp), DoubleTap-зоны ±10 с с озвучкой, выбор скорости
/// меню, индикатор «Продолжаем с 12:34»; hide-таймер прежний, появление
/// и скрытие панелей — пружина 200 мс (fade + slide 16 dp).
class VideoPlayerScreen extends ConsumerStatefulWidget {
  const VideoPlayerScreen({
    super.key,
    required this.sourceId,
    required this.itemJson,
  });

  final String sourceId;
  final String itemJson;

  @override
  ConsumerState<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen> {
  CloudItem? _item;
  VideoPlayerController? _controller;
  bool _initializing = true;
  String? _errorCode;
  bool _showChrome = true;
  double _speed = 1.0;
  Timer? _positionSaveTimer;
  Timer? _chromeTimer;
  Timer? _resumeTimer;
  Duration? _resumeHint;
  int _urlAttempts = 0;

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
      _initializing = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _initPlayer());
  }

  String get _positionKey =>
      'v|${widget.sourceId}|${_item?.identity ?? ''}|${_item?.name ?? ''}';

  Future<void> _initPlayer({bool isRetry = false}) async {
    final item = _item;
    if (item == null) return;
    setState(() {
      _initializing = true;
      if (!isRetry) _errorCode = null;
    });

    await _controller?.dispose();
    _controller = null;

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

      // URL по требованию; при истечении — повторное разрешение.
      final url = await provider.resolveDownloadUrl(
        link,
        identity: item.identity,
      );
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(url),
        httpHeaders: provider.downloadHeaders(),
      );

      _controller = controller;
      await controller.initialize();

      final store = ref.read(playbackPositionStoreProvider);
      final savedMs = await store.load(_positionKey);
      if (savedMs > 0 && savedMs < controller.value.duration.inMilliseconds) {
        await controller.seekTo(Duration(milliseconds: savedMs));
        // Аудит 6.7: индикатор «Продолжаем с 12:34» — 4 с, как панели.
        if (mounted) {
          setState(() => _resumeHint = Duration(milliseconds: savedMs));
          _resumeTimer?.cancel();
          _resumeTimer = Timer(const Duration(seconds: 4), () {
            if (mounted) setState(() => _resumeHint = null);
          });
        }
      }
      await controller.setPlaybackSpeed(_speed);
      await controller.play();

      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _initializing = false;
        _urlAttempts = 0;
      });
      _armChromeTimer();

      controller.addListener(_onPlayerUpdate);
      _positionSaveTimer?.cancel();
      _positionSaveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        _savePosition();
      });
    } on AppError catch (e) {
      if (!mounted) return;
      setState(() {
        _errorCode = e.code;
        _initializing = false;
      });
    } catch (e) {
      // video_player не всегда даёт типизированную ошибку: кодек/сеть.
      // Автообновление URL один раз — истечение временной ссылки.
      if (_urlAttempts < 1) {
        _urlAttempts++;
        await _initPlayer(isRetry: true);
        return;
      }
      if (!mounted) return;
      setState(() {
        _errorCode = 'unsupported';
        _initializing = false;
      });
    }
  }

  void _onPlayerUpdate() {
    final controller = _controller;
    if (controller == null) return;
    if (controller.value.hasError && mounted) {
      setState(() => _errorCode = 'network');
      _savePosition();
    }
  }

  Future<void> _savePosition() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final position = controller.value.position.inMilliseconds;
    final duration = controller.value.duration.inMilliseconds;
    if (position >= duration - 500) return; // досмотрено — не сохраняем
    await ref.read(playbackPositionStoreProvider).save(_positionKey, position);
  }

  // ===== Хром: показ/скрытие с авто-таймером =====

  void _toggleChrome() {
    setState(() => _showChrome = !_showChrome);
    if (_showChrome) _armChromeTimer();
  }

  void _armChromeTimer() {
    _chromeTimer?.cancel();
    final playing = _controller?.value.isPlaying ?? false;
    if (!playing) return; // на паузе панели не прячутся
    _chromeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && (_controller?.value.isPlaying ?? false)) {
        setState(() => _showChrome = false);
      }
    });
  }

  /// Двойной тап: ±10 с (аудит 6.7). Таймер хрома перезаряжается —
  /// перемотка ввода есть, панели не исчезают под рукой.
  void _seekBy(int deltaSeconds) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final value = controller.value;
    controller.seekTo(seekTarget(value.position, value.duration, deltaSeconds));
    _armChromeTimer();
  }

  @override
  void dispose() {
    _positionSaveTimer?.cancel();
    _chromeTimer?.cancel();
    _resumeTimer?.cancel();
    _savePosition();
    _controller?.removeListener(_onPlayerUpdate);
    _controller?.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Область кадра: тап — показать/спрятать хром.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleChrome,
              child: Center(child: _buildBody(s)),
            ),
          ),
          // Аудит 6.7: DoubleTap-зоны ±10 с — левая/правая трети кадра,
          // каждая озвучена (Semantics-кнопка без дубля фокуса).
          if (_controller?.value.isInitialized ?? false) ...[
            _seekZone(s, forward: false),
            _seekZone(s, forward: true),
          ],
          Positioned(left: 8, right: 8, top: 0, child: _topBar(s)),
          if (_controller?.value.isInitialized ?? false)
            Positioned(
              left: 8,
              right: 8,
              bottom: 0,
              child: _controlsOverlay(s),
            ),
          if (_resumeHint != null) _resumeIndicator(s),
        ],
      ),
    );
  }

  Widget _seekZone(Strings s, {required bool forward}) {
    final width = MediaQuery.sizeOf(context).width / 3;
    return Positioned(
      top: 0,
      bottom: 0,
      left: forward ? null : 0,
      right: forward ? 0 : null,
      width: width,
      child: Semantics(
        button: true,
        label: forward ? s.playerSeekForward10 : s.playerSeekBack10,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: () => _seekBy(forward ? 10 : -10),
        ),
      ),
    );
  }

  Widget _topBar(Strings s) {
    final value = _controller?.value;
    final scheme = Theme.of(context).colorScheme;
    // Аудит 6.7: крупные зоны касания — 56 dp.
    final buttonStyle = IconButton.styleFrom(
      minimumSize: const Size(56, 56),
      foregroundColor: scheme.onSurface,
    );
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: GlassReveal(
          visible: _showChrome,
          alignment: Alignment.topCenter,
          child: FrostedGlass(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              children: [
                IconButton(
                  style: buttonStyle,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  icon: const Icon(Icons.arrow_back_outlined),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                Expanded(
                  child: Text(
                    _item?.name ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.onSurface),
                  ),
                ),
                // Аудит 6.7: выбор скорости — PopupMenu 0.5–2×.
                PopupMenuButton<double>(
                  style: buttonStyle,
                  tooltip: s.speedOf,
                  icon: const Icon(Icons.speed_outlined),
                  initialValue: _speed,
                  onSelected: (speed) {
                    setState(() => _speed = speed);
                    _controller?.setPlaybackSpeed(speed);
                    _armChromeTimer();
                  },
                  itemBuilder: (context) => [
                    for (final speed in playerSpeeds)
                      PopupMenuItem(
                        value: speed,
                        child: Text('${s.playerSpeed}: ${speed}x'),
                      ),
                  ],
                ),
                IconButton(
                  style: buttonStyle,
                  tooltip: s.playerFullscreen,
                  icon: const Icon(Icons.fullscreen_outlined),
                  onPressed: _enterFullscreen,
                ),
                // Индикатор скорости и позиция сохранения — рядом с
                // названием не загромождают панель.
                if (value?.isInitialized ?? false)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      '${_fmt(value!.position)} / ${_fmt(value.duration)}',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(Strings s) {
    if (_initializing) {
      return const CircularProgressIndicator(color: Colors.white);
    }
    if (_errorCode != null) {
      final (title, body) = _errorText(_errorCode!, s);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.videocam_off_outlined,
            size: 48,
            color: Colors.white70,
          ),
          const SizedBox(height: Ds.s12),
          Text(title, style: const TextStyle(color: Colors.white)),
          const SizedBox(height: Ds.s4),
          Text(
            body,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Ds.s16),
          Wrap(
            spacing: Ds.s8,
            children: [
              FilledButton.icon(
                onPressed: () => _initPlayer(isRetry: true),
                icon: const Icon(Icons.refresh_outlined),
                label: Text(s.retry),
              ),
              if (_item != null)
                OutlinedButton.icon(
                  onPressed: _download,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.download_outlined),
                  label: Text(s.downloadFile),
                ),
            ],
          ),
        ],
      );
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.shrink();
    }

    final size = controller.value.size;
    // Экзотические потоки могут отдать нулевой размер до первого кадра.
    final ratio = (size.width > 0 && size.height > 0)
        ? size.aspectRatio
        : 16.0 / 9.0;
    return AspectRatio(aspectRatio: ratio, child: VideoPlayer(controller));
  }

  Widget _controlsOverlay(Strings s) {
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: GlassReveal(
          visible: _showChrome,
          alignment: Alignment.bottomCenter,
          child: FrostedGlass(
            padding: const EdgeInsets.all(Ds.s12),
            child: _buildControls(controller, s),
          ),
        ),
      ),
    );
  }

  Widget _buildControls(VideoPlayerController controller, Strings s) {
    final value = controller.value;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
              // Аудит 6.7: крупные кнопки — 56 dp.
              style: IconButton.styleFrom(
                minimumSize: const Size(56, 56),
                foregroundColor: scheme.onSurface,
              ),
              tooltip: value.isPlaying ? s.playerPause : s.playerPlay,
              icon: AnimatedSwitcher(
                duration: Ds.animFast,
                child: Icon(
                  value.isPlaying
                      ? Icons.pause_circle_outline
                      : Icons.play_circle_outline,
                  key: ValueKey(value.isPlaying),
                  size: 40,
                ),
              ),
              onPressed: () {
                if (value.isPlaying) {
                  controller.pause();
                } else {
                  controller.play();
                }
                _armChromeTimer();
              },
            ),
            const SizedBox(width: Ds.s8),
            Expanded(
              child: Slider(
                value: value.position.inMilliseconds
                    .clamp(0, value.duration.inMilliseconds)
                    .toDouble(),
                max:
                    value.duration.inMilliseconds.toDouble().clamp(
                          1,
                          double.infinity,
                        )
                        as double,
                onChanged: (ms) {
                  controller.seekTo(Duration(milliseconds: ms.round()));
                },
                onChangeEnd: (_) => _armChromeTimer(),
              ),
            ),
            const SizedBox(width: Ds.s8),
            // Позиция и полная длительность — раньше показывалась только позиция.
            Text(
              '${_fmt(value.position)} / ${_fmt(value.duration)}',
              style: TextStyle(color: scheme.onSurface, fontSize: 12),
            ),
          ],
        ),
        if (_speed != 1.0)
          Text(
            '${s.playerSpeed}: ${_speed}x',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
      ],
    );
  }

  /// Аудит 6.7: индикатор «Продолжаем с 12:34» — стеклянный чип,
  /// пружина 200 мс (fade + slide 16 dp), скрытие через 4 с.
  Widget _resumeIndicator(Strings s) {
    final hint = _resumeHint!;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 112,
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : DazedTokens.of(context).motionMorph,
          curve: Ds.easeOut,
          builder: (context, t, child) => Opacity(
            opacity: t.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, (1 - t) * Ds.s16),
              child: child,
            ),
          ),
          child: FrostedGlass(
            padding: const EdgeInsets.symmetric(
              horizontal: Ds.s16,
              vertical: 10,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.history_outlined,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: Ds.s8),
                Text(
                  s.playerResume.replaceAll('{t}', _fmt(hint)),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final sec = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${d.inHours > 0 ? '${d.inHours}:' : ''}$m:$sec';
  }

  Future<void> _enterFullscreen() async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    if (mounted) {
      // Выход из полноэкранного режима — системной кнопкой «назад»;
      // dispose восстанавливает портрет и SystemUI.
    }
  }

  (String, String) _errorText(String code, Strings s) => switch (code) {
    'network' => (s.errNetworkTitle, s.playerUrlExpired),
    'unsupported' => (s.videoUnsupported, s.playerCodecError),
    'notFound' => (s.errNotFoundTitle, s.errNotFoundBody),
    'accessDenied' => (s.errAccessDeniedTitle, s.errAccessDeniedBody),
    'passwordRequired' => (s.errPasswordTitle, s.errPasswordBody),
    _ => (s.errNetworkTitle, s.errNetworkBody),
  };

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
