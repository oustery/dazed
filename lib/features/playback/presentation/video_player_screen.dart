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

import '../../../app/platform_channel.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/util/file_size.dart';
import '../../../design_system/dazed_tokens.dart';
import '../../../design_system/frosted_glass.dart';
import '../../../design_system/tokens.dart';
import '../../../l10n/strings.dart';
import '../../../providers/contract/cloud_provider.dart';
import '../../downloads/application/downloads_controller.dart';
import '../../library/application/library_controller.dart';
import '../../settings/application/settings_controller.dart';
import '../application/position_store.dart';
import '../application/seek_bar_logic.dart';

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

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen>
    with WidgetsBindingObserver {
  CloudItem? _item;
  VideoPlayerController? _controller;
  bool _initializing = true;
  String? _errorCode;
  bool _showChrome = true;
  double _speed = 1.0;
  bool _muted = false;
  String? _providerName;
  Timer? _positionSaveTimer;
  Timer? _chromeTimer;
  Timer? _resumeTimer;
  Duration? _resumeHint;
  int _urlAttempts = 0;

  /// Фидбек 2026-12-11 (исправление гонки): поколение попытки
  /// инициализации. Быстрый двойной тап по «Повторить» или retry во время
  /// ещё не завершённой инициализации не должен плодить параллельные
  /// цепочки await — устаревшая попытка прерывает сам себя.
  int _initSeq = 0;

  /// Повторный вход в _initPlayer подавляется (деbounce кнопки Retry).
  bool _initInFlight = false;

  /// Фидбек п.3: локальное состояние перетаскивания полосы позиции —
  /// seek уходит в сеть один раз при отпускании (см. SeekBarDrag).
  final SeekBarDrag _seekDrag = SeekBarDrag();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    try {
      final decoded = jsonDecode(widget.itemJson);
      if (decoded is Map<String, dynamic>) {
        _item = CloudItem.fromJson(decoded);
      } else {
        // Не-Map JSON (исправление): раньше плеер молча зависал на спиннере.
        _errorCode = 'invalidLink';
        _initializing = false;
      }
    } on FormatException {
      _errorCode = 'invalidLink';
      _initializing = false;
    } catch (_) {
      // Любая иная ошибка разбора фикстуры узла — та же явная ошибка UI,
      // а не краш при открытии (исправление).
      _errorCode = 'invalidLink';
      _initializing = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _initPlayer();
    });
  }

  String get _positionKey =>
      'v|${widget.sourceId}|${_item?.identity ?? ''}|${_item?.name ?? ''}';

  /// Закрытие контроллера с отсоединением слушателя (единая точка,
  /// чтобы ни один путь не оставлял ExoPlayer-ресурсы незакрытыми).
  Future<void> _disposeController() async {
    _controller?.removeListener(_onPlayerUpdate);
    final c = _controller;
    _controller = null;
    try {
      await c?.dispose();
    } catch (_) {
      // video_player иногда кидает при dispose мёртвого канала — ресурс
      // всё равно освобождён платформенной стороной.
    }
  }

  Future<void> _initPlayer({bool isRetry = false}) async {
    final item = _item;
    if (item == null || !mounted || _initInFlight) return;
    _initInFlight = true;
    final seq = ++_initSeq;
    setState(() {
      _initializing = true;
      _errorCode = null;
    });

    await _disposeController();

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
      // Подзаголовок в верхней панели (макет CloudBox): провайдер · размер.
      final strings = ref.read(stringsProvider);
      _providerName = switch (source.provider) {
        ProviderId.yandexDisk => strings.providerYandex,
        ProviderId.mailCloud => strings.providerMail,
        ProviderId.mega => strings.providerMega,
      };
      final link = await provider.resolve(target);

      // URL по требованию; при истечении — повторное разрешение.
      final url = await provider.resolveDownloadUrl(
        link,
        identity: item.identity,
      );
      // Попытка могла устареть за время сетевых await (повторный Retry).
      if (seq != _initSeq || !mounted) return;

      final controller = VideoPlayerController.networkUrl(
        Uri.parse(url),
        httpHeaders: provider.downloadHeaders(),
      );
      _controller = controller;
      await controller.initialize();
      if (seq != _initSeq || !mounted) {
        await _disposeController();
        return;
      }

      final store = ref.read(playbackPositionStoreProvider);
      final savedMs = await store.load(_positionKey);
      if (savedMs > 0 && savedMs < controller.value.duration.inMilliseconds) {
        await controller.seekTo(Duration(milliseconds: savedMs));
        // Аудит 6.7: индикатор «Продолжаем с 12:34» — 4 с, как панели.
        setState(() => _resumeHint = Duration(milliseconds: savedMs));
        _resumeTimer?.cancel();
        _resumeTimer = Timer(const Duration(seconds: 4), () {
          if (mounted) setState(() => _resumeHint = null);
        });
      }
      await controller.setPlaybackSpeed(_speed);
      // Исправление: громкость восстанавливается при пересоздании
      // контроллера (прежде mute терялся после авто-retry URL).
      await controller.setVolume(_muted ? 0 : 1);
      await controller.play();

      if (!mounted) {
        await _disposeController();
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
      if (seq != _initSeq || !mounted) return;
      // Исправление: при провале инициализации «битый» контроллер
      // закрывается — прежде он оставался в _controller с живыми
      // платформенными ресурсами.
      await _disposeController();
      setState(() {
        _errorCode = e.code;
        _initializing = false;
      });
    } catch (e) {
      if (seq != _initSeq) return;
      // video_player не всегда даёт типизированную ошибку: кодек/сеть.
      // Автообновление URL один раз — истечение временной ссылки.
      if (_urlAttempts < 1) {
        _urlAttempts++;
        _initInFlight = false;
        return _initPlayer(isRetry: true);
      }
      if (!mounted) return;
      await _disposeController();
      setState(() {
        _errorCode = 'unsupported';
        _initializing = false;
      });
    } finally {
      if (seq == _initSeq) _initInFlight = false;
    }
  }

  /// Разбор ошибки, возникшей в середине воспроизведения: кодек или
  /// сеть (прежде все такие ошибки показывались как «истёкшая ссылка»).
  String _playbackErrorKind(VideoPlayerValue value) {
    final desc = (value.errorDescription ?? '').toLowerCase();
    const codecMarkers = ['codec', 'unsupported', 'mediacodec', 'format'];
    if (codecMarkers.any(desc.contains)) return 'unsupported';
    return 'network';
  }

  void _onPlayerUpdate() {
    // BUG-004: слушатель — единственный источник обновлений хрома во время
    // воспроизведения (позиция слайдера, таймкод, иконка play/pause).
    if (!mounted) return;
    final controller = _controller;
    if (controller == null) return;
    final value = controller.value;
    if (value.hasError) {
      // Исправление: ошибка воспроизведения останавливает плеер — прежде
      // ExoPlayer продолжал играть «за кадром» ошибки, а таймер сохранения
      // тикал дальше; setState повторялся на каждый тик.
      if (_errorCode == null) {
        controller.pause();
        _positionSaveTimer?.cancel();
        setState(() => _errorCode = _playbackErrorKind(value));
        _savePosition();
      }
      return;
    }
    // Исправление: досмотренный до конца файл сбрасывает сохранённую
    // позицию — прежде она «застревала» у конца и возобновлялась оттуда.
    if (value.duration.inMilliseconds > 0 &&
        value.position.inMilliseconds >= value.duration.inMilliseconds - 500) {
      ref.read(playbackPositionStoreProvider).clear(_positionKey);
    }
    setState(() {});
  }

  Future<void> _savePosition() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _errorCode != null) {
      return;
    }
    final position = controller.value.position.inMilliseconds;
    final duration = controller.value.duration.inMilliseconds;
    if (duration > 0 && position >= duration - 500) {
      // Досмотрено — позиция не хранится, следующий откроется с начала.
      await ref.read(playbackPositionStoreProvider).clear(_positionKey);
      return;
    }
    await ref.read(playbackPositionStoreProvider).save(_positionKey, position);
  }

  // ===== Хром: показ/скрытие с авто-таймером =====

  void _toggleChrome() {
    setState(() => _showChrome = !_showChrome);
    if (_showChrome) {
      _armChromeTimer();
    } else {
      _chromeTimer?.cancel();
    }
  }

  void _armChromeTimer() {
    _chromeTimer?.cancel();
    // Фидбек 2026-12-11: автоскрытие интерфейса через 4 секунды
    // независимо от состояния паузы — повторный тап возвращает панели
    // (теперь и по краям кадра: см. _seekZone с onTap).
    _chromeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showChrome = false);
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
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Исправление: уход приложения в фон ставит воспроизведение на паузу
    // и сохраняет позицию (background playback у плеера нет). Только
    // paused — при PiP (inactive) видео должно продолжать играть.
    if (state != AppLifecycleState.paused) return;
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (controller.value.isPlaying) {
      controller.pause();
      _savePosition();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _positionSaveTimer?.cancel();
    _chromeTimer?.cancel();
    _resumeTimer?.cancel();
    _savePosition();
    _disposeController();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final initialized = _controller?.value.isInitialized ?? false;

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
          if (initialized) ...[
            _seekZone(s, forward: false),
            _seekZone(s, forward: true),
          ],
          // Исправление: индикатор буферизации при сетевых стаках/перемотке
          // — прежде показывался замороженный кадр. IgnorePointer: тапы
          // проходят к кадру и seek-зонам.
          if (initialized &&
              (_controller?.value.isBuffering ?? false) &&
              !_seekDrag.active)
            const Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              ),
            ),
          // Хром по макету CloudBox: скрим + бар сверху, транспорт в
          // центре, плавающий док снизу. Тап по прозрачным зонам хрома
          // проходит к кадру — скрывается только по тапу/таймеру.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: GlassReveal(
              visible: _showChrome,
              alignment: Alignment.topCenter,
              child: _topChrome(s),
            ),
          ),
          if (initialized)
            Positioned.fill(
              child: GlassReveal(
                visible: _showChrome,
                alignment: Alignment.center,
                child: Center(child: _transportControls(s)),
              ),
            ),
          if (initialized)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: GlassReveal(
                visible: _showChrome,
                alignment: Alignment.bottomCenter,
                child: _bottomChrome(s),
              ),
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
          // Исправление: одиночный тап по боковым третям тоже переключает
          // хром — прежде opaque-детектор поглощал тап, и 2/3 экрана были
          // «мёртвыми» для toggle, работал только двойной тап.
          behavior: HitTestBehavior.opaque,
          onTap: _toggleChrome,
          onDoubleTap: () => _seekBy(forward ? 10 : -10),
        ),
      ),
    );
  }

  /// Верхний хром (макет CloudBox): стеклянная панель бара «назад ·
  /// название и провайдер · размер · скачать · ещё» поверх лёгкого
  /// градиентного скрима (фидбек 2026-12-11: матовое стекло в плеере).
  Widget _topChrome(Strings s) {
    final scheme = Theme.of(context).colorScheme;
    final subtitle = _subtitle(s);
    final glass = ref.watch(settingsControllerProvider);
    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: 140,
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.6),
                      Colors.black.withValues(alpha: 0.3),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              top: 4,
              child: GlassSurface(
                // Стекло подчиняется настройкам (п.8): вкл/выкл + sigma/шум.
                enabled: glass.glassEnabled,
                sigma: glass.glassSigma,
                noise: glass.glassNoise,
                tintOpacity: 0.70,
                radius: Ds.r24,
                padding: const EdgeInsets.symmetric(
                  horizontal: Ds.s4,
                  vertical: Ds.s4,
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).backButtonTooltip,
                      icon: const Icon(Icons.arrow_back_outlined),
                      color: scheme.onSurface,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: Ds.s4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _item?.name ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(color: scheme.onSurface),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Ds.s4),
                    IconButton(
                      tooltip: s.downloadFile,
                      icon: const Icon(Icons.download_outlined),
                      color: scheme.onSurface,
                      onPressed: _download,
                    ),
                    // Тонкий выбор скорости (0.5–2×) — в меню «ещё»;
                    // быстрое переключение — пилюля в доке.
                    PopupMenuButton<double>(
                      tooltip: s.playerMore,
                      icon: const Icon(Icons.more_vert_outlined),
                      color: scheme.onSurface,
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
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Центральный транспорт (макет): ±10 с в кругах 48 на
  /// surface-container-high/80 и play/pause 64 на primary.
  Widget _transportControls(Strings s) {
    final scheme = Theme.of(context).colorScheme;
    final value = _controller?.value;
    final playing = value?.isPlaying ?? false;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _circleButton(
          size: 48,
          tooltip: s.playerSeekBack10,
          icon: Icons.replay_10,
          onPressed: () => _seekBy(-10),
        ),
        const SizedBox(width: Ds.s24),
        Semantics(
          button: true,
          label: playing ? s.playerPause : s.playerPlay,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () {
              if (playing) {
                _controller?.pause();
              } else {
                _controller?.play();
              }
              _armChromeTimer();
            },
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
              ),
              child: AnimatedSwitcher(
                duration: Ds.animFast,
                child: Icon(
                  playing ? Icons.pause : Icons.play_arrow,
                  key: ValueKey(playing),
                  size: 32,
                  color: scheme.onPrimary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: Ds.s24),
        _circleButton(
          size: 48,
          tooltip: s.playerSeekForward10,
          icon: Icons.forward_10,
          onPressed: () => _seekBy(10),
        ),
      ],
    );
  }

  Widget _circleButton({
    required double size,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: tooltip,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh.withValues(alpha: 0.8),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 24, color: scheme.onSurface),
        ),
      ),
    );
  }

  /// Нижний хром (макет): градиентный скрим + плавающий СТЕКЛЯННЫЙ док —
  /// слайдер, mono-время, пилюля скорости, mute / PiP / полный экран.
  Widget _bottomChrome(Strings s) {
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final glass = ref.watch(settingsControllerProvider);
    final value = controller.value;
    final mono = Theme.of(context).textTheme.bodySmall?.copyWith(
      fontFamily: Ds.fontMono,
      fontSize: Ds.monoFontSize,
      letterSpacing: 0,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return SafeArea(
      top: false,
      child: SizedBox(
        height: 240,
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.7),
                      Colors.black.withValues(alpha: 0.35),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 16,
              child: GlassSurface(
                // Стекло подчиняется настройкам (п.8): вкл/выкл + sigma/шум.
                enabled: glass.glassEnabled,
                sigma: glass.glassSigma,
                noise: glass.glassNoise,
                tintOpacity: 0.70,
                radius: Ds.r24,
                padding: const EdgeInsets.all(Ds.s16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 8,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 16,
                        ),
                        activeTrackColor: scheme.primary,
                        inactiveTrackColor: scheme.surfaceContainerHighest,
                        thumbColor: scheme.primary,
                        overlayColor: scheme.primary.withValues(alpha: 0.2),
                      ),
                      child: Slider(
                        // Фидбек п.3: при перетаскивании показывается
                        // локальная позиция курсора, а не позиция плеера —
                        // seek к любой точке выполняется при отпускании.
                        value: _seekDrag
                            .display(value.position.inMilliseconds)
                            .clamp(0, value.duration.inMilliseconds)
                            .toDouble(),
                        max:
                            value.duration.inMilliseconds.toDouble().clamp(
                                  1,
                                  double.infinity,
                                )
                                as double,
                        onChangeStart: (ms) {
                          _seekDrag.start(ms.round());
                          // Таймер скрытия контролов гасится: пока тянут
                          // полосу, панель не исчезает.
                          _chromeTimer?.cancel();
                          setState(() {});
                        },
                        onChanged: (ms) {
                          // Только локальный курсор: сетевой seek на каждый
                          // тик вызывал рестарт стрима и «отскок» позиции.
                          setState(() => _seekDrag.update(ms.round()));
                        },
                        onChangeEnd: (ms) {
                          final target = _seekDrag.end() ?? ms.round();
                          controller.seekTo(Duration(milliseconds: target));
                          _armChromeTimer();
                        },
                      ),
                    ),
                    const SizedBox(height: Ds.s4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _fmt(value.position),
                          style: mono?.copyWith(color: scheme.onSurface),
                        ),
                        Text(
                          _fmt(value.duration),
                          style: mono?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                    const SizedBox(height: Ds.s8),
                    Row(
                      children: [
                        // Быстрая скорость: цикл по списку (макет —
                        // пилюля secondary-container с иконкой speed).
                        InkWell(
                          borderRadius: BorderRadius.circular(
                            Ds.minTouchTarget,
                          ),
                          onTap: _cycleSpeed,
                          child: Container(
                            height: 36,
                            padding: const EdgeInsets.symmetric(
                              horizontal: Ds.s12,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(
                                Ds.minTouchTarget,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.speed_outlined,
                                  size: 18,
                                  color: scheme.onSecondaryContainer,
                                ),
                                const SizedBox(width: Ds.s4),
                                Text(
                                  '${_speed}x',
                                  style: Theme.of(context).textTheme.labelMedium
                                      ?.copyWith(
                                        color: scheme.onSecondaryContainer,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: _muted ? s.playerUnmute : s.playerMute,
                          icon: Icon(
                            _muted
                                ? Icons.volume_off_outlined
                                : Icons.volume_up_outlined,
                          ),
                          color: scheme.onSurfaceVariant,
                          onPressed: () {
                            setState(() => _muted = !_muted);
                            controller.setVolume(_muted ? 0 : 1);
                            _armChromeTimer();
                          },
                        ),
                        IconButton(
                          tooltip: s.playerPip,
                          icon: const Icon(
                            Icons.picture_in_picture_alt_outlined,
                          ),
                          color: scheme.onSurfaceVariant,
                          onPressed: DazedPlatform.enterPictureInPicture,
                        ),
                        IconButton(
                          tooltip: s.playerFullscreen,
                          icon: const Icon(Icons.fullscreen_outlined),
                          color: scheme.onSurfaceVariant,
                          onPressed: _enterFullscreen,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Цикл скорости по списку 0.5 → 2.0 → 0.5 (макет: пилюля-переключатель).
  void _cycleSpeed() {
    final index = playerSpeeds.indexOf(_speed);
    final next = playerSpeeds[(index + 1) % playerSpeeds.length];
    setState(() => _speed = next);
    _controller?.setPlaybackSpeed(next);
    _armChromeTimer();
  }

  /// Подзаголовок верхней панели: «провайдер · размер».
  String? _subtitle(Strings s) {
    final parts = <String>[];
    final provider = _providerName;
    if (provider != null && provider.isNotEmpty) parts.add(provider);
    final size = _item?.size;
    if (size != null && size > 0) {
      final format = FileSizeFormat(
        kb: s.unitKb,
        mb: s.unitMb,
        gb: s.unitGb,
        bytes: s.unitBytes,
        tb: s.unitTb,
      );
      parts.add(format.format(size));
    }
    return parts.isEmpty ? null : parts.join(' · ');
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
          child: GlassSurface(
            // Фидбек п.8: стекло подчиняется теме (вкл/выкл + sigma/шум).
            enabled: ref.watch(settingsControllerProvider).glassEnabled,
            sigma: ref.watch(settingsControllerProvider).glassSigma,
            noise: ref.watch(settingsControllerProvider).glassNoise,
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
    // Выход из полноэкранного режима — системной кнопкой «назад»;
    // dispose восстанавливает портрет и SystemUI.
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
