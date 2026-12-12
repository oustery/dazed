import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../app/platform_channel.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/network/app_http.dart';
import '../../../core/log/log_service.dart';
import '../../../core/security/sanitize.dart';
import '../../../providers/contract/cloud_provider.dart';
import '../../library/application/library_controller.dart';
import '../../library/domain/link_source.dart';
import '../../settings/application/settings_controller.dart';
import '../data/download_engine.dart';
import '../domain/download_task.dart';

/// Каталог готовых файлов (приватное хранилище приложения).
/// Экспорт — только явным действием пользователя (SAF/Share).
final downloadsDirProvider = FutureProvider<Directory>((ref) async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}${Platform.pathSeparator}downloads');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
});

/// Отдельный HTTP-клиент для очереди загрузок.
final downloadsHttpClientProvider = Provider<AppHttpClient>((ref) {
  final client = AppHttpClient();
  ref.onDispose(client.close);
  return client;
});

final connectivityProvider = Provider<Connectivity>((ref) => Connectivity());

/// Офлайн-состояние для баннеров (v0.1.16): true — нет ни одной сети.
final offlineProvider = StreamProvider<bool>((ref) {
  return ref
      .watch(connectivityProvider)
      .onConnectivityChanged
      .map((results) => !results.any((r) => r != ConnectivityResult.none));
});

class DownloadsState {
  const DownloadsState({required this.tasks});

  final List<DownloadTask> tasks;

  static const empty = DownloadsState(tasks: []);
}

/// Очередь загрузок: максимум 2 активных файла (начальное ограничение из
/// плана), один поток на файл, Wi-Fi-only, восстановление после перезапуска.
class DownloadsController extends AsyncNotifier<DownloadsState> {
  Directory? _dir;
  final Map<String, bool> _pauseRequested = {};
  final Map<String, bool> _cancelRequested = {};

  /// R-01: foreground-служба запущена под активные задачи.
  bool _fgStarted = false;

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  @override
  Future<DownloadsState> build() async {
    _dir = await ref.watch(downloadsDirProvider.future);
    final tasks = await _load();
    // После перезапуска «бегущие» задачи — остатки убитого процесса:
    // возвращаем их в очередь (журнал возобновит позицию с места обрыва),
    // иначе они висели бы в running без движка.
    final normalized = tasks
        .map(
          (t) => t.status == DownloadStatus.running
              ? t.copyWith(status: DownloadStatus.queued, speedBytesPerSec: 0)
              : t,
        )
        .toList();
    ref.listen(settingsControllerProvider, (_, _) => _onSettingsChanged());
    _listenConnectivity();
    ref.onDispose(() {
      _connectivitySub?.cancel();
      // Приложение закрывается — служба больше не нужна.
      if (_fgStarted) {
        _fgStarted = false;
        unawaited(DazedPlatform.stopDownloadForeground());
      }
    });
    // Запуск очереди после восстановления состояния.
    Future.microtask(_pump);
    return DownloadsState(tasks: normalized);
  }

  bool get _wifiOnly => ref.read(settingsControllerProvider).wifiOnly;

