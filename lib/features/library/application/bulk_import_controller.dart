import 'dart:async';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/log/log_service.dart';
import '../../../core/text/link_extract.dart';
import 'library_controller.dart';

/// Массовый импорт ссылок из файла (фидбек 2026-12-10, п.4).
///
/// Конвейер: Regex-экстракция в изоляте (UI не блокируется даже на файлах
/// с тысячами строк) → ограниченно-параллельная проверка и добавление
/// через LibraryController.add (та же валидация, что при ручном вводе;
/// параллелизм 4 — компромисс между скоростью и лимитами платформ).
/// Файл разбирается локально; наружу уходят только сами ссылки.

enum BulkStatus { added, duplicate, unknown, error }

/// Итог по одной ссылке.
class BulkItemResult {
  const BulkItemResult({
    required this.url,
    required this.status,
    required this.line,
  });

  final String url;
  final BulkStatus status;
  final int line;
}

/// Состояние конвейера: прогресс + накопленные результаты.
class BulkImportState {
  const BulkImportState({
    this.running = false,
    this.total = 0,
    this.checked = 0,
    this.results = const [],
    this.cancelled = false,
  });

  final bool running;

  /// Сколько кандидатов извлечено (после дедупликации и лимита).
  final int total;

  /// Сколько проверено.
  final int checked;

  final List<BulkItemResult> results;

  final bool cancelled;

  int get added => results.where((r) => r.status == BulkStatus.added).length;
  int get duplicates =>
      results.where((r) => r.status == BulkStatus.duplicate).length;
  int get unknown =>
      results.where((r) => r.status == BulkStatus.unknown).length;
  int get errors => results.where((r) => r.status == BulkStatus.error).length;

  BulkImportState copyWith({
    bool? running,
    int? total,
    int? checked,
    List<BulkItemResult>? results,
    bool? cancelled,
  }) => BulkImportState(
    running: running ?? this.running,
    total: total ?? this.total,
    checked: checked ?? this.checked,
    results: results ?? this.results,
    cancelled: cancelled ?? this.cancelled,
  );
}

/// Число одновременных проверок: файлы с сотнями ссылок не должны
/// упираться в лимиты сети/провайдеров, но и не обязаны идти по одной.
const int bulkConcurrency = 4;

/// Regex-экстракция в изоляте. Top-level замыкание — без захвата this:
/// Isolate.run требует сериализуемый контекст.
Future<List<ExtractedLink>> _extractIsolate(String text) =>
    Isolate.run(() => extractLinks(text));

final bulkImportControllerProvider =
    NotifierProvider<BulkImportController, BulkImportState>(
      BulkImportController.new,
    );

class BulkImportController extends Notifier<BulkImportState> {
  Completer<void>? _cancel;

  @override
  BulkImportState build() => const BulkImportState();

  /// Остановить текущий конвейер (пользователь закрыл лист результатов).
  void cancel() => _cancel?.complete();

  /// Полный конвейер: извлечь → проверить → добавить. Прогресс расширяется
  /// по мере проверки; результат остаётся в состоянии для сводки.
  Future<void> runFromText(String text) async {
    if (state.running) return;
    _cancel = Completer<void>();
    state = const BulkImportState(running: true);
    try {
      // Regex-экстракция — CPU-работа над возможно большим текстом:
      // выполняется в изоляте, UI свободен.
      // Изоляту уходит только текст: замыкание с this (Notifier/Completer)
      // несериализуемо, поэтому работа выделена в top-level функцию.
      final candidates = await _extractIsolate(text);
      if (_cancel!.isCompleted) {
        // v0.1.32 (исправление): ранний выход при отмене оставлял
        // running: true навсегда — кнопка импорта блокировалась до
        // перезапуска приложения.
        state = state.copyWith(running: false);
        return;
      }
      state = state.copyWith(total: candidates.length);
      if (candidates.length >= maxExtractedLinks) {
        // Лимит достигнут: хвост файла не читается (честное сообщение в UI).
        state = state.copyWith(cancelled: false);
      }

      var checked = 0;
      final results = <BulkItemResult>[];
      final library = ref.read(libraryControllerProvider.notifier);

      // Ограниченно-параллельная проверка: очередь кандидатов разбирают
      // [bulkConcurrency] воркеров; один отказ не прерывает партию.
      var next = 0;
      Future<void> worker() async {
        while (next < candidates.length) {
          if (_cancel!.isCompleted) return;
          final candidate = candidates[next++];
          BulkStatus status;
          try {
            final result = await library.add(
              rawUrl: candidate.url,
              title: '',
              note: '',
              allowDuplicate: false,
            );
            status = switch (result) {
              AddOk() => BulkStatus.added,
              AddDuplicate() => BulkStatus.duplicate,
              AddInvalid() => BulkStatus.unknown,
              AddError() => BulkStatus.error,
            };
          } catch (_) {
            status = BulkStatus.error;
          }
          results.add(
            BulkItemResult(
              url: candidate.url,
              status: status,
              line: candidate.line,
            ),
          );
          checked++;
          state = state.copyWith(checked: checked, results: [...results]);
        }
      }

      await Future.wait(
        List.generate(bulkConcurrency, (_) => worker(), growable: false),
      );
      state = state.copyWith(running: false);
    } catch (e) {
      // v0.1.32 (исправление): сбой конвейера (изолят экстракции) раньше
      // глушился молча — прогресс исчезал без сводки и следа в журнале.
      LogService.I.warn(
        LogCategory.library,
        'bulk: конвейер не удался — ${e.runtimeType}',
      );
      state = state.copyWith(running: false);
    } finally {
      _cancel = null;
    }
  }

  /// Сброс состояния перед новым файлом.
  void reset() => state = const BulkImportState();
}

/// Строки для локализованной сводки — считаются здесь, подписи в l10n.
String bulkSummaryValue(BulkImportState state) =>
    '${state.added}/${state.duplicates}/${state.unknown}/${state.errors}';