  Future<List<DownloadTask>> _load() async {
    final file = File('${_dir!.path}${Platform.pathSeparator}queue.json');
    if (!await file.exists()) return [];
    String raw;
    try {
      raw = await file.readAsString();
    } on FileSystemException {
      return [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(DownloadTask.fromJson)
          .toList();
    } on FormatException {
      // Не-JSON мусор: очередь потеряна, но файл обязан быть заменён —
      // иначе экран навсегда в ошибке при каждом старте.
      try {
        await file.delete();
      } on FileSystemException {
        // Не критично: следующая _persist перезапишет файл.
      }
      return [];
    } on Object {
      // v0.1.32 (исправление): jsonDecode не бросает FormatException на
      // валидном JSON с полями не тех типов — DownloadTask.fromJson кидает
      // TypeError, который раньше уводил весь экран загрузок в error
      // навсегда. Повреждённый файл заменяется при следующей записи.
      LogService.I.warn(
        LogCategory.downloads,
        'queue.json повреждён (схема) — очередь сброшена',
      );
      try {
        await file.delete();
      } on FileSystemException {
        // Не критично.
      }
      return [];
    }
  }

  /// Сериализация записей очереди: _persist вызывается с каждого
  /// прогресс-тика и из pump/pause/remove — перекрытие двух записей в один
  /// .tmp перемешивало содержимое, и после перезапуска очередь стиралась
  /// целиком (FormatException). Как FolderCache._writeQueue (v0.1.32).
  Future<void> _writeQueue = Future.value();

  Future<void> _persist(List<DownloadTask> tasks) {
    // Ошибка записи не должна ломать цепочку для следующих задач;
    // состояние в памяти уже актуально (см. addDownload).
    final next = _writeQueue.then((_) => _persistNow(tasks));
    _writeQueue = next.catchError((Object _) {});
    return next;
  }

  Future<void> _persistNow(List<DownloadTask> tasks) async {
    final file = File('${_dir!.path}${Platform.pathSeparator}queue.json');
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      jsonEncode(tasks.map((t) => t.toJson()).toList()),
      flush: true,
    );
    try {
      await tmp.rename(file.path);
    } on FileSystemException {
      await file.writeAsString(
        jsonEncode(tasks.map((t) => t.toJson()).toList()),
        flush: true,
      );
      if (await tmp.exists()) await tmp.delete();
    }
  }

  void _listenConnectivity() {
    _connectivitySub = ref
        .read(connectivityProvider)
        .onConnectivityChanged
        .listen((results) {
          // Wi-Fi появился — продолжаем ожидающие задачи.
          Future.microtask(_pump);
        });
  }

  void _onSettingsChanged() {
    Future.microtask(_pump);
  }

  Future<bool> _isNetworkSuitable() async {
    if (!_wifiOnly) return true;
    final results = await ref.read(connectivityProvider).checkConnectivity();
    return results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet);
  }

  /// Добавление задачи из браузера папок. Возвращает true, если задача
  /// поставлена в очередь (false — дубликат или папка).
  Future<bool> addDownload(LinkSource source, CloudItem item) async {
    if (item.isFolder) return false;
    final current = state.value ?? DownloadsState.empty;
    // Дубликат того же элемента в активных/готовых — не создаём новую задачу.
    final exists = current.tasks.any(
      (t) =>
          t.sourceId == source.id &&
          t.identity == item.identity &&
          (t.status == DownloadStatus.queued ||
              t.status == DownloadStatus.running ||
              t.status == DownloadStatus.waitingWifi),
    );
    if (exists) return false;

    final task = DownloadTask(
      id: 'd${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      sourceId: source.id,
      providerName: source.provider.name,
      sourceUrl: source.url,
      identity: item.identity,
      fileName: item.name,
      status: DownloadStatus.queued,
      receivedBytes: 0,
      totalBytes: item.size,
      createdAt: DateTime.now(),
    );
    final tasks = [task, ...current.tasks];
    // v0.1.32 (исправление): состояние — ДО persist. Два быстрых тапа по
    // «скачать» читали state до записи первого (persist — файловый I/O) и
    // оба проходили dup-check; теперь секция чтения-изменения-записи
    // синхронна в цикле событий, окно дубликата закрыто.
    state = AsyncData(DownloadsState(tasks: tasks));
    await _persist(tasks);
    Future.microtask(_pump);
    return true;
  }

  /// Массовая постановка в очередь (мультивыбор, «Скачать всё»).
  /// Возвращает число реально добавленных задач (дубликаты пропускаются).
  Future<int> addDownloadMany(LinkSource source, List<CloudItem> items) async {
    var queued = 0;
    for (final item in items) {
      if (await addDownload(source, item)) queued++;
    }
    return queued;
  }

  /// Фидбек 2026-12-12 (исправление): _pump планировался микротаском из
  /// каждого addDownload/resume/настройки/финиша задачи. Раньше две
  /// перекрывшиеся прокачки (первая висит на сетевом await или persist)
  /// обе читали снимок состояния и обе запускали движок на ту же задачу —
  /// два писателя в один .part-файл. Гард реентерабельности.
  bool _pumping = false;

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    try {
      final s = state.value;
      final dir = _dir;
      if (s == null || dir == null) return;
      var active = s.tasks
          .where((t) => t.status == DownloadStatus.running)
          .length;
      if (active >= 2) return;
      if (!await _isNetworkSuitable()) {
        // Все активные остаются; ожидающие помечаются waitingWifi.
        final tasks = s.tasks
            .map(
              (t) => t.status == DownloadStatus.queued
                  ? t.copyWith(status: DownloadStatus.waitingWifi)
                  : t,
            )
            .toList();
        state = AsyncData(DownloadsState(tasks: tasks));
        return;
      }
      final next = s.tasks
          .where(
            (t) =>
                t.status == DownloadStatus.queued ||
                (t.status == DownloadStatus.waitingWifi),
          )
          .toList(growable: false);
      for (final task in next) {
        if (active >= 2) break;
        active++;
        await _update(task.id, (t) {
          // v0.1.32 (исправление): resurrect-защита. Пока _pump висела на
          // await-ах, задача могла быть отменена или поставлена на паузу —
          // безусловный copyWith(running) воскрешал её поверх отмены.
          if (t.status != DownloadStatus.queued &&
              t.status != DownloadStatus.waitingWifi) {
            return t;
          }
          return t.copyWith(status: DownloadStatus.running);
        });
        // Запуск без ожидания завершения. Если статус не сменился
        // (отменена в окне гонки) — движок не стартует.
        final fresh = state.value?.tasks
            .where((t) => t.id == task.id)
            .firstOrNull;
        if (fresh?.status != DownloadStatus.running) continue;
        unawaited(_runTask(task.id));
      }
    } finally {
      _pumping = false;
    }
  }

  Future<void> _runTask(String id) async {
    final registry = ref.read(providerRegistryProvider);
    final library = ref.read(libraryControllerProvider).value;

    try {
      final task = state.value?.tasks.where((t) => t.id == id).firstOrNull;
      if (task == null) return;
      final source = library?.sources
          .where((s) => s.id == task.sourceId)
          .firstOrNull;
      if (source == null) throw const NotFoundError('source-missing');

      final target = registry.guard.detect(task.sourceUrl);
      if (target == null) throw const InvalidLinkError('source-url');
      final provider = registry.providerFor(target);
      final link = await provider.resolve(target);

      final engine = DownloadEngine(
        httpClient: ref.read(downloadsHttpClientProvider),
      );
      final result = await engine.run(
        task: task,
        link: link,
        provider: provider,
        workRoot: _dir!,
        onProgress: (received, total, speed) {
          _update(id, (t) {
            if (t.status != DownloadStatus.running) return t;
            return t.copyWith(
              receivedBytes: received,
              totalBytes: total,
              speedBytesPerSec: speed,
            );
          });
        },
        isPauseRequested: () async => _pauseRequested[id] ?? false,
        isCancelRequested: () => _cancelRequested[id] ?? false,
      );
      await _update(
        id,
        (t) => t.copyWith(
          status: DownloadStatus.completed,
          receivedBytes: result.sizeBytes,
          completedAt: DateTime.now(),
          finalPath: result.finalPath,
          speedBytesPerSec: 0,
        ),
      );
      // Системное уведомление о готовом файле (если разрешение выдано;
      // при отказе Android 13+ тихо не показывает его).
      unawaited(
        DazedPlatform.notifyDownloadDone(
          title: ref.read(stringsProvider).notifDownloadDoneTitle,
          body: task.fileName,
        ),
      );
      // v0.1.16: автоматическая копия в выбранную SAF-папку (если она
      // назначена в настройках). Оригинал остаётся в приложении.
      final treeUri = ref.read(settingsControllerProvider).downloadTreeUri;
      if (treeUri != null && treeUri.isNotEmpty) {
        unawaited(_copyToTree(task, treeUri));
      }
    } on PausedSignal {
      await _update(
        id,
        (t) => t.copyWith(status: DownloadStatus.paused, speedBytesPerSec: 0),
      );
    } on CancelledError {
      await _update(
        id,
        (t) =>
            t.copyWith(status: DownloadStatus.cancelled, speedBytesPerSec: 0),
      );
    } on AppError catch (e) {
      await _update(id, (t) {
        final partial = t.receivedBytes > 0;
        return t.copyWith(
          status: DownloadStatus.failed,
          errorCode: e.code,
          speedBytesPerSec: 0,
          resumable: partial,
        );
      });
    } catch (e) {
      await _update(
        id,
        (t) => t.copyWith(
          status: DownloadStatus.failed,
          errorCode: 'network',
          speedBytesPerSec: 0,
        ),
      );
    } finally {
      _pauseRequested.remove(id);
      _cancelRequested.remove(id);
      Future.microtask(_pump);
    }
  }

  /// R-01: foreground-служба и wake lock активны, пока есть бегущие задачи;
  /// при опустении очереди служба останавливается. Отказ канала (служба
  /// недоступна) не влияет на загрузку.
  Future<void> _syncForeground(List<DownloadTask> tasks) async {
    final running = tasks
        .where((t) => t.status == DownloadStatus.running)
        .toList(growable: false);
    if (running.isNotEmpty) {
      if (!_fgStarted) {
        _fgStarted = await DazedPlatform.startDownloadForeground();
      }
      if (!_fgStarted) return;
      final first = running.first;
      final total = first.totalBytes;
      final percent = (total != null && total > 0)
          ? '${first.receivedBytes * 100 ~/ total}%'
          : '…';
      unawaited(
        DazedPlatform.updateDownloadNotification(
          title: first.fileName,
          text: running.length > 1
              ? '$percent · ещё ${running.length - 1}'
              : percent,
        ),
      );
    } else if (_fgStarted) {
      _fgStarted = false;
      unawaited(DazedPlatform.stopDownloadForeground());
    }
  }

  Future<void> _update(
    String id,
    DownloadTask Function(DownloadTask) transform,
  ) async {
    final s = state.value;
    if (s == null) return;
    final tasks = s.tasks
        .map((t) => t.id == id ? transform(t) : t)
        .toList(growable: false);
    state = AsyncData(DownloadsState(tasks: tasks));
    await _persist(tasks);
    unawaited(_syncForeground(tasks));
  }

  Future<void> pause(String id) async {
    final task = state.value?.tasks.where((t) => t.id == id).firstOrNull;
    if (task == null) return;
    if (task.status == DownloadStatus.queued ||
        task.status == DownloadStatus.waitingWifi) {
      await _update(id, (t) => t.copyWith(status: DownloadStatus.paused));
      return;
    }
    _pauseRequested[id] = true;
  }

  Future<void> resume(String id) async {
    final task = state.value?.tasks.where((t) => t.id == id).firstOrNull;
    if (task == null) return;
    if (task.status == DownloadStatus.paused ||
        task.status == DownloadStatus.failed ||
        task.status == DownloadStatus.cancelled) {
      await _update(
        id,
        (t) => t.copyWith(status: DownloadStatus.queued, errorCode: null),
      );
      Future.microtask(_pump);
    }
  }

  Future<void> cancel(String id) async {
    final task = state.value?.tasks.where((t) => t.id == id).firstOrNull;
    if (task == null) return;
    if (task.status == DownloadStatus.running) {
      _cancelRequested[id] = true;
      return;
    }
    await _update(id, (t) => t.copyWith(status: DownloadStatus.cancelled));
  }

  /// Убрать из списка (файл на диске не удаляется — объясняется в UI).
  Future<void> remove(String id) async {
    final task = state.value?.tasks.where((t) => t.id == id).firstOrNull;
    if (task != null &&
        (task.status == DownloadStatus.running ||
            task.status == DownloadStatus.queued ||
            task.status == DownloadStatus.waitingWifi)) {
      await cancel(id);
    }
    final s = state.value;
    if (s == null) return;
    final tasks = s.tasks.where((t) => t.id != id).toList();
    await _persist(tasks);
    state = AsyncData(DownloadsState(tasks: tasks));
  }

  /// Экспорт готового файла в выбранное место (SAF ACTION_CREATE_DOCUMENT).
  /// Каталог документов не входит в корни FileProvider — работаем через
  /// временную копию в кеше (см. res/xml/provider_paths.xml).
  Future<bool> exportFile(DownloadTask task) async {
    final path = task.finalPath;
    if (path == null) return false;
    final file = File(path);
    if (!await file.exists()) return false;
    final staged = await _stageFile(file, task.fileName);
    return DazedPlatform.exportFile(
      staged,
      task.fileName,
      _mimeFor(task.fileName),
    );
  }

  Future<void> shareFile(DownloadTask task) async {
    final path = task.finalPath;
    if (path == null) return;
    final file = File(path);
    if (!await file.exists()) return;
    final staged = await _stageFile(file, task.fileName);
    await DazedPlatform.shareFile(staged, _mimeFor(task.fileName));
  }

  /// Копия файла в приватный кеш: корень, обслуживаемый FileProvider.
  /// Уникальная staging-папка на вызов: параллельные завершения задач
  /// не затирают staged-копии друг друга (v0.1.16).
  ///
  /// v0.1.32 (исправление): имя файла санитизируется — движок сохраняет
  /// файл под safeName, а export/share/SAF получали сырой task.fileName
  /// с возможными `\ : * ? " < > |` и хвостовой точкой (создание staged-
  /// файла или SAF-документа падало; `\` позволял выйти из staging).
  Future<String> _stageFile(File source, String fileName) async {
    final safeName = const FileNameSanitizer().sanitize(fileName);
    final cache = await getTemporaryDirectory();
    final staging = Directory(
      '${cache.path}${Platform.pathSeparator}export_staging'
      '${Platform.pathSeparator}${DateTime.now().microsecondsSinceEpoch}',
    );
    await staging.create(recursive: true);
    await _cleanupStaging(cache);
    final target = File('${staging.path}${Platform.pathSeparator}$safeName');
    await source.copy(target.path);
    return target.path;
  }

  /// Staging-папки старше суток удаляются: их содержимое уже доставлено.
  Future<void> _cleanupStaging(Directory cache) async {
    final root = Directory(
      '${cache.path}${Platform.pathSeparator}export_staging',
    );
    if (!await root.exists()) return;
    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    try {
      await for (final dir in root.list()) {
        if (dir is Directory) {
          final stat = await dir.stat();
          if (stat.modified.isBefore(cutoff)) {
            await dir.delete(recursive: true);
          }
        }
      }
    } on FileSystemException {
      // Очистка не критична — файлы достанут при следующем запуске.
    }
  }

  /// v0.1.16: копия готового файла в выбранную SAF-папку. Ошибка не
  /// влияет на саму загрузку — файл остаётся доступным в приложении.
  Future<void> _copyToTree(DownloadTask task, String treeUri) async {
    final path = task.finalPath;
    if (path == null) return;
    try {
      final safeName = const FileNameSanitizer().sanitize(task.fileName);
      final staged = await _stageFile(File(path), task.fileName);
      final ok = await DazedPlatform.copyToDownloadDir(
        staged,
        treeUri,
        fileName: safeName,
        mime: _mimeFor(task.fileName),
      );
      LogService.I.info(
        LogCategory.downloads,
        'SAF-копия: ${ok ? 'ok' : 'fail'}',
      );
    } on FileSystemException catch (e) {
      LogService.I.info(
        LogCategory.downloads,
        'SAF-копия: fail — ${describeTransportError(e, maxLength: 80)}',
      );
    }
  }

  static String _mimeFor(String name) {
    final lower = name.toLowerCase();
    const map = {
      '.jpg': 'image/jpeg',
      '.jpeg': 'image/jpeg',
      '.png': 'image/png',
      '.gif': 'image/gif',
      '.webp': 'image/webp',
      '.mp4': 'video/mp4',
      '.mkv': 'video/x-matroska',
      '.pdf': 'application/pdf',
      '.zip': 'application/zip',
      '.txt': 'text/plain',
    };
    for (final e in map.entries) {
      if (lower.endsWith(e.key)) return e.value;
    }
    return 'application/octet-stream';
  }
}

final downloadsControllerProvider =
    AsyncNotifierProvider<DownloadsController, DownloadsState>(
      DownloadsController.new,
    );
